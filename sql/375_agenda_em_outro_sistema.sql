-- 375 - A clínica marca no sistema de agenda que já usa (DEC-619).
-- O que é: cadastro.func_agenda_fora guarda a resposta do primeiro acesso ("Onde as consultas vão ser marcadas?"). Com ela e o
--   "Agendamento pela assistente" desligado, o painel não cobra mais horários, lembretes nem consultas na agenda da RXSync. Quem
--   manda na marcação continua sendo o func_agendamento: esta coluna não liga nem desliga nada na assistente.
-- Quem usa: o 24 (lê e grava, pelo "salvar") e o painel (o primeiro acesso e Hoje).
-- Pode rodar de novo: sim. Apaga dado: não. Manda mensagem: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE cadastro ADD COLUMN IF NOT EXISTS func_agenda_fora text NOT NULL DEFAULT ''; -- a clínica marca no sistema dela (SIM)
COMMENT ON COLUMN cadastro.func_agenda_fora IS 'sql/375 (DEC-619): SIM = a clínica disse que continua marcando no sistema de agenda (ou no papel) que já usa. Vazio = não disse, ou marca na agenda da RXSync. Só vale com o func_agendamento desligado.';

SELECT rx_leitura_liberar();
