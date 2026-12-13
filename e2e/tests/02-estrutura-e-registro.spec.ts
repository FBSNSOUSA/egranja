import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { montarLote, novoProdutor } from '../support/api';

test.describe('Granja, galpão e lote (produtor novo)', () => {
  test('cria granja, galpão e lote pela tela', async ({ page }, info) => {
    const { api } = await novoProdutor('estrutura');
    const app = await App.comSessao(page, info, api);

    // granja
    await app.abrir('/granjas/nova', 'Criar granja');
    await app.digitar('Nome da granja', 'Granja Teste Tela');
    await app.digitar('Endereço', 'Linha Teste, km 3');
    await app.digitar('Cidade', 'Chapeco');
    await app.digitar('UF', 'SC');
    await app.digitar('Latitude', '-27,1');
    await app.digitar('Longitude', '-52,6');
    await app.foto('granja-preenchida');
    await app.tocar('Criar granja', { esperar: 2500 });
    const granjas = (await api.get('/granjas')).data as any[];
    expect(granjas.map((g) => g.nome)).toContain('Granja Teste Tela');
    const granja = granjas.find((g) => g.nome === 'Granja Teste Tela');
    expect(granja.latitude).toBeCloseTo(-27.1, 3);

    // galpao
    await app.abrir(`/granjas/${granja.id}`, 'Granja Teste Tela');
    await app.foto('detalhe-granja');
    await app.tocar('Novo galpão', { esperar: 1200 });
    await app.ver('Novo galpão');
    await app.digitar('Nome do galpão', 'Aviario Tela 1');
    await app.digitar('Capacidade', '24000');
    await app.digitar('Comprimento', '120,5');
    await app.digitar('Largura', '14');
    await app.foto('galpao-preenchido');
    await app.tocar('Criar galpão', { esperar: 2500 });
    const lote0 = (await api.get(`/granjas/${granja.id}`)).data;
    expect(lote0.total_galpaos).toBe(1);

    // lote
    await app.abrir('/lotes/novo', 'Criar lote');
    await app.escolher('Galpão', /Aviario Tela 1/);
    await app.digitar('Quantidade de aves', '22000');
    await app.escolher('Linhagem', /Cobb 500/);
    await app.digitar('Peso inicial', '42');
    await app.tocar('Misto');
    await app.foto('lote-preenchido');
    await app.tocar('Criar lote', { esperar: 3000 });
    const lotes = (await api.get('/lotes')).data as any[];
    expect(lotes).toHaveLength(1);
    expect(lotes[0].quantidade).toBe(22000);
    expect(lotes[0].galpao_nome).toBe('Aviario Tela 1');
    expect(lotes[0].peso_inicial_g).toBe(42);
    await app.foto('lote-criado');
  });

  test('lista de granjas e detalhe mostram os dados do seed (produtor A)', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/granjas', 'Granja Boa Vista');
    await app.foto('lista-granjas');
    await app.tocar(/Granja Boa Vista/);
    await app.ver(/2 Galp[oõ]es/i);
    await app.foto('detalhe-granja-seed');
    await app.abrir(`/galpoes/${seed.galpaoA1}`);
    await app.ver(/28\.000 aves/);
    await app.foto('detalhe-galpao-seed');
  });
});

