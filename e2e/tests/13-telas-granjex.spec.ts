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

async function foto(page: Page, nome: string, vp: string, inteira = false) {
  await page.waitForTimeout(600);
  await page.screenshot({ path: path.join(DIR!, `${nome}-${vp}.png`), fullPage: inteira });
}

async function estavel(page: Page) {
  await esperarEstavel(page).catch(() => undefined);
  await page.waitForTimeout(800);
}

for (const vp of VIEWPORTS) {
  test.describe(`telas Granjex ${vp.id}`, () => {
    test.skip(!DIR, 'defina TELAS_DIR para gerar as capturas');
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
      await estavel(page);
      await foto(page, '04-inicio-produtor', vp.id);
      await foto(page, '04b-inicio-produtor-inteira', vp.id, true);
    });

    test(`painel do técnico (${vp.id})`, async ({ page }, info) => {
      const { app } = await App.como(page, info, 'tecnico');
      await app.abrir('/');
      await estavel(page);
      await foto(page, '05-inicio-tecnico', vp.id);
    });

    test(`lote: resumo e pesagens (${vp.id})`, async ({ page }, info) => {
      const s = await dadosDoSeed();
      const { app } = await App.como(page, info, 'produtorA');
      await app.abrir(`/lotes/${s.loteAtivoA.id}`);
      await estavel(page);
      await foto(page, '06-lote-resumo', vp.id);
      await foto(page, '06b-lote-resumo-inteira', vp.id, true);
      await app.tocar(/^Pesagens/, { esperar: 1500 }).catch(() => undefined);
      await estavel(page);
      await foto(page, '07-lote-pesagens', vp.id);
      await foto(page, '07b-lote-pesagens-inteira', vp.id, true);
    });

    test(`nova pesagem (${vp.id})`, async ({ page }, info) => {
      const s = await dadosDoSeed();
      const { app } = await App.como(page, info, 'produtorA');
      await app.abrir(`/lotes/${s.loteAtivoA.id}/pesagem`);
      await estavel(page);
      await foto(page, '08-pesagem-ave-a-ave-vazia', vp.id);
      // pesa algumas aves no campo grande (rótulo acessível do campo de peso)
      const pesos = ['1180', '1215', '1090', '1302', '1150', '1238', '1175', '1260', '1012', '1199', '1221', '1167'];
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
      await foto(page, '09b-pesagem-ave-a-ave-inteira', vp.id, true);
    });

    test(`pesagem por lote e balança (${vp.id})`, async ({ page }, info) => {
      const s = await dadosDoSeed();
      const { app } = await App.como(page, info, 'produtorA');
      await app.abrir(`/lotes/${s.loteAtivoA.id}/pesagem`);
      await estavel(page);
      await app.tocar(/Por lote/, { esperar: 1000 }).catch(() => undefined);
      await estavel(page);
      await foto(page, '10-pesagem-por-lote', vp.id);
      await app.tocar(/Balan[cç]a/, { esperar: 1000 }).catch(() => undefined);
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
  });
}
