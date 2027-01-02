-- 374 - O pedido de consulta não cala a assistente (DEC-619).
-- O que é: com o "Agendamento pela assistente" desligado, ela passa o pedido de consulta à recepção e ficava quieta na conversa pelo
--   tempo da pausa. Agora esse pedido tem um tipo próprio ("consulta", workflow 10), e ela segue tirando dúvidas até a clínica
--   responder. Aqui, o lado do painel:
--   1) atendimento_chamados.pedido_consulta: o que está aberto é um pedido de consulta, e não alguém que pediu uma pessoa;
--   2) rx_chamado_registrar (cópia do sql/146) e rx_chamado_juntar (cópia do sql/146): um parâmetro a mais, p_consulta (padrão
--      false, que é o de antes). O detalhe do pedido de consulta se junta a ele; quem depois pede uma pessoa abre aviso novo;
--   3) rx_chamados_painel (cópia do sql/283): devolve "consulta" e não diz hora de volta, porque ela não parou.
-- Quem usa: o 10 ("Juntar ao chamado aberto" e "Registrar chamado no painel") e o 24 (agenda_chamados).
-- Funções copiadas (um SQL futuro que mexer nelas parte desta versão): as três acima; só os trechos "sql/374" mudam.
-- Pode rodar de novo: sim. Apaga dado: não. Manda mensagem: não.
-- Revert: o workflow 10 de antes e, num SQL novo, as funções do sql/146 e do sql/283; a coluna pode ficar.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE atendimento_chamados ADD COLUMN IF NOT EXISTS pedido_consulta boolean NOT NULL DEFAULT false; -- o pedido aberto é de consulta
COMMENT ON COLUMN atendimento_chamados.pedido_consulta IS 'sql/374 (DEC-619): true = o último pedido passado à equipe é de marcar, remarcar ou desmarcar consulta, com o "Agendamento pela assistente" desligado: a assistente não se calou.';

DROP FUNCTION IF EXISTS rx_chamado_registrar(text, bigint, bigint, boolean, text, text, text, boolean, boolean);
CREATE OR REPLACE FUNCTION rx_chamado_registrar(p_cliente text, p_conversa bigint, p_conta bigint, p_urgente boolean,
  p_nome text, p_telefone text, p_motivo text, p_aviso boolean, p_equipe boolean DEFAULT false,
  p_consulta boolean DEFAULT false) RETURNS boolean
LANGUAGE plpgsql AS $$
DECLARE v_id bigint; v_cli text := btrim(COALESCE(p_cliente, '')); v_mot text := left(btrim(COALESCE(p_motivo, '')), 300);
BEGIN
  IF v_cli = '' OR NOT EXISTS (SELECT 1 FROM cadastro WHERE cliente_id = v_cli) THEN RETURN false; END IF;
  -- sql/146: um pedido por vez na mesma conversa
  IF p_conversa IS NOT NULL THEN PERFORM pg_advisory_xact_lock(hashtext(v_cli || ':' || p_conversa::text)); END IF;
  -- sql/146: o chamado aberto é o das últimas 48 horas pela última atualização (antes, pela criação), o mesmo do painel
  SELECT id INTO v_id FROM atendimento_chamados
   WHERE cliente_id = v_cli AND resolvido_em IS NULL AND p_conversa IS NOT NULL AND conversa_id = p_conversa
     AND atualizado_em > now() - interval '48 hours' ORDER BY id DESC LIMIT 1;
  IF v_id IS NOT NULL THEN
    UPDATE atendimento_chamados SET urgente = urgente OR COALESCE(p_urgente, false),
           -- sql/146: o motivo novo se junta ao que já estava (antes, trocava)
           motivo = CASE WHEN v_mot = '' OR strpos(lower(motivo), lower(v_mot)) > 0 THEN motivo
                         WHEN motivo = '' THEN v_mot
                         -- a urgência num chamado que não era urgente vem na frente
                         WHEN COALESCE(p_urgente, false) AND NOT urgente THEN left(v_mot || ' Também: ' || motivo, 600)
                         ELSE left(motivo || ' Também: ' || v_mot, 600) END,
           nome_paciente = COALESCE(NULLIF(left(btrim(COALESCE(p_nome, '')), 120), ''), nome_paciente),
           aviso_enviado = COALESCE(p_aviso, true), atualizado_em = now(), avisado_em = now(),
           -- sql/146: a equipe recebeu o aviso da acionar_equipe por este chamado
           equipe_avisada = equipe_avisada OR (COALESCE(p_equipe, false) AND COALESCE(p_aviso, true)),
           -- sql/374: vale o último pedido passado à equipe; o arquivo (que não é pedido, p_equipe = false) não muda
           pedido_consulta = CASE WHEN COALESCE(p_consulta, false) THEN true WHEN COALESCE(p_equipe, false) THEN false ELSE pedido_consulta END
     WHERE id = v_id;
  ELSE
    INSERT INTO atendimento_chamados (cliente_id, conversa_id, conta_id, urgente, nome_paciente, telefone, motivo, aviso_enviado,
                                      equipe_avisada, avisado_em, pedido_consulta)
    VALUES (v_cli, p_conversa, COALESCE(p_conta, 1), COALESCE(p_urgente, false), left(btrim(COALESCE(p_nome, '')), 120),
            left(regexp_replace(COALESCE(p_telefone, ''), '\D', '', 'g'), 20), v_mot, COALESCE(p_aviso, true),
            COALESCE(p_equipe, false) AND COALESCE(p_aviso, true), now(), COALESCE(p_consulta, false));
  END IF;
  RETURN true;
