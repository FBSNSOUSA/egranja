import * as fs from 'fs';
import * as path from 'path';
import { Page } from '@playwright/test';
import { test } from '../support/fixtures';
import { App } from '../support/app';
import { dadosDoSeed } from '../support/api';
import { esperarEstavel } from '../support/observador';

/**
 * Capturas das telas redesenhadas da Granjex (celular 390x844 e desktop 1280x900)
 * para revisão humana. Só roda com TELAS_DIR definido (pasta de saída), por exemplo:
 *   TELAS_DIR=/telas npx playwright test tests/13-telas-granjex.spec.ts
 * O resultado revisado fica em docs/refatoracao/telas-granjex/.
 */
const DIR = process.env.TELAS_DIR;

const VIEWPORTS = [
  { id: 'celular', width: 390, height: 844 },
  { id: 'desktop', width: 1280, height: 900 },
];

async function foto(page: Page, nome: string, vp: string) {
  // tira o mouse de cima de botões (tooltip e realce de hover não entram no print)
  const tam = page.viewportSize();
  if (tam) await page.mouse.move(tam.width - 2, Math.round(tam.height * 0.6));
  await page.waitForTimeout(600);
  await page.screenshot({ path: path.join(DIR!, `${nome}-${vp}.png`) });
}

/** O Flutter desenha só a janela: para ver o resto, rola com a roda do mouse. */
async function rolada(page: Page, nome: string, vp: string, dy = 640) {
  const tam = page.viewportSize();
  if (tam) await page.mouse.move(Math.round(tam.width / 2), Math.round(tam.height * 0.6));
  await page.mouse.wheel(0, dy);
  await page.waitForTimeout(900);
  await foto(page, nome, vp);
}

/** Espera a primeira sincronização do aparelho terminar. */
async function semSincronizar(app: App) {
  await app.naoVer(/Sincronizando dados|Carregando seus lotes/, 90_000).catch(() => undefined);
}

async function estavel(page: Page) {
  await esperarEstavel(page).catch(() => undefined);
  await page.waitForTimeout(800);
}

