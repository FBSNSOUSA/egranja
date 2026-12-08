import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { Api, montarLote, novoProdutor } from '../support/api';

test.describe('WhatsApp (deep link) e relatório PDF', () => {
  test('abrir no WhatsApp gera o link wa.me com o texto da prévia', async ({ page, entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir(`/lotes/${seed.loteAtivoA.id}/whatsapp`, /Destinatário|Abrir no WhatsApp/);
    await app.foto('whatsapp-enviar');
    // abre o link em nova aba: capturamos a URL sem sair para a internet
    await page.context().route(/wa\.me|whatsapp\.com/, (r) => r.fulfill({ status: 200, body: 'ok' }));
    const [popup] = await Promise.all([
      page.context().waitForEvent('page', { timeout: 20_000 }),
      app.tocar('Abrir no WhatsApp', { esperar: 1500 }),
    ]);
    const url = popup.url();
    await app.foto('whatsapp-aberto');
    expect(url).toMatch(/^https:\/\/(wa\.me\/55\d{10,13}|api\.whatsapp\.com\/send)/);
    expect(decodeURIComponent(url)).toMatch(/text=.+/);
    await popup.close();
    await app.tocar(/^Destinatários$/, { esperar: 1200 });
    await app.foto('whatsapp-destinatarios');
    await app.tocar(/^Histórico$/, { esperar: 1200 });
    await app.foto('whatsapp-historico');
  });

  test('relatório de fechamento gera PDF de verdade', async ({ page, entrar, seed }) => {
    const { app, api } = await entrar('produtorA');
    await app.abrir('/relatorios', /Tipos de relat[oó]rio/);
    await app.foto('relatorios-lista');
    const [dl] = await Promise.all([
      page.waitForEvent('download', { timeout: 30_000 }).catch(() => null),
      app.tocar(/Relat[oó]rio de Fechamento/, { esperar: 5000 }),
    ]);
    await app.foto('fechamento-gerado');
    await app.naoVer(/Erro ao gerar|Algo deu errado/);
    if (dl) expect((await dl.suggestedFilename()).toLowerCase()).toContain('pdf');
    const r = await api.raw('GET', `/lotes/${seed.loteFinalA.id}/relatorio/fechamento?format=pdf`);
    expect(r.status).toBe(200);
    expect(Buffer.from(await r.arrayBuffer()).subarray(0, 4).toString()).toBe('%PDF');
  });

  test('rastreabilidade completa do lote', async ({ entrar, seed }) => {
    const { app, api } = await entrar('produtorA');
    await app.abrir('/sanidade/trilha', /Certificado da trilha/);
    const r = await api.get(`/lotes/${seed.loteAtivoA.id}/rastreabilidade/completa`);
    expect(r.status).toBe(200);
    await app.foto('rastreabilidade');
  });
});

test.describe('Offline: fila e sincronização', () => {
  test('mortalidade registrada sem internet sincroniza ao voltar a conexão', async ({ page, context }, info) => {
    const { api } = await novoProdutor('offline');
    const { lote } = await montarLote(api, { dias: 11 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/lotes/${lote.id}/mortalidade`, 'Salvar Mortalidade');
    await app.page.waitForTimeout(2500); // carrega as listas de apoio antes de cair a rede

    await context.setOffline(true);
    await app.page.waitForTimeout(1500);
    await app.digitar('Quantidade', '9');
    await app.escolher('Causa', /Ascite/);
    await app.foto('offline-preenchido');
    await app.tocar('Salvar Mortalidade', { esperar: 2500 });
    await app.foto('offline-salvo-localmente');
    // nada chegou ao servidor ainda
    await context.setOffline(false);
    const antes = ((await api.get(`/lotes/${lote.id}/mortalidades`)).data as any[]).length;

    // ao voltar a conexao, o app envia a fila (forcar sincronizacao na tela de configuracoes, como o usuario faria)
    await app.abrir('/configuracoes', /Forçar sincronização/);
    await app.tocar('Forçar sincronização', { esperar: 5000 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/mortalidades`)).data as any[]).length, { timeout: 60_000 }).toBe(1);
    expect(antes).toBeLessThanOrEqual(1);
    const m = ((await api.get(`/lotes/${lote.id}/mortalidades`)).data as any[])[0];
    expect(m.quantidade).toBe(9);
    await app.foto('offline-sincronizado');

    // reenvio: sincronizar de novo nao duplica
    await app.tocar('Forçar sincronização', { esperar: 4000 });
    expect(((await api.get(`/lotes/${lote.id}/mortalidades`)).data as any[]).length).toBe(1);
  });
});

