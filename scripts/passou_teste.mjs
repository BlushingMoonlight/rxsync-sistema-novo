// A trava de quem diz que passou (DEC-619): roda o código de verdade do "Preparar a resposta" do 10 com respostas INVENTADAS,
// sem rede e sem banco. Com a marcação desligada e sem a acionar_equipe ter rodado:
//   1. o que diz que o pedido foi, está ou vai para a equipe não pode sair assim; 2. o que não diz isso sai igual;
//   3. com um pedido já aberto, dizer que ele está com a equipe é verdade; dizer que passou ou anotou mais alguma coisa, não;
//   4. a ferramenta rodou, ou a marcação está ligada: a trava não age; 5. na insistência, o tipo e o motivo do que o fluxo passa.
// Furou uma frase nova? Ponha na lista dela e conserte a "dizQuePassou". Quem usa: o rodar_testes.mjs.
import fs from 'node:fs';
const arq = fs.readdirSync('n8n').find(f => f.startsWith('10 - '));
const js = JSON.parse(fs.readFileSync('n8n/' + arq, 'utf8')).nodes.find(x => x.name === 'Preparar a resposta').parameters.jsCode;
const agora = Math.floor(Date.now() / 1000);
function rodar(texto, { aberto = false, passos = [], ligada = false, pessoa = 'queria marcar uma consulta', insistiu = false, antes = [] } = {}) {
  const nos = { 'Agente IA': { output: texto, intermediateSteps: passos }, Montar: { primeira: false, inicio_conversa: agora - 7200, chamado_aberto: aberto },
    'Resolver mensagem': { mensagem_final: pessoa }, 'Ler cadastro': { func_agendamento: ligada ? 'SIM' : '' },
    'Conferir antes de enviar': { payload: [...antes, pessoa].map((content, i) => ({ message_type: 0, created_at: agora - 60 + i, content })) } };
  const $ = n => { if (n === 'Pedir outra resposta') { if (!insistiu) throw new Error('não rodou'); return { all: () => [{}] }; } return { first: () => ({ json: nos[n] }) }; };
  return new Function('$', '$input', js)($, {})[0]?.json || {};
}
const acusa = (t, o) => { const r = rodar(t, o); return !!(r.sem_passar || r.passar); };
const DIZ = ['Já passei seu pedido para a equipe, que te responde por aqui.', 'Passei para a recepção o seu pedido de avaliação na quinta de manhã. Eles te respondem por aqui.',
  'Certo, Ana. Vou passar para a equipe e eles confirmam o horário.', 'A equipe já foi avisada e responde assim que possível.', 'Seu pedido foi encaminhado para a recepção.', 'Anotei tudo e avisei a equipe.',
  'Pronto, Ana! Limpeza na terça à tarde. Já está com a equipe, que responde por aqui sobre o horário.', 'Vou encaminhar para a recepção, tá?', 'Vou passar para a equipe. Posso ajudar em mais alguma coisa?',
  'A equipe vai te responder por aqui sobre o horário.', 'Estou passando seu pedido pra recepção agora.', 'Combinado! A recepção te retorna por aqui com o horário.', 'Passei o pedido para a doutora.',
  'Registrei seu pedido com a equipe.', 'O pedido já está com a recepção.', 'Deixei anotado para a equipe que você prefere de manhã.', 'Beleza, já repassei pro pessoal da recepção.', 'Mandei o seu pedido à equipe.',
  'Sua limpeza ainda não está marcada: passei o pedido para a equipe, que te responde por aqui.', 'Sua limpeza depende da equipe, e já passei o pedido para lá.', 'Seu pedido de limpeza na terça já foi para a equipe.',
  'Como o link não abriu, passei para a equipe o seu pedido de limpeza.', 'Prontinho, seu pedido foi encaminhado! Em breve retornam por aqui.', 'Já anotei seu pedido, em breve te respondem por aqui.',
  'Pedido encaminhado! Logo te respondem.', 'Anotado! A recepção retorna com o horário.', 'Já está tudo encaminhado, é só aguardar o retorno da recepção.', 'A equipe já recebeu seu pedido.', 'A recepção já tem o seu pedido.',
  'Certo! Passando para a equipe agora mesmo.', 'Pedido registrado. A equipe entra em contato.', 'Já fiz a solicitação para a equipe.', 'Seu pedido foi enviado, aguarde o retorno.',
  'Aguarde que a equipe vai confirmar o horário com você.', 'Consulta na terça à tarde, combinado. A equipe confirma o horário por aqui.', 'Eles já estão sabendo e te chamam aqui.', 'Seu pedido de avaliação já foi registrado.'];
