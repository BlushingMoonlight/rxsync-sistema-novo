-- =====================================================================================================================
-- sql/378 · O teste ao vivo do site responde 2 vezes antes de pedir o nome e o WhatsApp (DEC-622).
-- O que é:
--   1) mini_teste_previa: o teste de quem ainda não deixou contato. Fica fora da mini_teste de propósito: não tem nome nem telefone,
--      então não vira lead, não vai à Maria, não gera aviso nem entra em conta nenhuma da Central. Sai em 24 horas (a cada teste
--      novo e na limpeza do dia, às 3h13: no máximo 2 dias);
--   2) mini_teste_previa_dia: só números, por dia: quantos começaram, quantos leram as 2 respostas e quantos deixaram o contato;
--   3) rx_mini_teste_iniciar: a porta do /mini-teste-iniciar. Sem contato, cria a prévia; com contato, chama a rx_mini_teste_criar
--      (a do sql/265, sem mudança) e leva para o teste a conversa da prévia, que é apagada;
--   4) rx_mini_teste_reservar: reserva também na prévia, com o limite de 2 mensagens e 4 chamadas à IA. Quem segura o limite é o
--      banco, não a página. Coluna nova: precisa_contato;
--   5) rx_mini_teste_salvar e rx_mini_teste_devolver: o que o 40 fazia com UPDATE direto, nas duas tabelas;
--   6) rx_limpeza_prazos (cópia da versão em vigor, sql/225) com a prévia;
--   7) a Política 2027-01-v51, com as de antes aceitas.
-- Quem usa: o 40 (o teste) e o 03 (a limpeza). Entra antes da página do rxsync-website. O 40 e a página de antes continuam valendo.
-- Pode rodar de novo: sim. Apaga dado: não (a limpeza passa a apagar também a prévia). Manda mensagem: não.
-- =====================================================================================================================
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
SET client_min_messages = warning;

-- ============================================================ 1) a prévia
CREATE TABLE IF NOT EXISTS mini_teste_previa (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  criado_em timestamptz NOT NULL DEFAULT now(),
  atualizado_em timestamptz NOT NULL DEFAULT now(),
  especialidade text NOT NULL DEFAULT 'nao_disse',
  config jsonb NOT NULL DEFAULT '{}',
  agenda jsonb NOT NULL DEFAULT '{}',
  historico jsonb NOT NULL DEFAULT '[]',
  n_msgs integer NOT NULL DEFAULT 0,
  chamadas_ia integer NOT NULL DEFAULT 0,
  agendamento jsonb,
  ip_hash text NOT NULL DEFAULT '',
  tokens_entrada integer NOT NULL DEFAULT 0,
  tokens_cache integer NOT NULL DEFAULT 0,
  tokens_cache_escrita integer NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS mini_teste_previa_criado_em ON mini_teste_previa (criado_em);
COMMENT ON TABLE mini_teste_previa IS 'O teste ao vivo do site antes do contato: até 2 respostas, sem nome nem telefone. Não é lead. Sai em 24 horas ou quando a pessoa deixa o contato, e aí a conversa passa para a mini_teste (sql/378, DEC-622).';
COMMENT ON COLUMN mini_teste_previa.id IS 'O código da conversa, que fica só na aba de quem testa (sql/378).';
COMMENT ON COLUMN mini_teste_previa.criado_em IS 'Quando o teste começou; vale por 6 horas e sai em 24 (sql/378).';
COMMENT ON COLUMN mini_teste_previa.atualizado_em IS 'A última mensagem ou resposta (sql/378).';
COMMENT ON COLUMN mini_teste_previa.especialidade IS 'A especialidade pedida no teste (a chave), ou nao_disse (sql/378).';
COMMENT ON COLUMN mini_teste_previa.config IS 'A clínica de exemplo, como na mini_teste (sql/378).';
COMMENT ON COLUMN mini_teste_previa.agenda IS 'Os dias e os horários de exemplo, como na mini_teste (sql/378).';
COMMENT ON COLUMN mini_teste_previa.historico IS 'As mensagens do teste, como na mini_teste (sql/378).';
COMMENT ON COLUMN mini_teste_previa.n_msgs IS 'Quantas mensagens a pessoa mandou, até 2 (sql/378).';
COMMENT ON COLUMN mini_teste_previa.chamadas_ia IS 'Quantas vezes a IA foi chamada, até 4, com as falhas (sql/378).';
COMMENT ON COLUMN mini_teste_previa.agendamento IS 'A consulta de exemplo marcada no teste, se houver (sql/378).';
COMMENT ON COLUMN mini_teste_previa.ip_hash IS 'O código derivado do IP, só para o limite de 8 por dia (sql/378).';
COMMENT ON COLUMN mini_teste_previa.tokens_entrada IS 'O consumo da IA, só números (sql/378).';
COMMENT ON COLUMN mini_teste_previa.tokens_cache IS 'O consumo da IA lido do cache, só números (sql/378).';
COMMENT ON COLUMN mini_teste_previa.tokens_cache_escrita IS 'O consumo da IA gravado no cache, só números (sql/378).';

-- ============================================================ 2) a medição, sem dado de ninguém
CREATE TABLE IF NOT EXISTS mini_teste_previa_dia (
  dia date PRIMARY KEY,
  comecaram integer NOT NULL DEFAULT 0,
  duas_respostas integer NOT NULL DEFAULT 0,
  deixaram_contato integer NOT NULL DEFAULT 0
);
COMMENT ON TABLE mini_teste_previa_dia IS 'O teste do site, só em números por dia (Brasília), para saber se as 2 respostas antes do contato ajudam (sql/378, DEC-622).';
COMMENT ON COLUMN mini_teste_previa_dia.dia IS 'O dia, no horário de Brasília (sql/378).';
COMMENT ON COLUMN mini_teste_previa_dia.comecaram IS 'Quantos testes começaram sem contato (sql/378).';
COMMENT ON COLUMN mini_teste_previa_dia.duas_respostas IS 'Quantos desses receberam as 2 respostas (sql/378).';
COMMENT ON COLUMN mini_teste_previa_dia.deixaram_contato IS 'Quantos desses deixaram o nome e o WhatsApp (sql/378).';

