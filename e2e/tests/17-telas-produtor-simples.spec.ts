import * as fs from 'fs';
import * as path from 'path';
import { Page } from '@playwright/test';
import { test } from '../support/fixtures';
import { App } from '../support/app';
import { Api, BASE, dataISO, novoProdutor, montarLote } from '../support/api';
import { esperarEstavel } from '../support/observador';

/**
 * Capturas do produtor simples (retorno do primeiro uso real, granja integrada):
 * início com as 3 ações do dia, detalhe do lote enxuto, botão + aberto, e os
 * formulários de pesagem, mortalidade e receber ração, no celular 390x844.
 * Cada tela também com FONTE GRANDE (escala 2.0 pedida; o app limita a 1.6).
 * Só roda com TELAS_DIR:
 *   TELAS_DIR=/telas/produtor-simples E2E_WORKERS=1 E2E_ARGS="tests/17-telas-produtor-simples.spec.ts" sh scripts/dev.sh e2e
 * O texto semântico vai para `<TELAS_DIR>/_textos/` (apoio à revisão, não versionado).
 */
const DIR = process.env.TELAS_DIR;

const CELULAR = { width: 390, height: 844 };

const ESCALAS = [
  { id: 'normal', sufixo: '', escala: null as number | null },
  { id: 'fonte-grande', sufixo: '-fonte-grande', escala: 2.0 },
];

async function longe(page: Page) {
  const tam = page.viewportSize();
  if (tam) await page.mouse.move(tam.width - 2, Math.round(tam.height * 0.6));
}

async function textoSemantico(page: Page): Promise<string> {
  return page.evaluate(() => {
    const host = document.querySelector('flt-semantics-host');
    if (!host) return '';
    const partes: string[] = [];
    host.querySelectorAll('*').forEach((el) => {
      const a = el.getAttribute('aria-label');
      if (a) partes.push(`[${a}]`);
      for (const n of Array.from(el.childNodes)) {
        if (n.nodeType === 3 && n.textContent?.trim()) partes.push(n.textContent.trim());
      }
    });
    return partes.join('\n');
  });
}

async function estavel(page: Page, extra = 0) {
  await esperarEstavel(page).catch(() => undefined);
  await page.waitForTimeout(800 + extra);
}

/** Fotografa e, se `quadros` > 1, rola e grava os quadros seguintes enquanto mudarem. */
async function capturar(page: Page, nome: string, quadros = 1) {
  await longe(page);
  await page.waitForTimeout(600);
  let ant = await page.screenshot({ path: path.join(DIR!, `${nome}.png`) });
  const txt = [await textoSemantico(page).catch(() => '')];
  const tam = page.viewportSize()!;
  for (let q = 1; q < quadros; q++) {
    await page.mouse.move(Math.round(tam.width / 2), Math.round(tam.height * 0.5));
    await page.mouse.wheel(0, Math.round(tam.height * 0.6));
    await page.waitForTimeout(900);
    await longe(page);
    await page.waitForTimeout(400);
    const b = await page.screenshot();
    if (b.equals(ant)) break;
    fs.writeFileSync(path.join(DIR!, `${nome}-rolada${q}.png`), b);
    txt.push(await textoSemantico(page).catch(() => ''));
    ant = b;
  }
  fs.writeFileSync(path.join(DIR!, '_textos', `${nome}.txt`), txt.join('\n-----\n'));
}

/** Produtor novo com um lote de 20 dias, uma pesagem e baixas, como no uso real. */
async function produtorComLote(prefixo: string): Promise<{ api: Api; lote: string }> {
  const { api } = await novoProdutor(prefixo);
  const lote = (await montarLote(api, { dias: 20, nome: 'Sítio Bicudos' })).lote.id;
  const pesagem = { data: dataISO(1), metodo: 'grupo', items: [{ quantidade: 10, peso_g: 8900 }, { quantidade: 10, peso_g: 9100 }] };
  let r = await api.post(`/lotes/${lote}/pesagens`, { id: crypto.randomUUID(), ...pesagem });
  if (r.status >= 300) r = await api.post(`/lotes/${lote}/pesagens`, pesagem);
  if (r.status >= 300) console.warn('pesagem do cenário recusada', r.status, JSON.stringify(r.body));
  for (const [dias, q] of [[2, 14], [1, 9]] as const) {
    const m = await api.post(`/lotes/${lote}/mortalidades`, { id: crypto.randomUUID(), data: dataISO(dias), quantidade: q, causa: 'Ascite' });
    if (m.status >= 300) console.warn('mortalidade do cenário recusada', m.status, JSON.stringify(m.body));
  }
  return { api, lote };
}

test.describe('telas do produtor simples (celular)', () => {
  test.skip(!DIR, 'defina TELAS_DIR para gerar as capturas');
  test.use({ viewport: CELULAR });
  test.beforeAll(() => { if (DIR) fs.mkdirSync(path.join(DIR, '_textos'), { recursive: true }); });

  for (const e of ESCALAS) {
    test(`produtor ${e.id}`, async ({ page }, info) => {
      test.setTimeout(600_000);
      const { api, lote } = await produtorComLote(`simples-${e.id}`);
      const app = await App.comSessao(page, info, api);
      // A escala só vale se vier no endereço da primeira página (build E2E).
      if (e.escala) await page.goto(`${BASE}/?escala_texto=${e.escala}#/`);
      await app.abrir('/');
      await app.naoVer(/Sincronizando dados|Carregando seus lotes/, 90_000).catch(() => undefined);
      await estavel(page, 1500);
      await capturar(page, `p01-inicio${e.sufixo}`, 3);

      await app.abrir(`/lotes/${lote}`);
      await estavel(page, 1500);
      await capturar(page, `p02-lote-resumo${e.sufixo}`, 3);

      // Botão + (ações rápidas) aberto: tem de ficar acima da barra de navegação.
      await app.abrir(`/lotes/${lote}`);
      await estavel(page, 800);
      await app.tocar(/Ações rápidas/, { esperar: 900 });
      await capturar(page, `p03-lote-botao-mais${e.sufixo}`);
      await page.keyboard.press('Escape');
      await app.tocar(/Fechar ações rápidas/, { esperar: 600 }).catch(() => undefined);

      await app.abrir(`/lotes/${lote}/pesagem`);
      await estavel(page, 1000);
      await capturar(page, `p04-pesagem${e.sufixo}`, 3);

      await app.abrir(`/lotes/${lote}/mortalidade`);
      await estavel(page, 1000);
      await capturar(page, `p05-mortalidade${e.sufixo}`, 3);

      await app.abrir(`/lotes/${lote}/recebimento`);
      await estavel(page, 1000);
      await capturar(page, `p06-receber-racao${e.sufixo}`);
      await app.tocar(/Mais detalhes/, { esperar: 900 });
      await capturar(page, `p07-receber-racao-mais-detalhes${e.sufixo}`, 3);
    });
  }
});
