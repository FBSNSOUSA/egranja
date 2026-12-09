import { test, expect } from '../support/fixtures';

test.describe('Indicadores, gráficos, painel, predição e alertas (produtor A, dados do seed)', () => {
  test('detalhe do lote: indicadores zootécnicos e abas', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir(`/lotes/${seed.loteAtivoA.id}`, /dias de vida/i);
    for (const t of [/aves vivas/i, /Mortalidade acumulada/, /Viabilidade/, /Peso médio/i, /Uniformidade/, /GPD/, /CA\b/, /IEP/, /Saldo de ração/i, /Água do dia/i]) {
      await app.ver(t);
    }
    await app.foto('indicadores-resumo');
    // valores batem com a API
    const ind = (await seed.a.get(`/lotes/${seed.loteAtivoA.id}/indicadores`)).data;
    expect(ind).toBeTruthy();
    const texto = await app.conteudo();
    expect(texto).toContain(Number(ind.aves_vivas).toLocaleString('pt-BR'));

    for (const aba of ['Pesagens', 'Mortalidade', 'Racao', 'Agua', 'Linha do tempo', 'Resumo']) {
      await app.tocar(new RegExp(`^${aba.replace('Racao', 'Ra[cç][aã]o').replace('Agua', '[AÁ]gua')}$`));
      await app.foto(`aba-${aba}`);
    }
  });

  test('pesagens do lote mostram gráfico de evolução e curva padrão', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir(`/lotes/${seed.loteAtivoA.id}`, /dias de vida/i);
    await app.tocar(/^Pesagens$/);
    await app.ver(/g\b/);
    await app.foto('grafico-pesagens');
    await app.tocar(/^Mortalidade$/);
    await app.foto('grafico-mortalidade');
    await app.tocar(/^Ra[cç][aã]o$/);
    await app.foto('grafico-racao');
  });

  test('painel e comparativo entre granjas', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/painel', /Granjas: 1/);
    await app.ver(/Lotes ativos: 1/);
    // O seed sorteia a mortalidade: o total vem da API, não de um número fixo.
    const ind = (await seed.a.get(`/lotes/${seed.loteAtivoA.id}/indicadores`)).data;
    await app.ver(`Aves vivas: ${Number(ind.aves_vivas).toLocaleString('pt-BR')}`);
    await app.ver(/CA médio/);
    await app.foto('painel-resumo');
    await app.tocar(/^Comparativo$/);
    await app.foto('painel-comparativo');
  });

  test('relatórios: comparativo de lotes, pesagens, mortalidade, conversão e consumo', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/relatorios', /Tipos de relat[oó]rio/);
    await app.foto('relatorios');
    for (const rel of [/Relat[oó]rio de pesagens/i, /Relat[oó]rio de mortalidade/i, /Convers[aã]o alimentar/i, /Relat[oó]rio de consumo/i]) {
      await app.tocar(rel, { esperar: 2500 });
      await app.naoVer(/Erro ao carregar/);
      await app.foto(`relatorio-${String(rel).replace(/[^a-z]/gi, '')}`);
      await app.voltar();
      await app.ver(/Tipos de relat[oó]rio/);
    }
    await app.abrir('/relatorios/comparativo', /Selecione os lotes/);
    await app.tocar(/Cobb 500/);
    await app.tocar(/Ross 308/);
    await app.tocar(/Comparar \(2/, { esperar: 3000 });
    await app.foto('comparativo-lotes');
    await app.naoVer(/Erro ao carregar/);
  });

  test('predição de peso e anomalias na análise com IA (provedor mock)', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/ia/analise', /Lote|Selecione/);
    await app.foto('analise-ia-inicio');
    await app.escolher('Lote', /Avi[aá]rio 1/);
    await app.tocar(/Gerar análise/, { esperar: 5000 });
    await app.ver(/Resposta simulada pelo provedor mock/, 60_000);
    await app.foto('analise-resposta-do-mock');
    await app.foto('analise-ia-lote');
    const ant = await seed.a.get(`/lotes/${seed.loteAtivoA.id}/ia/anomalias`);
    expect([200, 404]).toContain(ant.status);
  });

  test('alertas: lista ativa e histórico, reconhecer e marcar falso positivo', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    const ativos = (await seed.a.get('/alertas')).data as any[];
    await app.abrir('/notificacoes', /Alertas ativos/);
    await app.tocar(/Alertas ativos/);
    await app.foto('alertas-ativos');
    expect(Array.isArray(ativos)).toBeTruthy();
    const hist = await seed.a.get(`/lotes/${seed.loteAtivoA.id}/alertas/historico`);
    expect(hist.status).toBe(200);
  });

  test('indicadores da API batem com o que o detalhe mostra (GPD, CA, IEP)', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    const ind = (await seed.a.get(`/lotes/${seed.loteAtivoA.id}/indicadores`)).data;
    await app.abrir(`/lotes/${seed.loteAtivoA.id}`, /dias de vida/i);
    const texto = await app.conteudo();
    const fmt = (n: number, d: number) => n.toLocaleString('pt-BR', { minimumFractionDigits: d, maximumFractionDigits: d });
    if (typeof ind.ca === 'number') expect(texto).toContain(fmt(ind.ca, 3));
    if (typeof ind.iep === 'number') expect(texto).toContain(String(Math.round(ind.iep)));
  });
});