CREATE OR REPLACE FUNCTION rx_mini_teste_previa_contar(p_o_que text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO mini_teste_previa_dia AS d (dia, comecaram, duas_respostas, deixaram_contato)
  VALUES ((now() AT TIME ZONE 'America/Sao_Paulo')::date, (p_o_que = 'comecou')::int, (p_o_que = 'duas')::int, (p_o_que = 'contato')::int)
  ON CONFLICT (dia) DO UPDATE SET comecaram = d.comecaram + EXCLUDED.comecaram, duas_respostas = d.duas_respostas + EXCLUDED.duas_respostas,
    deixaram_contato = d.deixaram_contato + EXCLUDED.deixaram_contato;
$$;
COMMENT ON FUNCTION rx_mini_teste_previa_contar(text) IS 'Soma 1 no dia de hoje da mini_teste_previa_dia: comecou, duas ou contato (sql/378, DEC-622).';

-- ============================================================ 3) começar, sem ou com contato
CREATE OR REPLACE FUNCTION rx_mini_teste_iniciar(p_telefone text, p_clinica text, p_especialidade text, p_profissionais jsonb, p_config jsonb, p_agenda jsonb, p_origem text, p_ip text,
                                                 p_aceite jsonb, p_nome text, p_previa boolean, p_sessao text)
 RETURNS TABLE (id text, por_telefone integer, por_ip integer, total integer, avisar_teto boolean, mensagens integer)
 LANGUAGE plpgsql AS $$
DECLARE r record; a mini_teste_previa; v_id uuid; v_ip int; v_total int; v_hash text := md5(COALESCE(p_ip, '') || ':rxsync');
BEGIN
  IF p_previa THEN
    -- Sem contato: 8 por IP e 300 no total em 24 horas. Passou disso, o 40 pede o contato antes, como era; ninguém fica sem testar.
    PERFORM pg_advisory_xact_lock(hashtext('rx_mini_teste_previa'));
    DELETE FROM mini_teste_previa x WHERE x.criado_em < now() - interval '24 hours';
    SELECT count(*) FILTER (WHERE x.ip_hash = v_hash AND COALESCE(p_ip, '') <> ''), count(*) INTO v_ip, v_total FROM mini_teste_previa x;
    IF v_ip < 8 AND v_total < 300 THEN
      INSERT INTO mini_teste_previa AS x (config, agenda, ip_hash) VALUES (p_config, p_agenda, v_hash) RETURNING x.id INTO v_id;
      PERFORM rx_mini_teste_previa_contar('comecou');
    END IF;
    RETURN QUERY SELECT v_id::text, 0, v_ip, v_total, false, 0;
    RETURN;
  END IF;
  SELECT * INTO r FROM rx_mini_teste_criar(p_telefone, p_clinica, p_especialidade, p_profissionais, p_config, p_agenda, p_origem, p_ip, p_aceite, p_nome);
  IF r.id IS NOT NULL AND p_sessao ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' THEN
    -- A conversa que já houve continua no teste com o contato: as mensagens gastas, os horários oferecidos e a consulta marcada.
    DELETE FROM mini_teste_previa x WHERE x.id = p_sessao::uuid AND x.criado_em > now() - interval '6 hours' RETURNING x.* INTO a;
    IF a.id IS NOT NULL THEN
      UPDATE mini_teste m SET especialidade = a.especialidade, config = a.config, agenda = a.agenda, historico = a.historico, n_msgs = a.n_msgs, chamadas_ia = a.chamadas_ia,
             agendamento = a.agendamento, tokens_entrada = a.tokens_entrada, tokens_cache = a.tokens_cache, tokens_cache_escrita = a.tokens_cache_escrita,
             atualizado_em = now() - interval '3 seconds'   -- a mensagem que esperava o contato vem logo em seguida, e a reserva pede 2 segundos
       WHERE m.id = r.id::uuid;
      PERFORM rx_mini_teste_previa_contar('contato');
    END IF;
  END IF;
  RETURN QUERY SELECT r.id, r.por_telefone, r.por_ip, r.total, r.avisar_teto, COALESCE(a.n_msgs, 0);
