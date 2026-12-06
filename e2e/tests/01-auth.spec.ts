import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { Api, CONTAS, mailpitLimpar, mailpitUltimo, Perfil } from '../support/api';

const AVISO = '2026-12-03';
const TERMO = '2026-12-06';

async function loginPelaTela(app: App, email: string, senha: string) {
  await app.abrir('/login', 'Entrar');
  await app.digitar('E-mail', email);
  await app.digitar('Senha', senha);
  await app.tocar('Entrar', { esperar: 800 });
}

test.describe('Autenticação', () => {
  const perfis: Array<[Perfil, RegExp]> = [
    ['produtorA', /Jo[aã]o/], ['produtorB', /Maria/], ['tecnico', /Carlos/], ['visualizadora', /Ana/],
    ['admin', /Administradora/], ['operador', /Pedro/], ['veterinaria', /Dra\./],
  ];
  for (const [perfil, saudacao] of perfis) {
    test(`login pela tela: ${perfil}`, async ({ page }, info) => {
      const app = new App(page, info);
      await loginPelaTela(app, CONTAS[perfil].email, CONTAS[perfil].senha);
      await app.ver(saudacao, 30_000);
      await app.foto(`inicio-${perfil}`);
      expect(await app.hash()).not.toContain('login');
    });
  }

  test('login com senha errada mostra o erro e não entra', async ({ page }, info) => {
    const app = new App(page, info);
    await loginPelaTela(app, CONTAS.produtorB.email, 'senha-errada-123');
    await app.ver(/incorretos/);
    await app.foto('erro-login');
    expect(await app.hash()).toContain('login');
  });

  test('sem sessão, uma rota protegida leva ao login e volta depois de entrar', async ({ page }, info) => {
    const app = new App(page, info);
    await app.abrir('/financeiro');
    await app.ver('Entrar');
    expect(await app.hash()).toContain('login');
    await app.digitar('E-mail', CONTAS.produtorA.email);
    await app.digitar('Senha', CONTAS.produtorA.senha);
    await app.tocar('Entrar', { esperar: 1500 });
    await app.ver(/CUSTO TOTAL|Lote/, 30_000);
    expect(await app.hash()).toContain('financeiro');
  });

  test('logout pelo menu volta ao login e revoga o refresh token', async ({ page, entrar }) => {
    const { app, api } = await entrar('produtorA');
    const refresh = api.sessao!.refresh_token;
    await app.abrir('/', /Jo[aã]o/);
    await app.menu('Sair');
    await app.ver('Entrar', 15_000);
    expect(await app.hash()).toContain('login');
    await app.foto('depois-do-logout');
    const r = await api.raw('POST', '/auth/refresh', { refresh_token: refresh });
    expect(r.status).toBe(401);
  });

  test('cadastro de produtor pela tela, com aviso de privacidade', async ({ page }, info) => {
    const app = new App(page, info);
    const email = `novo.${Date.now()}@granjex.dev`;
    await app.abrir('/register', 'Crie sua conta');
    await app.digitar('Nome completo', 'Produtor Teste E2E');
    await app.digitar('E-mail', email);
    await app.digitar('Celular com DDD', '49999990000');
    await app.digitar('Senha', 'Teste@E2E2026');
    await app.digitar('Confirmar senha', 'Teste@E2E2026');
    await app.foto('cadastro-preenchido');
    await app.tocar('Criar Conta', { esperar: 1200 });
    // sem aceitar o aviso, nao cria
    expect((await Api.login(email, 'Teste@E2E2026').catch(() => null))).toBeNull();
    await app.tocar(/Li e aceito o Termo de Uso/);
    await app.tocar('Criar Conta', { esperar: 2500 });
    await app.foto('cadastro-enviado');
    const api = await Api.login(email, 'Teste@E2E2026');
    const perfil = await api.get('/auth/profile');
    expect(perfil.status).toBe(200);
    expect(perfil.data.tipo).toBe('produtor');
  });

  test('cadastro público ignora o tipo "admin" e cria produtor', async () => {
    const email = `adm${Date.now()}@granjex.dev`;
    const r = await fetch(`${process.env.BASE_URL || 'http://localhost:18000'}/api/v1/auth/register`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ nome: 'X Y', email, senha: 'Teste@E2E2026', tipo: 'admin', telefone: '49999990002', aceite_privacidade_versao: AVISO, aceite_termo_uso_versao: TERMO }),
    });
    expect(r.status).toBeLessThan(300);
    const api = await Api.login(email, 'Teste@E2E2026');
    expect((await api.get('/auth/profile')).data.tipo).toBe('produtor');
    expect((await api.get('/admin/tecnicos')).status).toBe(403);
  });

  test('esqueci a senha: link no Mailpit, nova senha e novo login', async ({ page }, info) => {
    const app = new App(page, info);
    // conta propria do teste, para nao mexer nas contas do seed
    const email = `reset.${Date.now()}@granjex.dev`;
    const reg = await fetch(`${process.env.BASE_URL || 'http://localhost:18000'}/api/v1/auth/register`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ nome: 'Reset Teste', email, senha: 'Antiga@E2E2026', telefone: '49999990001', aceite_privacidade_versao: AVISO, aceite_termo_uso_versao: TERMO }),
    });
    expect(reg.status).toBeLessThan(300);
    await mailpitLimpar();
    await app.abrir('/login', 'Entrar');
    await app.tocar('Esqueceu a senha?');
    await app.ver('Esqueceu sua senha?');
    await app.digitar('Email', email);
    await app.foto('esqueci-senha');
    await app.tocar('Enviar', { esperar: 1500 });
    const msg = await mailpitUltimo(email);
    const m = msg.texto.match(/redefinir-senha\?token=([A-Za-z0-9_\-%.]+)/);
    expect(m, 'link de redefinição no e-mail').not.toBeNull();
    await app.abrir(`/redefinir-senha?token=${m![1]}`, 'Crie uma nova senha');
    await app.digitar('Nova senha', 'Nova@E2E2026x');
    await app.digitar('Confirmar nova senha', 'Nova@E2E2026x');
    await app.foto('redefinir-senha');
    await app.tocar('Salvar nova senha', { esperar: 2500 });
    await app.foto('senha-redefinida');
    await expect(Api.login(email, 'Antiga@E2E2026')).rejects.toThrow();
    const api = await Api.login(email, 'Nova@E2E2026x');
    expect(api.sessao).toBeTruthy();
    // o mesmo link nao vale duas vezes
    const r = await fetch(`${process.env.BASE_URL || 'http://localhost:18000'}/api/v1/auth/reset-password`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ token: m![1], nova_senha: 'Outra@E2E2026x', senha: 'Outra@E2E2026x' }),
    });
    expect(r.status).toBeGreaterThanOrEqual(400);
  });
});