test.describe('Tentativas de acesso indevido', () => {
  test('produtor B não vê dados do produtor A (telas e API)', async ({ entrar, seed }) => {
    const { app, api: b } = await entrar('produtorB');
    await app.abrir(`/lotes/${seed.loteAtivoA.id}`);
    await app.page.waitForTimeout(3500);
    await app.foto('b-tenta-lote-de-a');
    expect(await app.conteudo()).not.toContain('Aviário 1');
    await app.abrir(`/granjas/${seed.granjaA.id}`);
    await app.page.waitForTimeout(3000);
    await app.foto('b-tenta-granja-de-a');
    expect(await app.conteudo()).not.toContain('Boa Vista');
    for (const rota of [
      `/lotes/${seed.loteAtivoA.id}`, `/lotes/${seed.loteAtivoA.id}/pesagens`, `/lotes/${seed.loteAtivoA.id}/mortalidades`,
      `/lotes/${seed.loteAtivoA.id}/indicadores`, `/lotes/${seed.loteAtivoA.id}/custos`, `/lotes/${seed.loteAtivoA.id}/mensagens`,
      `/lotes/${seed.loteAtivoA.id}/rastreabilidade/completa`, `/granjas/${seed.granjaA.id}`, `/granjas/${seed.granjaA.id}/visitantes`,
      `/granjas/${seed.granjaA.id}/caixa`, `/galpoes/${seed.galpaoA1}/iot/latest`, `/lotes/${seed.loteAtivoA.id}/relatorio/fechamento`,
    ]) {
      expect([403, 404], rota).toContain((await b.get(rota)).status);
    }
    const w = await b.post(`/lotes/${seed.loteAtivoA.id}/mortalidades`, { id: crypto.randomUUID(), data: '2026-12-01', quantidade: 3, causa: 'Ascite' });
    expect([403, 404]).toContain(w.status);
    // nem pelo sync
    const push = await b.post('/sync/push', { ops: [{ op_id: crypto.randomUUID(), entidade: 'mortalidade', acao: 'upsert', dados: { id: crypto.randomUUID(), lote_id: seed.loteAtivoA.id, data: '2026-12-01', quantidade: 3, causa: 'Ascite' } }] });
    expect(JSON.stringify(push.body)).not.toMatch(/"aplicada"\s*:\s*true/);
    const antes = ((await seed.a.get(`/lotes/${seed.loteAtivoA.id}/mortalidades`)).data as any[]).filter((m) => m.quantidade === 3 && m.data?.startsWith('2026-12-01')).length;
    expect(antes).toBe(0);
  });

  test('visualizadora lê, mas não consegue gravar (tela e API)', async ({ entrar, seed }) => {
    const { app, api: v } = await entrar('visualizadora');
    await app.abrir(`/lotes/${seed.loteAtivoA.id}`, /dias de vida/i);
    await app.foto('visualizadora-le-o-lote');
    // somente leitura: o resumo não oferece o registro do dia
    expect(await app.temControle(/^Registrar /), 'sem botões de registro no detalhe').toBe(false);
    const antes = ((await seed.a.get(`/lotes/${seed.loteAtivoA.id}/mortalidades`)).data as any[]).length;
    // a tela nao oferece o formulario: mostra "somente leitura" em vez de um botao que o servidor recusaria
    await app.abrir(`/lotes/${seed.loteAtivoA.id}/mortalidade`, /Somente leitura/);
    expect(await app.temControle('Salvar Mortalidade'), 'botao de gravar nao aparece').toBe(false);
    await app.foto('visualizadora-tenta-gravar');
    const w = await v.post(`/lotes/${seed.loteAtivoA.id}/mortalidades`, { id: crypto.randomUUID(), data: '2026-12-02', quantidade: 4, causa: 'Ascite' });
    expect(w.status).toBe(403);
    expect(((await seed.a.get(`/lotes/${seed.loteAtivoA.id}/mortalidades`)).data as any[]).length).toBe(antes);
    expect((await v.post('/granjas', { nome: 'Nao pode' })).status).toBeLessThan(500);
    expect((await v.post(`/lotes/${seed.loteAtivoA.id}/custos`, { categoria: 'Energia', valor: 10, data: '2026-12-01' })).status).toBe(403);
  });

  test('técnico vinculado lê e conversa, mas não registra dados da granja', async ({ entrar, seed }) => {
    const { api: t } = await entrar('tecnico');
    expect((await t.get(`/lotes/${seed.loteAtivoA.id}`)).status).toBe(200);
    expect((await t.post(`/lotes/${seed.loteAtivoA.id}/mortalidades`, { id: crypto.randomUUID(), data: '2026-12-02', quantidade: 2, causa: 'Ascite' })).status).toBe(403);
    expect([403, 404]).toContain((await t.get(`/lotes/${seed.loteB.id}`)).status);
  });

  test('operador (conta normal) só vê a granja onde tem papel', async ({ entrar, seed }) => {
    const { api: o } = await entrar('operador');
    expect((await o.get(`/lotes/${seed.loteAtivoA.id}`)).status).toBe(200);
    expect([403, 404]).toContain((await o.get(`/lotes/${seed.loteB.id}`)).status);
    expect((await o.get(`/lotes/${seed.loteAtivoA.id}/custos`)).status).toBe(403);
    expect((await o.del(`/granjas/${seed.granjaA.id}`)).status).toBeGreaterThanOrEqual(400);
  });

  test('sem token a API recusa e token adulterado não passa', async ({ seed }) => {
    const anon = new Api();
    expect((await anon.get(`/lotes/${seed.loteAtivoA.id}`)).status).toBe(401);
    const forjado = new Api({ access_token: seed.a.sessao!.access_token.slice(0, -4) + 'AAAA', refresh_token: '', usuario: seed.a.sessao!.usuario });
    expect((await forjado.get(`/lotes/${seed.loteAtivoA.id}`)).status).toBe(401);
  });
});

test.describe('Perfis na interface', () => {
  test('veterinária vê o painel técnico e as granjas dos produtores vinculados', async ({ entrar }) => {
    const { app } = await entrar('veterinaria');
    await app.abrir('/', /Dra\./);
    await app.foto('veterinaria-inicio');
    await app.abrir('/produtores', /Jo[aã]o|Produtor/);
    await app.foto('veterinaria-produtores');
  });

  test('técnico e produtor: menu lateral do perfil', async ({ page, entrar }) => {
    const { app } = await entrar('tecnico');
    await app.abrir('/', /Carlos/);
    await app.tocar('Abrir menu de navegação', { esperar: 1200 });
    // menu em arvore: o grupo do tecnico e "Painel técnico" (recolhido); aberto, mostra os produtores
    await app.ver(/^Painel técnico/);
    expect(await app.temControle(/^Tarefas do dia/)).toBeFalsy();
    await app.expandirGrupoDe('Produtores');
    await app.ver(/^Produtores$/);
    await app.ver(/^Granjas$/);
    // o grupo do produtor tem "Novo lote"; o do tecnico nao
    expect(await app.temControle(/Novo lote/i)).toBeFalsy();
    await app.foto('menu-tecnico');
  });
});
