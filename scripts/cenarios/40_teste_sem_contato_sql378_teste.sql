-- Teste do sql/378 (DEC-622): as 2 respostas do teste do site antes do contato. Num banco LOCAL com instalacao/, sql/historico/ e
-- sql/ aplicados. Tudo numa transação desfeita no fim; as pessoas e os telefones são inventados.
-- Uso: psql -v ON_ERROR_STOP=1 -d <banco de teste> -f scripts/cenarios/40_teste_sem_contato_sql378_teste.sql
BEGIN;
SET client_min_messages = warning;
CREATE FUNCTION pg_temp.ok(p boolean, p_msg text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF NOT COALESCE(p, false) THEN RAISE EXCEPTION 'ERRO: %', p_msg; END IF; RAISE WARNING 'ok: %', p_msg; END $$;
CREATE FUNCTION pg_temp.previa(p_ip text) RETURNS text LANGUAGE sql AS $$ SELECT id FROM rx_mini_teste_iniciar('', '', 'nao_disse', '[]', '{"areas": []}', '{"livres": ["d1|09:00|0"]}', '', p_ip, '{}', '', true, '') $$;
CREATE FUNCTION pg_temp.contato(p_tel text, p_sessao text, p_ip text DEFAULT '200.5.5.5') RETURNS TABLE (id text, mensagens int) LANGUAGE sql AS $$
  SELECT id, mensagens FROM rx_mini_teste_iniciar(p_tel, '', 'nao_disse', '[]', '{}', '{}', '/', p_ip, '{"aceite": "SIM", "texto": "x", "politica": "2027-01-v51"}', 'Ana Beatriz', false, p_sessao) $$;
CREATE FUNCTION pg_temp.passar(p_id text) RETURNS void LANGUAGE sql AS $$ UPDATE mini_teste_previa SET atualizado_em = now() - interval '5 seconds' WHERE id = p_id::uuid $$;
DELETE FROM maria_saida; DELETE FROM mini_teste; DELETE FROM mini_teste_previa; DELETE FROM mini_teste_previa_dia;
INSERT INTO config_segredos (nome, valor) VALUES ('maria_url', 'https://maria.exemplo.test/'), ('maria_eventos_chave', repeat('k', 40))
  ON CONFLICT (nome) DO UPDATE SET valor = EXCLUDED.valor;

-- 1) Duas mensagens, e a terceira não passa.
CREATE TEMP TABLE t AS SELECT pg_temp.previa('200.1.1.1') AS id;
SELECT pg_temp.ok((SELECT r.sessao->>'previa' = 'true' AND r.sessao->>'n_msgs' = '1' AND r.sessao->>'nome' = '' FROM t, rx_mini_teste_reservar(t.id::uuid) r), 'a 1ª mensagem passa, sem nome');
SELECT pg_temp.ok((SELECT r.sessao IS NULL AND r.viva AND NOT r.precisa_contato FROM t, rx_mini_teste_reservar(t.id::uuid) r), 'duas mensagens ao mesmo tempo: a segunda espera');
SELECT pg_temp.ok((SELECT s.n_msgs = 1 FROM t, rx_mini_teste_salvar(t.id::uuid, '[{"r": "u", "t": "oi"}, {"r": "a", "t": "olá"}]', '', 10, 5, 1, '{"chave": "pediatria", "rotulo": "Pediatria"}') s), 'guarda a 1ª resposta');
SELECT pg_temp.passar(id) FROM t;
SELECT pg_temp.ok((SELECT r.sessao->>'n_msgs' = '2' AND json_array_length(r.sessao->'historico') = 2 FROM t, rx_mini_teste_reservar(t.id::uuid) r), 'a 2ª passa, com o que já foi dito');
SELECT pg_temp.ok((SELECT s.agendamento->>'dia' = 'd1' FROM t, rx_mini_teste_salvar(t.id::uuid, '[{"r": "u", "t": "9h"}]', '{"dia": "d1"}', 10, 5, 1, '') s), 'guarda a 2ª, com a consulta de exemplo');
SELECT pg_temp.passar(id) FROM t;
SELECT pg_temp.ok((SELECT r.sessao IS NULL AND r.precisa_contato AND r.viva AND r.n_antes = 2 FROM t, rx_mini_teste_reservar(t.id::uuid) r), 'a 3ª não passa: precisa do contato');

-- 2) Sem contato, não é lead, não vai à Maria e não entra na conta de ninguém.
UPDATE mini_teste_previa SET criado_em = now() - interval '2 hours', atualizado_em = now() - interval '2 hours';
SELECT count(*) FROM rx_maria_saida_lote();
SELECT pg_temp.ok((SELECT count(*) = 0 FROM rx_leads_fontes()) AND (SELECT count(*) = 0 FROM maria_saida) AND (SELECT count(*) = 0 FROM mini_teste), 'nem lead, nem aviso à Maria, nem teste');

-- 3) O contato: a conversa inteira passa para o teste, e a sem contato some.
CREATE TEMP TABLE c AS SELECT x.* FROM t, pg_temp.contato('5548984125901', t.id) x;
SELECT pg_temp.ok((SELECT m.nome = 'Ana Beatriz' AND m.aceite_whatsapp AND m.aceite_whatsapp_politica = '2027-01-v51' AND m.n_msgs = 2 AND m.chamadas_ia = 2 AND c.mensagens = 2 AND jsonb_array_length(m.historico) = 3
  AND m.agendamento->>'dia' = 'd1' AND m.especialidade = 'pediatria' AND m.config->>'rotulo' = 'Pediatria' AND m.agenda #>> '{livres,0}' = 'd1|09:00|0' AND m.tokens_entrada = 20 AND m.criado_em > now() - interval '1 minute'
  FROM mini_teste m, c WHERE m.id::text = c.id) AND (SELECT count(*) = 0 FROM mini_teste_previa), 'o teste com o contato continua de onde parou, e a prévia foi apagada');