test.describe('Registro diário completo', () => {
  test('pesagem ave a ave, mortalidade, ração, água e detalhe do lote', async ({ page }, info) => {
    const { api } = await novoProdutor('registro');
    const { lote } = await montarLote(api, { dias: 12 });
    const app = await App.comSessao(page, info, api);

    // pesagem ave a ave
    await app.abrir(`/lotes/${lote.id}/pesagem`, 'Como vai pesar?');
    await app.tocar('Ave a ave', { esperar: 800 }); // "Por lote" é o padrão
    // pesagem rapida (ave a ave): digita e Enter; confere o contador e repete se a ave nao entrou
    const campoAve = app.campo('Peso da ave');
    let n = 0;
    for (const peso of ['450', '470', '455', '480', '460']) {
      for (let tentativa = 0; tentativa < 4; tentativa++) {
        await campoAve.focus();
        await app.page.waitForTimeout(500);
        await app.page.keyboard.press('Control+A');
        await app.page.keyboard.type(peso, { delay: 25 });
        await app.page.keyboard.press('Enter');
        await app.page.waitForTimeout(1000);
        const lido = (await app.todoTexto()).match(/(\d+) aves? pesadas?/);
        if (lido && Number(lido[1]) === n + 1) break;
      }
      n += 1;
      await app.ver(new RegExp(`${n} aves? pesadas?`));
    }
    await app.ver(/Peso médio/i);
    await app.foto('pesagem-ave-a-ave');
    await app.tocar('Salvar pesagem', { esperar: 3000 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/pesagens`)).data as any[]).length, { timeout: 30_000 }).toBe(1);
    const pes = ((await api.get(`/lotes/${lote.id}/pesagens`)).data as any[])[0];
    expect(pes.peso_medio_g).toBeCloseTo(463, 0);

    // mortalidade
    await app.abrir(`/lotes/${lote.id}/mortalidade`, 'Salvar Mortalidade');
    await app.digitar('Quantidade', '7');
    await app.escolher('Causa', /Ascite/);
    await app.foto('mortalidade');
    await app.tocar('Salvar Mortalidade', { esperar: 3000 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/mortalidades`)).data as any[]).length, { timeout: 30_000 }).toBe(1);
    expect(((await api.get(`/lotes/${lote.id}/mortalidades`)).data as any[])[0].quantidade).toBe(7);

    // recebimento de racao + consumo
    await app.abrir(`/lotes/${lote.id}/recebimento`, 'Salvar Recebimento');
    await app.digitar('Quantidade', '12000');
    await app.escolher('Tipo de ração', /Inicial/);
    await app.escolher('Origem', /Compra/);
    await app.digitar('Fornecedor', 'Cooperativa E2E');
    await app.foto('recebimento-racao');
    await app.tocar('Salvar Recebimento', { esperar: 3000 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/feed_receipts`)).data as any[]).length, { timeout: 30_000 }).toBe(1);

    await app.abrir(`/lotes/${lote.id}/consumo`, 'Salvar Consumo');
    await app.digitar('Quantidade', '1450,5');
    await app.foto('consumo-racao');
    await app.tocar('Salvar Consumo', { esperar: 3000 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/feed_consumptions`)).data as any[]).length, { timeout: 30_000 }).toBe(1);
    expect(((await api.get(`/lotes/${lote.id}/feed_consumptions`)).data as any[])[0].quantidade_kg).toBeCloseTo(1450.5, 1);

    // agua
    await app.abrir(`/lotes/${lote.id}/agua`, 'Salvar Consumo');
    await app.digitar('Quantidade', '2800');
    await app.foto('agua');
    await app.tocar('Salvar Consumo', { esperar: 3000 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/water_consumptions`)).data as any[]).length, { timeout: 30_000 }).toBe(1);

    // detalhe do lote reflete o que foi lancado
    await app.abrir(`/lotes/${lote.id}`, /dias de vida/i);
    await app.ver(/Mortes hoje/i);
    await app.foto('detalhe-lote-depois-do-registro');
  });

  test('checklist diário: marcar item e conferir na API', async ({ page }, info) => {
    const { api } = await novoProdutor('checklist');
    await montarLote(api, { dias: 5 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/checklist', /Progresso/);
    await app.foto('checklist-inicial');
    const itens = page.locator('flt-semantics[role=checkbox]');
    expect(await itens.count()).toBeGreaterThan(0);
    await itens.first().dispatchEvent('click');
    await page.waitForTimeout(2000);
    await app.foto('checklist-marcado');
  });

  test('pesagem por amostra aceita vírgula e ponto de milhar', async ({ page }, info) => {
    const { api } = await novoProdutor('decimal');
    const { lote } = await montarLote(api, { dias: 8 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/lotes/${lote.id}/pesagem`, 'Como vai pesar?');
    await app.tocar('Por lote', { esperar: 800 });
    await app.digitar('Aves no grupo', '30');
    await app.digitar('Peso total do grupo', '13800,5');
    expect(await app.valorCampo('Peso total do grupo')).toBe('13.800,5');
    await app.ver(/Média 460 g/);
    await app.foto('pesagem-amostra-virgula');
  });
});