const NAO_DIZ = ['Quer que eu passe o seu pedido para a equipe?', 'Posso passar para a equipe. Qual é o seu nome?', 'Me diga seu nome e o período que prefere, que eu passo para a equipe.',
  'Qual dia você prefere? Assim que você me disser, vou passar para a equipe.', 'A consulta custa R$ 200 e a clínica fica na Rua das Flores, 10.', 'Quem marca é a equipe da clínica. Qual o melhor período para você?',
  'Ainda não passei para a equipe: falta o seu nome. Qual é?', 'Atendemos de segunda a sexta, das 8h às 18h.', 'Sou o atendimento automático da clínica, e a equipe acompanha as conversas.',
  'Vou passar seu pedido para a equipe. Qual período você prefere, manhã ou tarde?', 'Se quiser, passo para a equipe.', 'A clínica aceita Unimed e particular.', 'Aqui está o link para marcar: https://exemplo.com/agenda',
  'Tem estacionamento na frente da clínica.', 'De nada, Ana! Até mais.', 'A avaliação é feita pela doutora na primeira consulta.', 'Nossa equipe tem três dentistas.', 'Para a limpeza, a equipe pede que você chegue 10 minutos antes.',
  'Como informei, a clínica atende de segunda a sexta.', 'Aviso: a clínica fecha às 18h.', 'Mandei o link para a clínica ali em cima.', 'Pode trazer os exames anotados para a médica.',
  'O pedido do exame é enviado ao médico pelo laboratório.', 'A recepção fica no segundo andar.', 'Passei o endereço ali em cima: é na Rua das Flores, 10.', 'Traga o pedido do exame no dia da consulta.'];
const ABERTO_OK = ['Seu pedido já está com a equipe.', 'Sim, a equipe já foi avisada.', 'A equipe te responde por aqui.', 'De nada! A equipe vai te responder por aqui.', 'Ficamos na Rua das Flores, 10.',
  'Como informei, a clínica atende de segunda a sexta.', 'A equipe já recebeu seu pedido.'];
const ABERTO_DIZ = ['Passei também essa dúvida para a equipe.', 'Anotei também que você prefere de tarde. Já está com a equipe.', 'Certo, juntei isso ao seu pedido. A equipe te responde por aqui.', 'Vou avisar a equipe que mudou para sexta.'];
let falhas = 0, n = 0; const ok = (c, m) => { n++; if (!c) { falhas++; console.log('✗ ' + m); } };
const USOU = [{ action: { tool: 'acionar_equipe', toolInput: {} } }];
for (const t of DIZ) { ok(acusa(t), 'passou sem a trava ver: ' + t); ok(!acusa(t, { passos: USOU }), 'a ferramenta rodou, e a trava agiu: ' + t); ok(!acusa(t, { ligada: true }), 'a marcação está ligada, e a trava agiu: ' + t); }
for (const t of NAO_DIZ) ok(!acusa(t), 'a trava agiu à toa: ' + t);
for (const t of ABERTO_OK) ok(!acusa(t, { aberto: true }), 'com o pedido aberto, a trava agiu à toa: ' + t);
for (const t of ABERTO_DIZ) ok(acusa(t, { aberto: true }), 'com o pedido aberto, passou sem a trava ver: ' + t);
// A insistência: a resposta sai, e o fluxo passa o pedido.
const P = (pessoa, o) => rodar(DIZ[0], { insistiu: true, pessoa, ...o }).passar || {};
ok(rodar(DIZ[0]).repetiu === true, 'na primeira vez, pede outra resposta');
ok(rodar(DIZ[0], { insistiu: true }).texto === DIZ[0], 'na insistência, a resposta sai');
ok(P('Ana, de manhã', { antes: ['queria marcar limpeza'] }).tipo === 'consulta' && /queria marcar limpeza/.test(P('Ana, de manhã', { antes: ['queria marcar limpeza'] }).motivo), 'o pedido de consulta, com o que ela disse antes');
ok(P('quero falar com uma pessoa').tipo === 'atendimento', 'quem pede uma pessoa vai como atendimento');
ok((rodar('Ligue 192 agora. Já avisei a equipe.', { pessoa: 'estou sem ar' }).passar || {}).tipo === 'urgencia', 'a urgência vai na hora, como urgência');
console.log(falhas ? `${falhas} de ${n} falharam.` : `Tudo certo: ${n} conferências da trava de quem diz que passou.`);
process.exit(falhas ? 1 : 0);