SELECT pg_temp.ok((SELECT comecaram = 1 AND duas_respostas = 1 AND deixaram_contato = 1 FROM mini_teste_previa_dia), 'a conta do dia: 1, 1 e 1');
SELECT pg_temp.ok((SELECT r.sessao->>'n_msgs' = '3' AND r.sessao->>'previa' IS NULL FROM c, rx_mini_teste_reservar(c.id::uuid) r), 'a 3ª mensagem passa na hora, sem esperar');
UPDATE mini_teste SET n_msgs = 5;
SELECT pg_temp.ok((SELECT count(*) = 1 FROM maria_saida WHERE tipo = 'mini_teste.concluido'), 'e no fim a Maria é avisada uma vez, como sempre');
SELECT pg_temp.ok((SELECT count(*) = 0 FROM mini_teste WHERE id::text IN (SELECT id FROM t)), 'o código da conversa sem contato não abre o teste com o contato');

-- 4) Os limites: 8 por IP, 300 no dia, 6 horas e 4 chamadas; o limite do WhatsApp não perde a conversa.
SELECT pg_temp.previa('200.9.9.9') FROM generate_series(1, 8);
SELECT pg_temp.ok(pg_temp.previa('200.9.9.9') IS NULL AND pg_temp.previa('200.9.9.8') IS NOT NULL, 'a 9ª do mesmo IP não entra; a de outro, sim');
CREATE TEMP TABLE v AS SELECT pg_temp.previa('200.7.7.7') AS id;
UPDATE mini_teste_previa SET criado_em = now() - interval '7 hours' WHERE id::text = (SELECT id FROM v);
SELECT pg_temp.ok((SELECT r.sessao IS NULL AND NOT r.viva FROM v, rx_mini_teste_reservar(v.id::uuid) r), 'depois de 6 horas, venceu');
SELECT pg_temp.ok((SELECT x.mensagens = 0 AND x.id IS NOT NULL FROM v, pg_temp.contato('5548984125902', v.id) x), 'o contato com a conversa vencida começa do zero');
SELECT pg_temp.ok((SELECT x.id IS NOT NULL FROM pg_temp.contato('5548984125903', '''; DROP TABLE x; --') x), 'um código que não é código não quebra nada');
CREATE TEMP TABLE q AS SELECT pg_temp.previa('200.7.7.8') AS id;
UPDATE mini_teste_previa SET chamadas_ia = 4 WHERE id::text = (SELECT id FROM q);
SELECT pg_temp.ok((SELECT r.sessao IS NULL AND r.precisa_contato FROM q, rx_mini_teste_reservar(q.id::uuid) r), 'com 4 chamadas à IA, para');
SELECT pg_temp.contato('5548984125904', '', '200.6.6.' || g) FROM generate_series(1, 3) g;
SELECT pg_temp.ok((SELECT x.id IS NULL FROM q, pg_temp.contato('5548984125904', q.id, '200.6.6.9') x) AND (SELECT count(*) = 1 FROM mini_teste_previa p, q WHERE p.id::text = q.id), 'o 4º teste do mesmo WhatsApp não entra, e a conversa fica onde estava');
UPDATE mini_teste_previa SET n_msgs = 1, chamadas_ia = 1 WHERE id::text = (SELECT id FROM q);
SELECT pg_temp.ok((SELECT rx_mini_teste_devolver(q.id::uuid) = 0 FROM q) AND (SELECT rx_mini_teste_devolver(c.id::uuid) = 4 FROM c), 'a mensagem que a IA não respondeu volta, nos dois');
INSERT INTO mini_teste_previa (ip_hash) SELECT 'z' || g FROM generate_series(1, 300) g;
SELECT pg_temp.ok(pg_temp.previa('200.3.3.3') IS NULL, 'com 300 no dia, pede o contato antes');
UPDATE mini_teste_previa SET criado_em = now() - interval '25 hours';
SELECT pg_temp.ok(pg_temp.previa('200.3.3.3') IS NOT NULL, 'o dia virou: entra de novo');
SELECT pg_temp.ok((SELECT count(*) = 1 FROM mini_teste_previa), 'a de mais de 24 horas sai quando começa outra');
UPDATE mini_teste_previa SET criado_em = now() - interval '25 hours';
SELECT pg_temp.ok((rx_limpeza_prazos()->>'mini_teste_previa')::int = 1, 'e na limpeza do dia');

-- 5) A função de antes continua, e a Política.
SELECT pg_temp.ok((SELECT id IS NOT NULL FROM rx_mini_teste_criar('5548984125905', '', 'nao_disse', '[]', '{}', '{}', '/', '200.1.1.5', '{}', 'Ana')), 'o 40 de antes da publicação continua criando o teste');
SELECT pg_temp.ok(rx_politica_vigente()->>'versao' = '2027-01-v51' AND (rx_politica_vigente()->'aceitas') ? '2027-01-v50', 'a Política v51, com a v50 ainda aceita');
ROLLBACK;