EXCEPTION WHEN others THEN
  RAISE WARNING 'rx_chamado_registrar: %', SQLERRM;
  RETURN false;
END $$;
COMMENT ON FUNCTION rx_chamado_registrar(text, bigint, bigint, boolean, text, text, text, boolean, boolean, boolean) IS 'Workflow 10 e as funções que abrem "Precisa de você" (sql/067, sql/146, sql/374): grava ou atualiza o chamado aberto da conversa. p_equipe = a equipe recebeu o aviso; p_consulta = é um pedido de consulta, que não cala a assistente. Nunca dá erro.';

DROP FUNCTION IF EXISTS rx_chamado_juntar(text, bigint, boolean, text, boolean);
CREATE OR REPLACE FUNCTION rx_chamado_juntar(p_cliente text, p_conversa bigint, p_urgente boolean, p_motivo text,
  p_teste boolean, p_consulta boolean DEFAULT false) RETURNS json LANGUAGE plpgsql AS $$
DECLARE v_cli text := btrim(COALESCE(p_cliente, '')); v_mot text := left(btrim(COALESCE(p_motivo, '')), 300);
        v_id bigint;
BEGIN
  IF v_cli = '' OR p_conversa IS NULL OR COALESCE(p_teste, false) OR COALESCE(p_urgente, false) THEN
    RETURN json_build_object('juntou', false);
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext(v_cli || ':' || p_conversa::text));
  SELECT id INTO v_id FROM atendimento_chamados
   WHERE cliente_id = v_cli AND conversa_id = p_conversa AND resolvido_em IS NULL AND equipe_avisada
     -- sql/374: depois de um pedido de consulta, quem pede uma pessoa (ou outro assunto da equipe) é pedido novo: avisa de novo
     AND (COALESCE(p_consulta, false) OR NOT pedido_consulta)
     AND atualizado_em > now() - interval '12 hours' ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF v_id IS NULL THEN RETURN json_build_object('juntou', false); END IF;
  UPDATE atendimento_chamados
     SET motivo = CASE WHEN v_mot = '' OR strpos(lower(motivo), lower(v_mot)) > 0 THEN motivo
                       WHEN motivo = '' THEN v_mot
                       ELSE left(motivo || ' Também: ' || v_mot, 600) END,
         atualizado_em = now()
   WHERE id = v_id;
  RETURN json_build_object('juntou', true, 'chamado', v_id);
EXCEPTION WHEN others THEN
  RAISE WARNING 'rx_chamado_juntar: %', SQLERRM;
  RETURN json_build_object('juntou', false);
END $$;
COMMENT ON FUNCTION rx_chamado_juntar(text, bigint, boolean, text, boolean, boolean) IS 'Workflow 10 (sql/146, DEC-307; sql/374, DEC-619): o detalhe novo da conversa vai para o chamado aberto em que a equipe já foi avisada, sem outro aviso, se ele foi avisado ou atualizado nas últimas 12 horas; devolve {juntou}. A urgência nunca é juntada, nem o pedido de uma pessoa depois de um pedido de consulta. Nunca dá erro.';

CREATE OR REPLACE FUNCTION rx_chamados_painel(p_cliente text) RETURNS json LANGUAGE sql STABLE AS $$
  SELECT COALESCE(json_agg(json_build_object('id', h.id, 'urgente', h.urgente, 'nome_paciente', h.nome_paciente, 'telefone', h.telefone,
           'motivo', h.motivo, 'aviso_enviado', h.aviso_enviado, 'consulta', h.pedido_consulta, 'criado_em', h.criado_em, 'atualizado_em', h.atualizado_em,
           -- sql/074: a hora em que a assistente volta a responder (vazio = ela não parou); sql/146: conta do último
           -- acionamento (avisado_em), não do detalhe juntado
           -- sql/283: só no chamado em que ela parou (equipe_avisada: o aviso da acionar_equipe); o do arquivo e o da IA sem
           -- resposta não calam a assistente; sql/374: nem o pedido de consulta
           'volta_em', CASE WHEN NOT h.aviso_enviado OR NOT h.equipe_avisada OR h.pedido_consulta THEN NULL
                            WHEN h.pausa IS NOT NULL THEN COALESCE(h.avisado_em, h.atualizado_em) + make_interval(mins => h.pausa)
                            WHEN h.urgente THEN COALESCE(h.avisado_em, h.atualizado_em) + interval '2 hours' END)
           ORDER BY h.urgente DESC, h.criado_em), '[]'::json)
    FROM (SELECT a.*, rx_pausa_minutos((SELECT c.pausa_humano_horas FROM cadastro c WHERE c.cliente_id = a.cliente_id LIMIT 1)) AS pausa
            FROM atendimento_chamados a WHERE a.cliente_id = btrim(COALESCE(p_cliente, '')) AND a.resolvido_em IS NULL
            -- sql/146: 48 horas pela última atualização (o detalhe juntado não some de Hoje antes do tempo)
            AND a.atualizado_em > now() - interval '48 hours' ORDER BY a.urgente DESC, a.criado_em LIMIT 20) h;
$$;

SELECT rx_leitura_liberar();