for (const vp of VIEWPORTS) {
  test.describe(`telas Granjex ${vp.id}`, () => {
    test.skip(!DIR, 'defina TELAS_DIR para gerar as capturas');
    // cada captura entra com a própria sessão: podem rodar em paralelo
    test.describe.configure({ mode: 'parallel' });
    test.use({ viewport: { width: vp.width, height: vp.height } });

    test.beforeAll(() => { if (DIR) fs.mkdirSync(DIR, { recursive: true }); });

    test(`abertura e login (${vp.id})`, async ({ page }, info) => {
      // Abertura HTML: segura o bootstrap do Flutter para fotografar a abertura.
      await page.route('**/flutter_bootstrap.js', (r) => r.abort());
      await page.goto('/#/login');
      await page.waitForTimeout(800);
      await foto(page, '01-abertura', vp.id);
      await page.unroute('**/flutter_bootstrap.js');

      const app = new App(page, info);
      await page.goto('about:blank');
      await app.abrir('/login', 'Entrar');
      await estavel(page);
      await foto(page, '02-login', vp.id);
    });

    test(`painel inicial (${vp.id})`, async ({ page }, info) => {
      const { app } = await App.como(page, info, 'produtorA');
      await app.abrir('/');
      // primeiro quadro com a sincronização inicial (cache local vazio)
      await page.waitForTimeout(1200);
      await foto(page, '03-inicio-sincronizando', vp.id);
      await semSincronizar(app);
      await estavel(page);
      await foto(page, '04-inicio-produtor', vp.id);
    });

    test(`painel do técnico (${vp.id})`, async ({ page }, info) => {
      const { app } = await App.como(page, info, 'tecnico');
      await app.abrir('/');
      await semSincronizar(app);
      await estavel(page);
      await foto(page, '05-inicio-tecnico', vp.id);
    });

    test(`lote: resumo e pesagens (${vp.id})`, async ({ page }, info) => {
      const s = await dadosDoSeed();
      const { app } = await App.como(page, info, 'produtorA');
      await app.abrir(`/lotes/${s.loteAtivoA.id}`);
      await estavel(page);
      await foto(page, '06-lote-resumo', vp.id);
      await rolada(page, '06b-lote-resumo-rolada', vp.id);
      await app.tocar(/^Pesagens/, { esperar: 1500 }).catch(() => undefined);
      // a primeira carga do aparelho mostra "Recebendo dados do servidor…"
      // (key pesagens_sincronizando); o print é da lista já completa
      await app.naoVer(/Recebendo dados do servidor/, 60_000);
      await estavel(page);
      await foto(page, '07-lote-pesagens', vp.id);
      await rolada(page, '07b-lote-pesagens-rolada', vp.id);
      for (const [aba, nome] of [
        [/^Mortalidade/, '07c-lote-aba-mortalidade'],
        [/^Ração/, '07d-lote-aba-racao'],
        [/^Água/, '07e-lote-aba-agua'],
        [/^Linha do tempo/, '07f-lote-aba-linha-do-tempo'],
      ] as const) {
        await app.tocar(aba, { esperar: 1200 }).catch(() => undefined);
        await estavel(page);
        await foto(page, nome, vp.id);
      }
    });

    test(`nova pesagem (${vp.id})`, async ({ page }, info) => {
      const s = await dadosDoSeed();
      const { app } = await App.como(page, info, 'produtorA');
      await app.abrir(`/lotes/${s.loteAtivoA.id}/pesagem`);
      await estavel(page);
      await app.tocar('Ave a ave', { esperar: 800 }).catch(() => undefined); // "Por lote" é o padrão
      await estavel(page);
      await foto(page, '08-pesagem-ave-a-ave-vazia', vp.id);
      // pesa algumas aves no campo grande (rótulo acessível do campo de peso)
      // Pesos coerentes com o lote do seed (1,30 kg aos 24 dias, padrão 1.322 g):
      // a média fica perto de 1.308 g, "dentro do esperado" como no resumo.
      const pesos = ['1310', '1285', '1342', '1268', '1330', '1295', '1356', '1274', '1318', '1302', '1289', '1331'];
      const campo = page.locator('input[aria-label*="Peso" i]').first();
      if (await campo.count()) {
        for (const p of pesos) {
          await campo.click({ timeout: 3_000 }).catch(() => campo.focus());
          await page.keyboard.type(p, { delay: 10 });
          await page.keyboard.press('Enter');
          await page.waitForTimeout(250);
        }
      }
      await estavel(page);
      await foto(page, '09-pesagem-ave-a-ave-com-aves', vp.id);
      await rolada(page, '09b-pesagem-ave-a-ave-rolada', vp.id);
    });

    test(`pesagem por lote e balança (${vp.id})`, async ({ page }, info) => {
      const s = await dadosDoSeed();
      const { app } = await App.como(page, info, 'produtorA');
      await app.abrir(`/lotes/${s.loteAtivoA.id}/pesagem`);
      await estavel(page);
      await app.tocar(/Por lote/, { esperar: 1000 }).catch(() => undefined);
      await estavel(page);
      await foto(page, '10-pesagem-por-lote', vp.id);
      // tara e aves por pesagem: ficam guardadas para as próximas pesagens
      await app.digitar('Tara (caixa ou gaiola)', '1.200').catch(() => undefined);
      await app.digitar('Aves por pesagem', '10').catch(() => undefined);
      await app.digitar('Peso na balança', '14.350').catch(() => undefined);
      await estavel(page);
      await foto(page, '10b-pesagem-por-lote-preenchida', vp.id);
      await app.tocar(/Balan[cç]a/, { esperar: 1000 }).catch(() => undefined);
      // com um grupo preenchido, o app pede confirmação antes de descartar
      await app.tocar(/Trocar e descartar/, { esperar: 1000 }).catch(() => undefined);
      await estavel(page);
      await foto(page, '11-pesagem-balanca', vp.id);
    });

    test(`registros diários (${vp.id})`, async ({ page }, info) => {
      const s = await dadosDoSeed();
      const { app } = await App.como(page, info, 'produtorA');
      for (const [rota, nome] of [
        ['mortalidade', '12-mortalidade'],
        ['consumo', '13-racao-consumo'],
        ['agua', '14-agua-consumo'],
        ['recebimento', '15-racao-recebimento'],
      ] as const) {
        await app.abrir(`/lotes/${s.loteAtivoA.id}/${rota}`);
        await estavel(page);
        await foto(page, nome, vp.id);
      }
    });

    test(`somente leitura e dinheiro (${vp.id})`, async ({ page }, info) => {
      const s = await dadosDoSeed();
      const { app } = await App.como(page, info, 'visualizadora');
      await app.abrir(`/lotes/${s.loteAtivoA.id}/pesagem`);
      await estavel(page);
      await foto(page, '16-pesagem-visualizadora', vp.id);
    });

    test(`campo de dinheiro (${vp.id})`, async ({ page }, info) => {
      const { app } = await App.como(page, info, 'produtorA');
      await app.abrir('/financeiro/custos/novo');
      await estavel(page);
      const valor = page.locator('input[aria-label*="Valor" i]').first();
      if (await valor.count()) {
        await valor.click({ timeout: 3_000 }).catch(() => valor.focus());
        await page.keyboard.type('1.234,56', { delay: 15 });
      }
      await page.waitForTimeout(500);
      await foto(page, '17-custo-valor-1234-56', vp.id);
    });

    test(`financeiro e clima (${vp.id})`, async ({ page }, info) => {
      const { app } = await App.como(page, info, 'produtorA');
      // o resumo escolhe o primeiro lote ativo assim que a lista chega do servidor
      await app.abrir('/');
      await semSincronizar(app);
      for (const [rota, nome] of [
        ['/financeiro', '18-financeiro-resumo'],
        ['/financeiro/custos', '19-financeiro-custos'],
        ['/clima', '20-clima'],
      ] as const) {
        await app.abrir(rota);
        await estavel(page);
        await foto(page, nome, vp.id);
      }
      await rolada(page, '20b-clima-rolada', vp.id);
    });
  });
}
