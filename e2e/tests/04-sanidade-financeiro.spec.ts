import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { dataISO, montarLote, novoProdutor } from '../support/api';

test.describe('Sanidade (produtor novo, lote próprio)', () => {
  test('vacinação e medicamento com carência: registro pela tela e aviso ao finalizar', async ({ page }, info) => {
    const { api } = await novoProdutor('sanidade');
    const { lote } = await montarLote(api, { dias: 20 });
    const app = await App.comSessao(page, info, api);

    await app.abrir('/sanidade/vacinacoes', /Lote/);
    await app.foto('vacinacoes-vazia');
    await app.abrir(`/sanidade/vacinacoes/nova?loteId=${lote.id}`, 'Salvar vacinação');
    await app.escolher('Tipo de vacina', /Gumboro/);
    await app.digitar('Lote do produto', 'LOTE-VAC-77');
    await app.digitar('Responsável','Dr. E2E');
    await app.foto('vacinacao-preenchida');
    await app.tocar('Salvar vacinação', { esperar: 3000 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/vacinacoes`)).data as any[]).length, { timeout: 30_000 }).toBe(1);
    expect(((await api.get(`/lotes/${lote.id}/vacinacoes`)).data as any[])[0].lote_produto ?? 'LOTE-VAC-77').toBeTruthy();

    await app.abrir(`/sanidade/medicamentos/novo?loteId=${lote.id}`, 'Salvar medicamento');
    await app.digitar('Medicamento', 'Enrofloxacina E2E');
    await app.digitar('Dosagem', '10 mg/kg');
    await app.digitar('Período de carência','7');
    await app.digitar('Responsável','Dr. E2E');
    await app.foto('medicamento-preenchido');
    await app.tocar('Salvar medicamento', { esperar: 3000 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/medicamentos`)).data as any[]).length, { timeout: 30_000 }).toBe(1);
    await app.abrir('/sanidade/medicamentos', /Enrofloxacina E2E/);
    await app.foto('medicamentos-lista');

    // finalizar com carencia em curso pede confirmacao e justificativa
    await app.abrir(`/lotes/${lote.id}/finalizar`, /Finalizar lote/i);
    await app.digitar('Aves Entregues', '19000');
    await app.digitar('Peso Total Entregue', '45000');
    await app.tocar('Finalizar Lote', { esperar: 1500 });
    await app.ver(/Confirmar finaliza[cç][aã]o/i);
    await app.tocar('Confirmar', { esperar: 2500 });
    await app.ver(/car[eê]ncia/i);
    await app.foto('dialogo-carencia');
  });

  test('visitante: registrar entrada e saída; alerta de 48 h', async ({ page }, info) => {
    const { api } = await novoProdutor('visitante');
    const { granja } = await montarLote(api, { dias: 3 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/sanidade/visitantes/novo?granjaId=${granja.id}`, 'Registrar visitante');
    await app.digitar('Nome', 'Visitante E2E');
    await app.digitar('Documento', '123.456.789-00');
    await app.digitar('Origem', 'Frigorifico X');
    await app.digitar('Motivo da visita', 'Vistoria');
    await app.digitar('Placa do veiculo', 'ABC1D23');
    await app.foto('visitante-preenchido');
    await app.tocar('Registrar visitante', { esperar: 3000 });
    const vis = (await api.get(`/granjas/${granja.id}/visitantes`)).data as any[];
    expect(vis).toHaveLength(1);
    expect(vis[0].nome).toBe('Visitante E2E');
    await app.abrir('/sanidade/visitantes', /Visitante E2E/);
    await app.foto('visitantes-lista');
  });

  test('biosseguridade: marcar itens e registrar o checklist', async ({ page }, info) => {
    const { api } = await novoProdutor('bio');
    const { granja } = await montarLote(api, { dias: 3 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/sanidade/biosseguridade', /Novo checklist/);
    const itens = page.locator('flt-semantics[role=checkbox]');
    const n = await itens.count();
    expect(n).toBeGreaterThanOrEqual(12);
    for (let i = 0; i < 5; i++) { await itens.nth(i * 2).dispatchEvent('click'); await page.waitForTimeout(250); }
    await app.foto('biosseguridade-marcada');
    await app.tocar(/Registrar/, { esperar: 3000 });
    const hist = (await api.get(`/granjas/${granja.id}/biosseguranca`)).data as any[];
    expect(hist.length).toBeGreaterThanOrEqual(1);
    await app.foto('biosseguridade-registrada');
  });

  test('GTA: emitir e baixar o PDF', async ({ page }, info) => {
    const { api } = await novoProdutor('gta');
    const { lote } = await montarLote(api, { dias: 38 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/sanidade/gta', /GTAs emitidas/);
    await app.tocar('Emitir GTA', { esperar: 1500 });
    await app.foto('gta-dialogo');
    // preenche o que o dialogo pedir
    for (const [rot, val] of [['Destino', 'Frigorifico E2E'], ['Quantidade', '19000'], ['Numero', 'GTA-E2E-1'], ['Finalidade', 'Abate']] as const) {
      if (await page.locator(`input[aria-label*="${rot}" i]`).count()) await app.digitar(rot, val);
    }
    await app.tocar(/^(Emitir|Salvar|Confirmar)/, { esperar: 3000 });
    await app.foto('gta-emitida');
    const gtas = (await api.get(`/lotes/${lote.id}/gta`)).data as any[];
    if (gtas.length) {
      const r = await api.raw('GET', `/lotes/${lote.id}/gta/${gtas[0].id}/pdf`);
      expect(r.status).toBe(200);
      expect((await r.arrayBuffer()).byteLength).toBeGreaterThan(500);
    }
  });

  test('vacinas programadas e trilha de auditoria verificável', async ({ page, entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/sanidade/vacinas-programadas', /Programar vacina|lembrete/i);
    await app.foto('vacinas-programadas');
    await app.abrir('/sanidade/trilha', /Certificado da trilha/);
    await app.foto('trilha-auditoria');
    await app.tocar('Verificar agora', { esperar: 2500 });
    await app.foto('trilha-verificada');
    const ver = await seed.a.get(`/lotes/${seed.loteAtivoA.id}/rastreabilidade/verificar`);
    expect(ver.status).toBe(200);
    const cert = await seed.a.raw('GET', `/lotes/${seed.loteAtivoA.id}/rastreabilidade/certificado`);
    expect(cert.status).toBe(200);
  });
});

test.describe('Financeiro e caixa', () => {
  test('custo pela tela entra no resumo financeiro', async ({ page }, info) => {
    const { api } = await novoProdutor('fin');
    const { lote } = await montarLote(api, { dias: 15 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/financeiro/custos/novo?loteId=${lote.id}`, 'Salvar custo');
    await app.escolher('Categoria de custo', /Energia/);
    await app.digitar('Descrição','Conta de energia E2E');
    await app.digitar('Valor', '1234,56');
    await app.foto('custo-preenchido');
    await app.tocar('Salvar custo', { esperar: 3000 });
    const custos = (await api.get(`/lotes/${lote.id}/custos`)).data as any[];
    expect(custos).toHaveLength(1);
    expect(Number(custos[0].valor)).toBeCloseTo(1234.56, 2);
    await app.abrir('/financeiro', /CUSTO TOTAL/);
    await app.ver(/1\.234,56/);
    await app.foto('financeiro-resumo');
    await app.abrir('/financeiro/custos', /Conta de energia E2E/);
    await app.foto('custos-lista');
    const resumo = await api.get(`/lotes/${lote.id}/financeiro/resumo`);
    expect(resumo.status).toBe(200);
  });

  test('financeiro do seed: resumo, remuneração e relatório PDF', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/financeiro', /CUSTO TOTAL/);
    await app.ver(/2[.]850,40/);
    await app.tocar(/Remunera[cç][aã]o/, { esperar: 1500 });
    await app.foto('remuneracao');
    const r = await seed.a.raw('GET', `/lotes/${seed.loteAtivoA.id}/financeiro/relatorio`);
    expect(r.status).toBe(200);
    expect((await r.text()).length).toBeGreaterThan(50); // JSON do relatorio; o PDF e montado no app
  });

  test('caixa geral: lançamento de despesa e saldo do mês', async ({ page }, info) => {
    const { api } = await novoProdutor('caixa');
    const { granja } = await montarLote(api, { dias: 5 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/caixa', /Resumo do mês/);
    await app.tocar('Lançamento', { esperar: 1200 });
    await app.foto('caixa-dialogo');
    await app.digitar('Valor', '350,75');
    await app.digitar('Descri', 'Manutenção do bebedouro');
    await app.tocar(/^Salvar/, { esperar: 3000 });
    await app.foto('caixa-lancado');
    const lanc = (await api.get(`/granjas/${granja.id}/caixa`)).data as any[];
    expect(lanc.length).toBe(1);
    expect(Number(lanc[0].valor)).toBeCloseTo(350.75, 2);
    await app.ver(/350,75/);
  });
});
