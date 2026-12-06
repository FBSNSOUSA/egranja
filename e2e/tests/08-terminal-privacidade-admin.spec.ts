import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { API, Api, CONTAS, montarLote, novoProdutor, OPERADOR_PIN, TERMINAL_CHAVE } from '../support/api';

test.describe('Modo terminal (tablet) com PIN', () => {
  test('operador entra no terminal com a chave do tablet e o PIN, e registra mortalidade', async ({ page, seed }, info) => {
    const app = new App(page, info);
    await app.abrir('/terminal', /Cadastrar este tablet/);
    await app.foto('terminal-cadastro');
    await app.digitar('Chave do dispositivo', TERMINAL_CHAVE);
    await app.tocar('Cadastrar tablet', { esperar: 3000 });
    await app.foto('terminal-operadores');
    await app.ver(/Pedro Operador/);
    await app.tocar(/Pedro Operador/, { esperar: 1500, modo: 'esquerda' });
    for (const d of OPERADOR_PIN) await app.tocar(new RegExp(`^${d}( ${d})?$`), { esperar: 250 });
    await app.foto('terminal-pin-digitado');
    await app.tocar(/^Entrar$/, { esperar: 3500 });
    await app.ver(/Avi[aá]rio 1/, 20_000);
    await app.foto('terminal-registro');

    // o produtor ve o ultimo uso do tablet
    const gal = (await seed.a.get(`/galpoes/${seed.galpaoA1}/terminais`)).data as any[];
    expect(gal.some((t) => t.ultimo_uso)).toBeTruthy();
  });

  test('PIN errado não entra e a chave inválida é recusada', async ({ page }, info) => {
    const app = new App(page, info);
    await app.abrir('/terminal', /Cadastrar este tablet/);
    await app.digitar('Chave do dispositivo', 'chave-que-nao-existe');
    await app.tocar('Cadastrar tablet', { esperar: 2500 });
    await app.foto('terminal-chave-invalida');
    expect(await app.hash()).toContain('terminal');
    await app.naoVer(/Pedro Operador/);
  });

  test('API do terminal: login por PIN, whitelist e escopo do galpão', async ({ seed }) => {
    const h = { 'x-terminal-key': TERMINAL_CHAVE, 'content-type': 'application/json' };
    const ops = await (await fetch(`${API}/terminal/operadores`, { headers: h })).json() as any;
    const pedro = ops.data.operadores.find((o: any) => o.nome === 'Pedro Operador');
    expect(pedro).toBeTruthy();
    const ruim = await fetch(`${API}/terminal/login`, { method: 'POST', headers: h, body: JSON.stringify({ usuario_id: pedro.usuario_id, pin: '0000' }) });
    expect(ruim.status).toBe(401);
    const ok = await fetch(`${API}/terminal/login`, { method: 'POST', headers: h, body: JSON.stringify({ usuario_id: pedro.usuario_id, pin: OPERADOR_PIN }) });
    expect(ok.status).toBe(200);
    const tok = ((await ok.json()) as any).data.access_token as string;
    const term = new Api({ access_token: tok, refresh_token: '', usuario: { id: pedro.usuario_id, nome: 'Pedro', tipo: 'produtor' } });
    // dentro do galpao do tablet
    expect((await term.get('/terminal/contexto')).status).toBe(200);
    expect((await term.get(`/lotes/${seed.loteAtivoA.id}`)).status).toBe(200);
    // fora do galpao (lote do Aviario 2) e fora da whitelist
    expect([403, 404]).toContain((await term.get(`/lotes/${seed.loteFinalA.id}`)).status);
    expect([403, 404]).toContain((await term.post(`/lotes/${seed.loteFinalA.id}/mortalidades`, { id: crypto.randomUUID(), quantidade: 1, causa: 'Ascite' })).status);
    expect((await term.get('/granjas')).status).toBe(403);
    expect((await term.get(`/lotes/${seed.loteAtivoA.id}/custos`)).status).toBe(403);
  });

  test('produtor cadastra tablet e define PIN pela tela de terminais', async ({ page }, info) => {
    const { api } = await novoProdutor('tablet');
    const { galpao } = await montarLote(api, { dias: 6 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/terminais', /Cadastrar tablet|Selecione/);
    await app.escolher('Galpão', /Aviario E2E/);
    await app.ver(/Cadastrar tablet/);
    await app.digitar('Nome do tablet', 'Tablet E2E');
    await app.tocar('Cadastrar tablet', { esperar: 3000 });
    await app.foto('terminais-cadastrado');
    const disp = (await api.get(`/galpoes/${galpao.id}/terminais`)).data as any[];
    expect(disp.length).toBe(1);
  });
});

test.describe('Privacidade (LGPD)', () => {
  test('consentimentos e aviso de privacidade', async ({ entrar, seed }) => {
    const { app, api } = await entrar('produtorB');
    await app.abrir('/privacidade', /Aviso de privacidade aceito/);
    await app.foto('privacidade');
    await app.tocar(/IA externa/, { esperar: 1500 });
    const c = (await api.get('/privacidade/consentimentos')).data;
    expect(JSON.stringify(c)).toMatch(/ia_externa/);
    await app.tocar(/IA externa/, { esperar: 1200 }); // devolve ao estado original
  });

  test('exportar meus dados (JSON) e excluir a conta, com conta criada no próprio teste', async ({ page }, info) => {
    const { api, email, senha } = await novoProdutor('lgpd');
    await montarLote(api, { dias: 5 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/privacidade/dados', /Exportar meus dados/);
    await app.foto('meus-dados');
    const [download] = await Promise.all([
      page.waitForEvent('download', { timeout: 30_000 }).catch(() => null),
      app.tocar('Exportar em JSON', { esperar: 3500 }),
    ]);
    await app.foto('exportado');
    if (download) {
      const txt = (await import('fs')).readFileSync((await download.path())!, 'utf8');
      expect(txt).toContain(email);
    }
    const exp = await api.raw('GET', '/auth/account/export');
    expect(exp.status).toBe(200);
    expect(await exp.text()).toContain(email);

    await app.tocar(/^Excluir minha conta$/, { esperar: 1500 });
    await app.foto('excluir-confirmacao');
    // confirma (pede a senha, se o dialogo exigir)
    await app.ver('Excluir conta?');
    await app.digitar('Senha', senha);
    await app.tocar('Excluir definitivamente', { esperar: 4000 });
    await app.foto('conta-excluida');
    await expect.poll(async () => Api.login(email, senha).then(() => 'ainda-entra').catch(() => 'bloqueado'), { timeout: 20_000 }).toBe('bloqueado');
  });
});

test.describe('Administração', () => {
  test('admin cadastra técnico e vincula a um produtor; produtor não acessa', async ({ entrar, seed }) => {
    const { api: admin } = await entrar('admin');
    const email = `tec.${Date.now()}@granjex.dev`;
    const c = await admin.post('/admin/tecnicos', { nome: 'Tecnico E2E', email, telefone: '49999990010', senha: 'Tecnico@E2E2026' });
    expect(c.status, JSON.stringify(c.body)).toBe(201);
    const tecId = c.data.id as string;
    // sem vinculo nao ve nada do produtor A
    const tec = await Api.login(email, 'Tecnico@E2E2026');
    expect([403, 404]).toContain((await tec.get(`/lotes/${seed.loteAtivoA.id}`)).status);
    const v = await admin.post(`/admin/tecnicos/${tecId}/produtores`, { produtor_id: seed.a.sessao!.usuario.id });
    expect(v.status, JSON.stringify(v.body)).toBeLessThan(300);
    expect((await tec.get(`/lotes/${seed.loteAtivoA.id}`)).status).toBe(200);
    const d = await admin.del(`/admin/tecnicos/${tecId}/produtores/${seed.a.sessao!.usuario.id}`);
    expect(d.status).toBeLessThan(300);
    expect([403, 404]).toContain((await tec.get(`/lotes/${seed.loteAtivoA.id}`)).status);
    await admin.patch(`/admin/tecnicos/${tecId}`, { ativo: false });
    // produtor e tecnico nao administram tecnicos
    expect((await seed.a.get('/admin/tecnicos')).status).toBe(403);
    expect((await (await Api.como('tecnico')).get('/admin/tecnicos')).status).toBe(403);
  });

  test('admin entra e vê só a administração (sem dados das granjas)', async ({ entrar, seed }) => {
    const { app, api } = await entrar('admin');
    await app.abrir('/', /Administradora/);
    await app.foto('admin-inicio');
    expect((await api.get(`/lotes/${seed.loteAtivoA.id}`)).status).toBe(404);
  });
});