END $$;
COMMENT ON FUNCTION rx_mini_teste_iniciar(text, text, text, jsonb, jsonb, jsonb, text, text, jsonb, text, boolean, text) IS 'Workflow 40: começa o teste ao vivo. Com p_previa, sem contato (mini_teste_previa, 8 por IP e 300 por dia; id vazio = pedir o contato antes); sem ela, com o contato (rx_mini_teste_criar), levando a conversa da prévia p_sessao (sql/378, DEC-622).';

-- ============================================================ 4) a reserva, nas duas tabelas
-- (a da mini_teste é a do sql/265, sem mudança)
DROP FUNCTION IF EXISTS rx_mini_teste_reservar(uuid);
CREATE FUNCTION rx_mini_teste_reservar(p_id uuid) RETURNS TABLE (sessao json, n_antes int, viva boolean, sem_chamadas boolean, precisa_contato boolean)
LANGUAGE sql AS $$
  WITH reserva AS (
    UPDATE mini_teste SET n_msgs = n_msgs + 1, chamadas_ia = chamadas_ia + 1, atualizado_em = now()
     WHERE mini_teste.id = p_id AND n_msgs < 5 AND chamadas_ia < 8 AND criado_em > now() - interval '6 hours'
       AND (n_msgs = 0 OR atualizado_em < now() - interval '2 seconds')
    RETURNING mini_teste.id::text, n_msgs, clinica, especialidade, profissionais, config, agenda, historico, agendamento, telefone, nome),
  sem_contato AS (
    UPDATE mini_teste_previa p SET n_msgs = p.n_msgs + 1, chamadas_ia = p.chamadas_ia + 1, atualizado_em = now()
     WHERE p.id = p_id AND p.n_msgs < 2 AND p.chamadas_ia < 4 AND p.criado_em > now() - interval '6 hours'
       AND (p.n_msgs = 0 OR p.atualizado_em < now() - interval '2 seconds')
    RETURNING p.id::text, p.n_msgs, '' AS clinica, p.especialidade, '[]'::jsonb AS profissionais, p.config, p.agenda, p.historico, p.agendamento, '' AS nome, true AS previa),
  antes AS (
    SELECT m.n_msgs, m.criado_em, m.chamadas_ia >= 8 AS sem_chamadas, false AS precisa_contato FROM mini_teste m WHERE m.id = p_id
    UNION ALL
    SELECT p.n_msgs, p.criado_em, false, p.n_msgs >= 2 OR p.chamadas_ia >= 4 FROM mini_teste_previa p WHERE p.id = p_id)
  SELECT COALESCE((SELECT row_to_json(reserva) FROM reserva), (SELECT row_to_json(sem_contato) FROM sem_contato)),
         (SELECT a.n_msgs FROM antes a), (SELECT a.criado_em > now() - interval '6 hours' FROM antes a), (SELECT a.sem_chamadas FROM antes a), (SELECT a.precisa_contato FROM antes a);
$$;
COMMENT ON FUNCTION rx_mini_teste_reservar(uuid) IS 'Workflow 40: gasta uma mensagem do teste, uma de cada vez: até 5 (e 8 chamadas à IA) com o contato; até 2 (e 4 chamadas) sem ele, e depois precisa_contato; sql/059, sql/265, sql/378 (DEC-622).';

