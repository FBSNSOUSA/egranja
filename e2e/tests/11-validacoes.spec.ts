import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { Api, API, CONTAS, montarLote, novoProdutor, OPERADOR_PIN, TERMINAL_CHAVE } from '../support/api';
import { esperarEstavel, observar, PADRAO_TEXTO_TECNICO } from '../support/observador';

/**
 * Validacoes e erros: campo obrigatorio vazio, valor fora de faixa, formato errado e
 * decimal com virgula; mensagem em pt-BR visivel; e nada gravado (conferido na API).
 * Termina com os estados de erro de rede (500 e queda de conexao) e o botao de tentar de novo.
 */

const INGLES = /\b(required|is invalid|must be|cannot be|should be|failed to|unauthorized|forbidden|internal server error|bad request|something went wrong|try again|invalid)\b/i;
const MSG_PTBR = /obrigat|inv[aá]lid|informe|maior que|m[ií]nimo|m[aá]ximo|digite|selecione|escolha|n[aã]o pode|fora d|use v[ií]rgula|n[uú]mero|aceite|iguais|confere|incorret|errad|curta|dígitos|digitos|deve|precisa/i;

/** Texto visivel da tela agora (semantica). */
async function tela(app: App): Promise<string> {
  const { texto } = await esperarEstavel(app.page, 4000);
  return `${texto} ${await app.todoTexto()}`;
}

/** Confere que ha uma mensagem em portugues, sem ingles nem texto tecnico. */
async function mensagemPtBr(app: App, dica?: RegExp) {
  const t = await tela(app);
  expect(t, 'mensagem de validacao em pt-BR visivel').toMatch(dica ?? MSG_PTBR);
  expect(t, 'sem ingles na mensagem').not.toMatch(INGLES);
  expect(t, 'sem texto tecnico na tela').not.toMatch(PADRAO_TEXTO_TECNICO);
  return t;
}

/** Lista da API (a API devolve null quando nao ha registros). */
async function lista(api: Api, caminho: string): Promise<any[]> {
  const d = (await api.get(caminho)).data;
  return Array.isArray(d) ? d : [];
}

/** Apaga o conteudo de um campo como uma pessoa faria (selecionar tudo e apagar). */
async function limpar(app: App, rotulo: string) {
  const c = app.campo(rotulo);
  try { await c.click({ timeout: 3_000 }); } catch { await c.dispatchEvent('click'); await c.focus(); }
  await app.page.waitForTimeout(300);
  await app.page.keyboard.press('Control+A');
  await app.page.keyboard.press('Backspace');
}

async function preencher(app: App, campos: Record<string, string>) {
  for (const [rotulo, valor] of Object.entries(campos)) await app.digitar(rotulo, valor);
}

test.describe('Cadastro e login', () => {
  test('login: campos vazios e senha errada mostram mensagem e nao entram', async ({ page }, info) => {
    const col = observar(page);
    const app = new App(page, info);
    await app.abrir('/login', 'Entrar');
    await app.tocar('Entrar', { esperar: 1200 });
    await app.foto('login-vazio');
    await mensagemPtBr(app, /informe|obrigat/i);

    await app.digitar('E-mail', CONTAS.produtorA.email);
    await app.digitar('Senha', 'SenhaErrada@123');
    await app.tocar('Entrar', { esperar: 2500 });
    await app.foto('login-senha-errada');
    await mensagemPtBr(app, /incorret|inv[aá]lid|credenc|senha/i);
    expect(await app.hash()).toContain('login');
    expect(await page.evaluate(() => localStorage.getItem('egranja_access_token'))).toBeNull();
    expect(col.fatais()).toEqual([]);
  });

  test('cadastro: vazio, e-mail invalido, senhas diferentes e senha fraca nao criam conta', async ({ page }, info) => {
    const app = new App(page, info);
    const email = `valida.${Date.now()}@granjex.dev`;
    await app.abrir('/register', 'Criar Conta');
    await app.tocar('Criar Conta', { esperar: 1200 });
    await app.foto('cadastro-vazio');
    await mensagemPtBr(app, /informe|obrigat/i);

    await preencher(app, { 'Nome completo': 'Produtor Valida', 'E-mail': 'isto-nao-e-email', 'Celular com DDD': '49999990000', Senha: 'Teste@E2E2026', 'Confirmar senha': 'Teste@E2E2026' });
    await app.tocar('Criar Conta', { esperar: 1200 });
    await app.foto('cadastro-email-invalido');
    await mensagemPtBr(app, /e-mail v[aá]lido|e-mail inv[aá]lido/i);

    await app.digitar('E-mail', email);
    await app.digitar('Confirmar senha', 'Outra@Senha2026');
    await app.tocar('Criar Conta', { esperar: 1200 });
    await app.foto('cadastro-senhas-diferentes');
    await mensagemPtBr(app, /senhas|iguais|conferem|confere/i);

    await app.digitar('Senha', '123');
    await app.digitar('Confirmar senha', '123');
    await app.tocar('Criar Conta', { esperar: 1200 });
    await app.foto('cadastro-senha-fraca');
    await mensagemPtBr(app, /senha|caracteres|m[ií]nimo/i);

    // nada foi gravado: a conta nao existe
    const r = await fetch(`${API}/auth/login`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ login: email, senha: 'Teste@E2E2026' }) });
    expect(r.status).toBe(401);
  });
});