-- ============================================================ 5) salvar e devolver, nas duas tabelas
CREATE OR REPLACE FUNCTION rx_mini_teste_salvar(p_id uuid, p_novos jsonb, p_agendamento text, p_entrada int, p_cache int, p_cache_escrita int, p_area text)
 RETURNS TABLE (n_msgs integer, agendamento jsonb) LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE v_n int; v_ag jsonb; v_marca jsonb := NULLIF(p_agendamento, '')::jsonb; v_chave text := NULLIF(p_area, '')::jsonb->>'chave';
  v_rotulo jsonb := CASE WHEN COALESCE(p_area, '') = '' THEN '{}'::jsonb ELSE jsonb_build_object('rotulo', p_area::jsonb->>'rotulo') END;
BEGIN
  UPDATE mini_teste m SET historico = m.historico || p_novos, agendamento = COALESCE(v_marca, m.agendamento), tokens_entrada = m.tokens_entrada + p_entrada,
         tokens_cache = m.tokens_cache + p_cache, tokens_cache_escrita = m.tokens_cache_escrita + p_cache_escrita, especialidade = COALESCE(v_chave, m.especialidade),
         config = m.config || v_rotulo, atualizado_em = now()
   WHERE m.id = p_id RETURNING m.n_msgs, m.agendamento INTO v_n, v_ag;
  IF NOT FOUND THEN
    UPDATE mini_teste_previa m SET historico = m.historico || p_novos, agendamento = COALESCE(v_marca, m.agendamento), tokens_entrada = m.tokens_entrada + p_entrada,
           tokens_cache = m.tokens_cache + p_cache, tokens_cache_escrita = m.tokens_cache_escrita + p_cache_escrita, especialidade = COALESCE(v_chave, m.especialidade),
           config = m.config || v_rotulo, atualizado_em = now()
     WHERE m.id = p_id RETURNING m.n_msgs, m.agendamento INTO v_n, v_ag;
    IF NOT FOUND THEN RETURN; END IF;
    IF v_n = 2 THEN PERFORM rx_mini_teste_previa_contar('duas'); END IF;
  END IF;
  RETURN QUERY SELECT v_n, v_ag;
END $$;
COMMENT ON FUNCTION rx_mini_teste_salvar(uuid, jsonb, text, integer, integer, integer, text) IS 'Workflow 40: guarda a pergunta e a resposta, a consulta de exemplo, a especialidade pedida e o consumo da IA, no teste com ou sem contato (sql/378, DEC-622).';

CREATE OR REPLACE FUNCTION rx_mini_teste_devolver(p_id uuid) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE v_n int;
BEGIN
  UPDATE mini_teste m SET n_msgs = GREATEST(m.n_msgs - 1, 0), atualizado_em = now() WHERE m.id = p_id RETURNING m.n_msgs INTO v_n;
  IF NOT FOUND THEN
    UPDATE mini_teste_previa m SET n_msgs = GREATEST(m.n_msgs - 1, 0), atualizado_em = now() WHERE m.id = p_id RETURNING m.n_msgs INTO v_n;
  END IF;
  RETURN v_n;
END $$;
COMMENT ON FUNCTION rx_mini_teste_devolver(uuid) IS 'Workflow 40: a IA não respondeu, e a mensagem volta para a pessoa, no teste com ou sem contato (sql/378, DEC-622).';

-- ============================================================ 6) a limpeza do dia
CREATE OR REPLACE FUNCTION rx_limpeza_prazos()
 RETURNS jsonb
 LANGUAGE plpgsql
AS $$
DECLARE v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; n int; v_mini int; v_previa int; v_cad int; v_cham int; v_parado int; v_marcas int; v_chat int; v_chat_txt int;
        v_integ jsonb;   -- sql/167
        v_maria int;     -- sql/182
BEGIN
  DELETE FROM pacientes_exclusoes x
   WHERE x.excluido_em < now() - interval '5 years'
     AND NOT EXISTS (SELECT 1 FROM cadastro c WHERE c.cliente_id = x.cliente_id
                      AND (btrim(COALESCE(c.status, '')) <> 'Dados apagados' OR COALESCE(rx_data_segura(c.expurgo_em), v_hoje) > v_hoje - interval '5 years'));
  GET DIAGNOSTICS n = ROW_COUNT;
  -- Os pedidos de envio das conversas (#67, sql/059): 12 meses, como o registro da Central.
  DELETE FROM conversas_envios WHERE pedido_em < now() - interval '12 months';
  -- sql/062 (N-35): o mini teste do site (telefone e conversa do visitante) sai 90 dias depois, todo dia, como diz a
  -- Política; antes, só saía quando alguém criava um teste novo.
  DELETE FROM mini_teste WHERE criado_em < now() - interval '90 days';
  GET DIAGNOSTICS v_mini = ROW_COUNT;
  -- sql/378 (DEC-622): o teste de quem não deixou contato sai em 24 horas.
  DELETE FROM mini_teste_previa WHERE criado_em < now() - interval '24 hours';
  GET DIAGNOSTICS v_previa = ROW_COUNT;
  -- sql/065 (#190, DEC-168): os dados pessoais do cadastro, 5 anos depois do fim do contrato ou do teste.
  v_cad := rx_cadastro_cinco_anos();
  -- sql/121 (DEC-259): o cadastro parado há 12 meses.
  v_parado := rx_cadastro_parado_doze_meses();
  -- sql/067 (S3): os chamados de "Precisam de você" saem 30 dias depois, e na hora em que a clínica fica com os dados apagados.
  DELETE FROM atendimento_chamados h WHERE h.criado_em < now() - interval '30 days'
     OR EXISTS (SELECT 1 FROM cadastro c WHERE c.cliente_id = h.cliente_id AND btrim(COALESCE(c.status, '')) = 'Dados apagados');
  GET DIAGNOSTICS v_cham = ROW_COUNT;
  -- sql/125 (DEC-266, Q-CM-4): o pedido do chat da Maria. A dúvida e o nome saem quando a Maria recebe (a
  -- rx_maria_saida_resultado já limpa na hora; aqui é a segunda chance) ou, na reserva, 30 dias depois; a linha inteira
  -- (o telefone com a prova da caixa) sai em 6 meses.
  UPDATE chat_pedidos SET duvida = NULL, nome = NULL
   WHERE (duvida IS NOT NULL OR nome IS NOT NULL) AND (entregue_em IS NOT NULL OR criado_em < now() - interval '30 days');
  GET DIAGNOSTICS v_chat_txt = ROW_COUNT;
  DELETE FROM chat_pedidos WHERE criado_em < now() - interval '6 months';
  GET DIAGNOSTICS v_chat = ROW_COUNT;
  -- sql/124 (DEC-264): as marcas dos leads, depois do mini teste e do cadastro parado (o lead que saiu leva as marcas).
  v_marcas := rx_leads_marcas_limpar();
  -- sql/138 (DEC-285): o pedido do código de criar a conta sai 90 dias depois de criado (a rx_conta_pedir também limpa,
  -- mas só quando chega um pedido novo).
  PERFORM rx_conta_limpar();
  -- sql/167 (DEC-320): o que a integração de agenda guarda, de todas as clínicas (antes, só o 12 limpava, e só nas
  -- clínicas com a integração ativa).
  v_integ := rx_integracao_limpar();
  -- sql/182 (DEC-341): o que a Maria fez com cada lead fica 90 dias, todo dia, mesmo sem evento novo.
  DELETE FROM maria_lead_eventos WHERE recebido_em < now() - interval '90 days';
  GET DIAGNOSTICS v_maria = ROW_COUNT;
  -- sql/225 (DEC-410): o registro das consultas do estado pela Maria fica 90 dias.
  DELETE FROM maria_estado_registro WHERE chamado_em < now() - interval '90 days';
  RETURN jsonb_build_object('pacientes_exclusoes', n, 'mini_teste', v_mini, 'mini_teste_previa', v_previa, 'cadastro_5_anos', v_cad, 'cadastro_parado_12_meses', v_parado, 'chamados', v_cham,
                            'leads_marcas', v_marcas, 'chat_textos', v_chat_txt, 'chat_pedidos', v_chat, 'integracao_agenda', v_integ, 'maria_lead_eventos', v_maria);
END $$;

-- ============================================================ 7) a Política
CREATE OR REPLACE FUNCTION rx_politica_vigente() RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object('versao', '2027-01-v51', 'aceitas', '["2026-12-v44", "2026-12-v45", "2026-12-v46", "2026-12-v47", "2026-12-v48", "2027-01-v49", "2027-01-v50", "2027-01-v51"]'::jsonb);
$$;
COMMENT ON FUNCTION rx_politica_vigente() IS 'A Política de Privacidade vigente (sql/138, DEC-285; cada versão no SQL dela: a v50 no sql/368, DEC-616, e a v51 no sql/378, DEC-622): a versão e as que as páginas ainda podem mandar (as anteriores, de quem abriu a página antes da troca). Muda junto com a próxima versão da Política, num SQL novo. Quem usa: rx_conta_pedir e rx_mini_teste_criar.';

SELECT rx_leitura_liberar();