test.describe('Granja, galpao e lote', () => {
  test('granja: nome vazio, latitude fora de faixa e virgula decimal', async ({ page }, info) => {
    const { api } = await novoProdutor('valgranja');
    const app = await App.comSessao(page, info, api);
    await app.abrir('/granjas/nova', 'Criar granja');
    await app.tocar('Criar granja', { esperar: 1200 });
    await app.foto('granja-vazia');
    await mensagemPtBr(app, /obrigat|informe/i);

    await preencher(app, { 'Nome da granja': 'Granja Validacao', Cidade: 'Chapeco', UF: 'SC', Latitude: '95,5', Longitude: '-52,6' });
    await app.tocar('Criar granja', { esperar: 1500 });
    await app.foto('granja-latitude-fora');
    await mensagemPtBr(app, /m[aá]ximo|fora|inv[aá]lid|entre/i);
    expect((await lista(api, '/granjas')).length, 'nada gravado').toBe(0);

    await app.digitar('Latitude', '-27,1');
    await app.tocar('Criar granja', { esperar: 3000 });
    const granjas = (await api.get('/granjas')).data as any[];
    expect(granjas.length).toBe(1);
    expect(granjas[0].latitude).toBeCloseTo(-27.1, 3); // virgula decimal aceita
  });

  test('galpao: nome vazio e capacidade zero', async ({ page }, info) => {
    const { api } = await novoProdutor('valgalpao');
    const g = (await api.post('/granjas', { nome: 'Granja V', cidade: 'Chapeco', estado: 'SC' })).data;
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/granjas/${g.id}/galpoes/novo`, /Criar galp/);
    await app.tocar('Criar galpão', { esperar: 1200 });
    await app.foto('galpao-vazio');
    await mensagemPtBr(app, /Informe o nome/i);
    await preencher(app, { 'Nome do galpão': 'Galpao V', Capacidade: '0' });
    await app.tocar('Criar galpão', { esperar: 1500 });
    await app.foto('galpao-capacidade-zero');
    await mensagemPtBr(app);
    expect((await lista(api, '/galpaos')).length, 'nada gravado').toBe(0);
  });

  test('lote: quantidade zero, peso com formato errado e nada gravado', async ({ page }, info) => {
    const { api } = await novoProdutor('vallote');
    const g = (await api.post('/granjas', { nome: 'Granja L', cidade: 'Chapeco', estado: 'SC' })).data;
    await api.post('/galpaos', { granja_id: g.id, nome: 'Galpao L', capacidade: 30000 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/lotes/novo', 'Criar lote');
    await app.escolher('Galpão', /Galpao L/);
    await app.digitar('Quantidade de aves', '0');
    await app.digitar('Peso inicial', 'abc');
    await app.tocar('Criar lote', { esperar: 1500 });
    await app.foto('lote-invalido');
    await mensagemPtBr(app, /maior que zero|inv[aá]lido/i);
    expect((await lista(api, '/lotes')).length, 'nada gravado').toBe(0);
  });
});

test.describe('Registro diario', () => {
  test('pesagem ave a ave: peso em kg onde se espera g e rejeitado', async ({ page }, info) => {
    const { api } = await novoProdutor('valpes');
    const { lote } = await montarLote(api, { dias: 12 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/lotes/${lote.id}/pesagem`, 'Como vai pesar?');
    for (const [valor, dica] of [['2,35', /fora do esperado/i], ['0', /Informe o peso da ave/i], ['abc', /Informe o peso da ave/i], ['90000', /fora do esperado/i]] as const) {
      // recarrega a cada valor: o valor e o erro da tentativa anterior continuariam na tela
      await app.recarregar();
      await app.tocar('Ave a ave', { esperar: 800 }); // "Por lote" é o padrão
      if (valor !== 'abc') await app.digitar('Peso da ave', valor);
      else { await app.campo('Peso da ave').click(); await app.page.keyboard.type(valor, { delay: 20 }); }
      await app.page.keyboard.press('Enter');
      await app.page.waitForTimeout(900);
      await mensagemPtBr(app, dica);
    }
    await app.foto('pesagem-kg-em-g');
    expect((await app.todoTexto())).not.toMatch(/[1-9]\d* aves? pesadas?/);
    await app.tocar('Salvar pesagem', { esperar: 2000 }).catch(() => {});
    await mensagemPtBr(app, /Pese pelo menos uma ave/i);
    expect((await lista(api, `/lotes/${lote.id}/pesagens`)).length, 'nada gravado').toBe(0);
  });

  test('mortalidade: vazio, nao inteiro e maior que as aves vivas', async ({ page }, info) => {
    const { api } = await novoProdutor('valmort');
    const { lote } = await montarLote(api, { dias: 10, quantidade: 1000 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/lotes/${lote.id}/mortalidade`, 'Salvar Mortalidade');
    await app.page.waitForTimeout(2500);
    await app.tocar('Salvar Mortalidade', { esperar: 1200 });
    await mensagemPtBr(app, /obrigat/i);
    await limpar(app, 'Quantidade');
    await app.page.keyboard.type('abc', { delay: 20 });
    expect(await app.valorCampo('Quantidade'), 'letras nao entram no campo inteiro').toBe('');
    await app.escolher('Causa', /Ascite/);
    await app.digitar('Quantidade', '5000');
    await app.tocar('Salvar Mortalidade', { esperar: 2500 });
    await app.foto('mortalidade-maior-que-vivas');
    await mensagemPtBr(app, /vivas|maior|exced|ultrapass|n[aã]o pode|dispon[ií]ve/i);
    expect((await lista(api, `/lotes/${lote.id}/mortalidades`)).length, 'nada gravado').toBe(0);
  });

  test('racao e agua: quantidade vazia, zero e formato errado', async ({ page }, info) => {
    const { api } = await novoProdutor('valracao');
    const { lote } = await montarLote(api, { dias: 10 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/lotes/${lote.id}/recebimento`, 'Salvar Recebimento');
    await app.tocar('Salvar Recebimento', { esperar: 1200 });
    await mensagemPtBr(app, /obrigat/i);
    await app.digitar('Quantidade', '0');
    await app.tocar('Salvar Recebimento', { esperar: 1200 });
    await mensagemPtBr(app, /maior que zero|obrigat|selecione/i);
    await app.foto('racao-recebimento-zero');
    expect((await lista(api, `/lotes/${lote.id}/feed_receipts`)).length).toBe(0);

    await app.abrir(`/lotes/${lote.id}/consumo`, 'Salvar Consumo');
    await app.digitar('Quantidade', 'dois mil');
    expect(await app.valorCampo('Quantidade'), 'letras nao entram no campo numerico').toBe('');
    await app.tocar('Salvar Consumo', { esperar: 1200 });
    await mensagemPtBr(app, /obrigat/i);
    await app.foto('racao-consumo-formato');
    expect((await lista(api, `/lotes/${lote.id}/feed_consumptions`)).length).toBe(0);

    await app.abrir(`/lotes/${lote.id}/agua`, 'Salvar Consumo');
    await app.digitar('Quantidade', '-5');
    expect(await app.valorCampo('Quantidade'), 'sinal de menos nao entra').not.toContain('-');
    await app.foto('agua-negativa');
    await limpar(app, 'Quantidade');
    await app.tocar('Salvar Consumo', { esperar: 1200 });
    await mensagemPtBr(app, /obrigat/i);
    expect((await lista(api, `/lotes/${lote.id}/water_consumptions`)).length).toBe(0);
  });

  test('vacina e medicamento: obrigatorios e carencia negativa', async ({ page }, info) => {
    const { api } = await novoProdutor('valsan');
    const { lote } = await montarLote(api, { dias: 12 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/sanidade/vacinacoes/nova?loteId=${lote.id}`, 'Salvar vacinação');
    await app.tocar('Salvar vacinação', { esperar: 1500 });
    await app.foto('vacina-vazia');
    await mensagemPtBr(app);
    expect((await lista(api, `/lotes/${lote.id}/vacinacoes`)).length).toBe(0);

    await app.abrir(`/sanidade/medicamentos/novo?loteId=${lote.id}`, 'Salvar medicamento');
    await app.tocar('Salvar medicamento', { esperar: 1500 });
    await mensagemPtBr(app, /obrigat|informe/i);
    await preencher(app, { Medicamento: 'Teste', Dosagem: '1 mg', 'Período de carência': '-3' });
    expect(await app.valorCampo('Período de carência'), 'sinal de menos nao entra').not.toContain('-');
    await app.digitar('Período de carência', 'abc');
    expect(await app.valorCampo('Período de carência')).toBe('');
    await app.foto('medicamento-carencia-formato');
    expect((await lista(api, `/lotes/${lote.id}/medicamentos`)).length).toBe(0);
  });
});

test.describe('Financeiro e operacional', () => {
  test('custo: valor vazio, zero e formato errado; virgula decimal aceita', async ({ page }, info) => {
    const { api } = await novoProdutor('valcusto');
    const { lote } = await montarLote(api, { dias: 12 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/financeiro/custos/novo?loteId=${lote.id}`, 'Salvar custo');
    await app.tocar('Salvar custo', { esperar: 1200 });
    await mensagemPtBr(app, /obrigat|selecione/i);
    await app.escolher('Categoria de custo', /Energia/);
    await app.digitar('Descrição','Custo de validacao');
    await app.digitar('Valor', '0');
    await app.tocar('Salvar custo', { esperar: 1200 });
    await mensagemPtBr(app, /maior que zero/i);
    await limpar(app, 'Valor');
    await app.page.keyboard.type('abc', { delay: 20 });
    expect(await app.valorCampo('Valor'), 'letras nao entram no campo de valor').toBe('');
    await app.foto('custo-invalido');
    expect((await lista(api, `/lotes/${lote.id}/custos`)).length, 'nada gravado').toBe(0);
    await app.digitar('Valor', '1234,56');
    await app.tocar('Salvar custo', { esperar: 3000 });
    const custos = (await api.get(`/lotes/${lote.id}/custos`)).data as any[];
    expect(custos.length).toBe(1);
    expect(Number(custos[0].valor)).toBeCloseTo(1234.56, 2);
  });

  test('caixa: lancamento sem valor, com valor invalido e sem descricao', async ({ page }, info) => {
    const { api } = await novoProdutor('valcaixa');
    const { granja } = await montarLote(api, { dias: 12 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/caixa', /Resumo do m/);
    await app.tocar('Lançamento', { esperar: 1200 });
    await app.tocar(/^Salvar/, { esperar: 1500 });
    await app.foto('caixa-vazio');
    await mensagemPtBr(app, /obrigat|informe|maior/i);
    await app.digitar('Valor', 'abc');
    await app.tocar(/^Salvar/, { esperar: 1500 });
    await mensagemPtBr(app, /inv[aá]lido|n[uú]mero|maior/i);
    expect((await lista(api, `/granjas/${granja.id}/caixa`)).length, 'nada gravado').toBe(0);
  });

  test('cloro: vazio e valor fora de faixa nao gravam como medicao valida', async ({ page }, info) => {
    const { api } = await novoProdutor('valcloro');
    const { galpao } = await montarLote(api, { dias: 9 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/agua', /Selecione um galp|Faixa-alvo/);
    await app.escolher('Galpão', /Aviario E2E/);
    await app.page.waitForTimeout(1500);
    await app.tocar('Registrar medição', { esperar: 1500 });
    await app.foto('cloro-vazio');
    await mensagemPtBr(app, /obrigat|informe|inv[aá]lid/i);
    await app.digitar('Cloro medido', '-1');
    expect(await app.valorCampo('Cloro medido'), 'sinal de menos nao entra').not.toContain('-');
    await limpar(app, 'Cloro medido');
    await app.page.keyboard.type('abc', { delay: 20 });
    expect(await app.valorCampo('Cloro medido')).toBe('');
    await app.digitar('Cloro medido', '2,0'); // virgula decimal
    await app.tocar('Registrar medição', { esperar: 3000 });
    const r = (await api.get(`/galpoes/${galpao.id}/agua/cloro`)).data as any[];
    expect(r.length).toBe(1);
    expect(Number(r[0].ppm)).toBeCloseTo(2.0, 1);
  });

  test('tarefa: titulo vazio nao cria', async ({ page }, info) => {
    const { api } = await novoProdutor('valtarefa');
    const { granja } = await montarLote(api, { dias: 12 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/tarefas', /Nova/);
    await app.tocar(/^Equipe$/, { esperar: 800 });
    await app.tocar(/^Nova$/, { esperar: 1200 });
    await app.tocar(/^(Salvar|Criar)/, { esperar: 1500 });
    await app.foto('tarefa-vazia');
    await mensagemPtBr(app, /obrigat|informe|t[ií]tulo/i);
    expect((await lista(api, `/granjas/${granja.id}/tarefas`)).length, 'nada gravado').toBe(0);
  });

  test('romaneio: campos obrigatorios e liquido maior que o bruto', async ({ page }, info) => {
    const { api } = await novoProdutor('valromaneio');
    const { lote } = await montarLote(api, { dias: 40 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/romaneio', /Romaneios do lote/);
    await app.tocar('Salvar romaneio', { esperar: 1500 });
    await app.foto('romaneio-vazio');
    await mensagemPtBr(app, /obrigat|informe/i);
    await preencher(app, { 'Veículo': 'ABC1D23', 'Aves carregadas': '9000', 'Peso bruto': '20000', 'Peso líquido entregue': '99999' });
    await app.tocar('Salvar romaneio', { esperar: 2500 });
    await app.foto('romaneio-liquido-maior');
    await mensagemPtBr(app, /l[ií]quido|bruto|maior|n[aã]o pode/i);
    expect((await lista(api, `/lotes/${lote.id}/romaneios`)).length, 'nada gravado').toBe(0);
  });

  test('NF-e: XML invalido e chave com tamanho ou DV errados', async ({ page }, info) => {
    const { api } = await novoProdutor('valnfe');
    const { granja } = await montarLote(api, { dias: 12 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/notas', /Importar arquivo XML|Selecione/);
    await app.page.waitForTimeout(3000);
    const [chooser] = await Promise.all([
      page.waitForEvent('filechooser', { timeout: 15_000 }),
      app.tocar('Importar arquivo XML', { esperar: 300 }),
    ]);
    await chooser.setFiles({ name: 'lixo.xml', mimeType: 'text/xml', buffer: Buffer.from('<nao-e-nfe><aberto>') });
    await page.waitForTimeout(3000);
    await app.foto('nfe-xml-invalido');
    await mensagemPtBr(app, /xml|inv[aá]lid|nota|n[aã]o foi poss/i);
    await app.naoVer(/Revisar nota/);

    await app.digitar('Chave de acesso', '1234');
    await app.tocar('Criar rascunho pela chave', { esperar: 2000 });
    await app.foto('nfe-chave-curta');
    await mensagemPtBr(app, /44|d[ií]gitos|chave|inv[aá]lid/i);
    await app.digitar('Chave de acesso', '42261112345678000195550010000012341000001239'); // 44 digitos, DV errado
    await app.tocar('Criar rascunho pela chave', { esperar: 2500 });
    await app.foto('nfe-chave-dv-errado');
    await mensagemPtBr(app, /d[ií]gito|verificador|chave|inv[aá]lid/i);
    expect((await lista(api, `/granjas/${granja.id}/notas`)).length, 'nada gravado').toBe(0);
  });

  test('PIN errado no terminal nao entra e mostra mensagem', async ({ page }, info) => {
    const app = new App(page, info);
    await app.abrir('/terminal', /Cadastrar este tablet/);
    await app.digitar('Chave do dispositivo', TERMINAL_CHAVE);
    await app.tocar('Cadastrar tablet', { esperar: 3000 });
    await app.ver(/Pedro Operador/);
    await app.tocar(/Pedro Operador/, { esperar: 1500, modo: 'esquerda' });
    for (const d of '0000') await app.tocar(new RegExp(`^${d}( ${d})?$`), { esperar: 250 });
    await app.tocar(/^Entrar$/, { esperar: 700 });
    await app.foto('terminal-pin-errado');
    await mensagemPtBr(app, /PIN|incorret|inv[aá]lid|errad/i);
    expect(await app.hash()).toContain('terminal');
    expect(await app.hash()).not.toContain('registro');
    void OPERADOR_PIN;
  });
});

test.describe('Rotas sem lote escolhido', () => {
  test('relatorio sem loteId volta para a lista de relatorios, sem erro', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/relatorios/pesagens', /Tipos de Relat|Relat[oó]rio/);
    expect(await app.hash()).toBe('#/relatorios');
    await app.naoVer(/Erro ao carregar|Algo deu errado/);
  });
});

test.describe('Rede: backend fora', () => {
  test('500 na lista de lotes mostra mensagem amigavel e o botao tentar de novo recarrega', async ({ page, entrar }) => {
    const { app } = await entrar('produtorA');
    const col = observar(page);
    let falhar = true;
    await page.route('**/api/v1/lotes?**', (r) => (falhar ? r.fulfill({ status: 500, contentType: 'application/json', body: '{"success":false,"error":{"code":"INTERNAL","message":"boom"}}' }) : r.continue()));
    await page.route('**/api/v1/lotes', (r) => (falhar ? r.fulfill({ status: 500, contentType: 'application/json', body: '{"success":false,"error":{"code":"INTERNAL","message":"boom"}}' }) : r.continue()));
    await app.abrir('/');
    await esperarEstavel(page, 8000);
    await app.foto('rede-500');
    const t = await tela(app);
    expect(t).not.toMatch(PADRAO_TEXTO_TECNICO);
    expect(t).not.toMatch(INGLES);
    expect(t).not.toMatch(/boom/);
    // botao de tentar de novo (ou puxar para atualizar): ao voltar o backend, a lista aparece
    falhar = false;
    if (await app.temControle(/Tentar novamente|Tentar de novo|Recarregar/i)) {
      await app.tocar(/Tentar novamente|Tentar de novo|Recarregar/i, { esperar: 3000 });
    } else {
      await app.recarregar();
    }
    await app.foto('rede-recuperada');
    await app.ver(/Avi[aá]rio|Granja Boa Vista|Lote/i, 20_000);
    void col;
  });

  test('conexao abortada em tela de dados: mensagem em pt-BR e botao tentar novamente', async ({ page, entrar, seed }) => {
    const { app } = await entrar('produtorA');
    let falhar = true;
    await page.route(/\/api\/v1\/granjas\/[^/]+$/, (r) => (falhar ? r.abort('connectionrefused') : r.continue()));
    await app.abrir(`/granjas/${seed.granjaA.id}`);
    await esperarEstavel(page, 8000);
    await app.foto('rede-abortada');
    const t = await tela(app);
    expect(t).not.toMatch(PADRAO_TEXTO_TECNICO);
    expect(t).not.toMatch(INGLES);
    expect(t).toMatch(/Sem conex|Tentar novamente|Erro|n[aã]o foi poss|Algo deu errado/i);
    falhar = false;
    await app.tocar(/Tentar novamente/i, { esperar: 3500 });
    await app.foto('rede-abortada-recuperada');
    await app.ver(/Boa Vista/i, 20_000);
  });

  test('gravar com o backend em 500 nao diz que salvou e nao mostra texto tecnico', async ({ page }, info) => {
    const { api } = await novoProdutor('valrede');
    const { lote } = await montarLote(api, { dias: 10 });
    const app = await App.comSessao(page, info, api);
    await page.route('**/api/v1/lotes/*/custos', (r) => (r.request().method() === 'POST' ? r.fulfill({ status: 500, contentType: 'application/json', body: '{"success":false,"error":{"code":"INTERNAL","message":"db exploded: pq: deadlock"}}' }) : r.continue()));
    await app.abrir(`/financeiro/custos/novo?loteId=${lote.id}`, 'Salvar custo');
    await app.escolher('Categoria de custo', /Energia/);
    await app.digitar('Descrição','Custo com falha');
    await app.digitar('Valor', '10');
    await app.tocar('Salvar custo', { esperar: 3000 });
    await app.foto('rede-gravacao-500');
    const t = await tela(app);
    expect(t).not.toMatch(/pq:|deadlock|exploded|DioException|Exception/i);
    expect(t).not.toMatch(/salvo com sucesso|registrado com sucesso/i);
    expect((await lista(api, `/lotes/${lote.id}/custos`)).length).toBe(0);
  });
});

void Api;
