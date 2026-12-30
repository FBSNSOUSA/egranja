import * as fs from 'fs';
import * as path from 'path';
import { deflateSync } from 'node:zlib';
import { Page, TestInfo } from '@playwright/test';
import { test } from '../support/fixtures';
import { App } from '../support/app';
import { Api, CONTAS, Perfil, dadosDoSeed, novoProdutor, montarLote } from '../support/api';
import { esperarEstavel } from '../support/observador';

/**
 * Capturas das telas que vieram das fichas em papel da integradora (Ondas A a C2,
 * D102 a D139), celular 390x844 e desktop 1280x900, com o perfil que usa cada uma.
 * Mesmo esquema do spec 14 (só roda com TELAS_DIR):
 *   TELAS_DIR=/telas/fichas E2E_WORKERS=1 E2E_ARGS="tests/16-telas-fichas.spec.ts" sh scripts/dev.sh e2e
 * Telas que rolam gravam os quadros seguintes como `<nome>-rolada<N>-<vp>.png`.
 * O texto semântico vai para `<TELAS_DIR>/_textos/` (apoio à revisão, não versionado).
 */
const DIR = process.env.TELAS_DIR;

const VIEWPORTS = [
  { id: 'celular', width: 390, height: 844 },
  { id: 'desktop', width: 1280, height: 900 },
];

interface Ctx { page: Page; app: App; vp: string; lote: string; api: Api }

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
async function capturar(c: Ctx, nome: string, quadros = 1, y = 0.6) {
  const { page, vp } = c;
  await longe(page);
  await page.waitForTimeout(600);
  let ant = await page.screenshot({ path: path.join(DIR!, `${nome}-${vp}.png`) });
  const txt = [await textoSemantico(page).catch(() => '')];
  const tam = page.viewportSize()!;
  for (let q = 1; q < quadros; q++) {
    await page.mouse.move(Math.round(tam.width / 2), Math.round(tam.height * y));
    await page.mouse.wheel(0, Math.round(tam.height * 0.7));
    await page.waitForTimeout(900);
    await longe(page);
    await page.waitForTimeout(400);
    const b = await page.screenshot();
    if (b.equals(ant)) break;
    fs.writeFileSync(path.join(DIR!, `${nome}-rolada${q}-${vp}.png`), b);
    txt.push(await textoSemantico(page).catch(() => ''));
    ant = b;
  }
  fs.writeFileSync(path.join(DIR!, '_textos', `${nome}-${vp}.txt`), txt.join('\n-----\n'));
}

/** Volta a lista para o topo (a aba guarda a rolagem entre visitas). */
async function topo(page: Page) {
  const tam = page.viewportSize()!;
  await page.mouse.move(Math.round(tam.width / 2), Math.round(tam.height * 0.6));
  for (let i = 0; i < 12; i++) { await page.mouse.wheel(0, -3000); await page.waitForTimeout(120); }
  await page.waitForTimeout(500);
}

/** Rola (roda do mouse no meio da tela) até o texto aparecer na árvore semântica. */
async function rolarAteTexto(page: Page, t: string | RegExp, max = 20) {
  const tam = page.viewportSize()!;
  const loc = page.locator('flt-semantics-host').getByText(t).or(page.getByLabel(t)).first();
  for (let i = 0; i < max; i++) {
    if (await loc.count()) {
      const box = await loc.boundingBox();
      if (box && box.y > 60 && box.y < tam.height * 0.5) return;
    }
    await page.mouse.move(Math.round(tam.width / 2), Math.round(tam.height * 0.6));
    await page.mouse.wheel(0, 250);
    await page.waitForTimeout(350);
  }
}

/** Toca no botão [nome] mais próximo (abaixo/na linha) do texto âncora. */
async function tocarPerto(page: Page, ancora: string | RegExp, nome: string | RegExp) {
  const la = page.locator('flt-semantics-host').getByText(ancora).or(page.getByLabel(ancora)).first();
  const a = (await la.count()) ? await la.boundingBox({ timeout: 5_000 }) : null;
  const bts = page.getByRole('button', { name: nome });
  let melhor = -1; let dist = Infinity;
  for (let i = 0; i < (await bts.count()); i++) {
    const b = await bts.nth(i).boundingBox();
    if (!a || !b) continue;
    const d = Math.abs(b.y - a.y);
    if (d < dist) { dist = d; melhor = i; }
  }
  if (melhor < 0) throw new Error(`botão ${nome} perto de ${ancora}`);
  await bts.nth(melhor).click({ timeout: 5_000 }).catch(() => bts.nth(melhor).dispatchEvent('click'));
  await page.waitForTimeout(900);
}

// ── foto de anotação: PNG cinza, a largura escolhe a leitura do mock (D101/D137) ──
function png(w: number, h = 48): Buffer {
  const crcTable = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
  const crc = (b: Buffer) => { let c = 0xffffffff; for (const x of b) c = crcTable[(c ^ x) & 0xff] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const chunk = (t: string, d: Buffer) => { const l = Buffer.alloc(4); l.writeUInt32BE(d.length); const td = Buffer.concat([Buffer.from(t), d]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([l, td, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 0;
  const raw = Buffer.alloc((w + 1) * h, 200);
  for (let y = 0; y < h; y++) raw[y * (w + 1)] = 0;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}

/** Toca em "Escolher arquivo" (aceita o consentimento no 1º uso) e devolve o seletor; tenta 2 vezes. */
async function escolherArquivo(app: App, page: Page) {
  for (let t = 0; ; t++) {
    const chooserP = page.waitForEvent('filechooser', { timeout: 25_000 });
    await app.tocar(/Escolher arquivo/, { esperar: 500, modo: t === 0 ? 'centro' : 'semantico' });
    // o consentimento (1º uso) pode aparecer depois da consulta ao servidor
    for (let i = 0; i < 20; i++) {
      if (await app.temControle(/^Aceito$/)) { await app.tocar(/^Aceito$/, { esperar: 800 }); break; }
      const pronto = await Promise.race([chooserP.then(() => true, () => false), page.waitForTimeout(400).then(() => false)]);
      if (pronto) break;
    }
    try { return await chooserP; } catch (e) { if (t >= 1) throw e; }
  }
}

async function entrar(page: Page, info: TestInfo, quem: Perfil): Promise<{ app: App; api: Api }> {
  const api = await Api.login(CONTAS[quem].email, CONTAS[quem].senha);
  return { app: await App.comSessao(page, info, api), api };
}

async function inicio(c: Ctx) {
  await c.app.abrir('/');
  await c.app.naoVer(/Sincronizando dados|Carregando seus lotes/, 90_000).catch(() => undefined);
  await estavel(c.page);
}

async function aba(c: Ctx, nome: string) {
  await c.app.tocar(new RegExp(`^${nome}`), { esperar: 1200 });
  await estavel(c.page);
}

interface Grupo { id: string; quem: Perfil | 'novo'; run: (c: Ctx) => Promise<void> }

const GRUPOS: Grupo[] = [
  // ── Alojamento (Onda A): assistente de 4 passos num produtor novo ──────
  {
    id: 'alojamento', quem: 'novo', run: async (c) => {
      const { app, page } = c;
      await app.abrir('/lotes/novo', /Passo 1 de 4/);
      await estavel(page, 800);
      await capturar(c, 'a01-alojamento-passo1-galpao', 2);
      await app.tocar(/^Próximo/, { esperar: 1200 });
      await capturar(c, 'a02-alojamento-passo2-origens', 3);
      await app.tocar(/Lote com origens/, { esperar: 900 });
      await capturar(c, 'a03-alojamento-passo2-com-origens', 2);
      await app.tocar(/Adicionar origem/, { esperar: 1200 });
      await capturar(c, 'a04-alojamento-origem-dialogo', 2);
      await page.keyboard.press('Escape'); await page.waitForTimeout(800);
      await app.tocar(/Lote com origens/, { esperar: 900 });
      await app.digitar('Aves alojadas', '20000');
      await app.tocar(/^Próximo/, { esperar: 1200 });
      await app.tocar(/Registrar o recebimento agora/, { esperar: 900 });
      await capturar(c, 'a05-alojamento-passo3-recebimento', 4);
      await app.tocar(/^Próximo/, { esperar: 1200 });
      await capturar(c, 'a06-alojamento-passo4-vacinas-gta', 2);
      await app.tocar(/Registrar a GTA de entrada/, { esperar: 900 });
      await capturar(c, 'a07-alojamento-passo4-gta', 4);
    },
  },
  // ── Resumo do lote, GTA, mortalidade, ração, pesagem (produtor João) ──
  {
    id: 'lote-produtor', quem: 'produtorA', run: async (c) => {
      const { app, page, lote } = c;
      await inicio(c);
      await app.abrir(`/lotes/${lote}`);
      await estavel(page, 1000);
      await rolarAteTexto(page, /Formação do lote/);
      await capturar(c, 'b01-resumo-formacao-recebimento', 3);
      await app.abrir('/sanidade/gta');
      await estavel(page, 800);
      await aba(c, 'Entrada');
      await capturar(c, 'b02-gta-entrada', 2);
      await aba(c, 'Saída');
      await capturar(c, 'b03-gta-saida', 2);
      await app.tocar(/Registrar GTA de saída/, { esperar: 1500 });
      await capturar(c, 'b04-gta-registrar', 3);
      await page.keyboard.press('Escape'); await page.waitForTimeout(800);
      await app.abrir(`/lotes/${lote}/mortalidade`);
      await estavel(page, 800);
      await capturar(c, 'b05-mortalidade-rapida', 2);
      await app.abrir(`/lotes/${lote}/recebimento`);
      await estavel(page, 800);
      await capturar(c, 'b06-movimento-racao', 3);
      await app.abrir(`/lotes/${lote}`);
      await estavel(page, 800);
      await aba(c, 'Ração');
      await capturar(c, 'b07-racao-balanco', 3);
      await app.abrir(`/lotes/${lote}/pesagem`);
      await estavel(page, 800);
      await capturar(c, 'b08-pesagem-idade-programada', 2);
    },
  },
  // ── Ficha e Ambiente (produtor João) ──────────────────────────────────
  {
    id: 'ficha-produtor', quem: 'produtorA', run: async (c) => {
      const { app, page, lote } = c;
      await inicio(c);
      await app.abrir(`/lotes/${lote}`);
      await estavel(page, 800);
      await aba(c, 'Ficha');
      await estavel(page, 1500);
      await capturar(c, 'c01-ficha-produtor', 24);
      await app.abrir(`/lotes/${lote}/agua`);
      await app.abrir(`/lotes/${lote}`);
      await estavel(page, 800);
      await aba(c, 'Ficha');
      await topo(page);
      await rolarAteTexto(page, /^Produtos químicos$/, 40);
      await tocarPerto(page, /^Produtos químicos$/, /^Registrar/);
      await capturar(c, 'c02-produto-quimico-dialogo', 2);
      await page.keyboard.press('Escape'); await page.waitForTimeout(800);
      await app.abrir(`/lotes/${lote}/agua`);
      await app.abrir(`/lotes/${lote}`);
      await estavel(page, 800);
      await aba(c, 'Ambiente');
      await estavel(page, 1500);
      await capturar(c, 'c03-ambiente', 6);
    },
  },
  // ── Água, cloro, medicamento, pragas, romaneio, chat (produtor João) ──
  {
    id: 'operacional-produtor', quem: 'produtorA', run: async (c) => {
      const { app, page, lote } = c;
      await inicio(c);
      await app.abrir(`/lotes/${lote}/agua`);
      await estavel(page, 800);
      await app.tocar(/Leitura do hidrômetro/, { esperar: 900 });
      await capturar(c, 'd01-agua-hidrometro', 2);
      await app.abrir('/operacional/agua');
      await estavel(page, 800);
      await capturar(c, 'd02-cloro-ph', 3);
      await app.abrir(`/sanidade/medicamentos/novo?loteId=${lote}`);
      await estavel(page, 800);
      await capturar(c, 'd03-novo-medicamento', 4);
      await app.abrir('/operacional/pragas');
      await estavel(page, 800);
      await app.tocar(/^Novo ponto$/, { esperar: 1200, modo: 'semantico' });
      await app.tocar(/^Cascudinho/, { esperar: 600 });
      await app.digitar('Código', `C${c.vp === 'celular' ? 1 : 2}`);
      await capturar(c, 'd04-pragas-novo-cascudinho');
      await app.tocar(/^Salvar$/, { esperar: 1500 });
      await estavel(page, 600);
      await capturar(c, 'd05-pragas-lista', 2);
      await app.tocar(/Com atividade/, { esperar: 1200 });
      await capturar(c, 'd06-pragas-atividade-cascudinho');
      await page.keyboard.press('Escape'); await page.waitForTimeout(800);
      await app.abrir('/operacional/romaneio');
      await estavel(page, 800);
      await capturar(c, 'd07-romaneio', 2);
      await app.digitar('Veículo', 'ABC1D23');
      await app.digitar('Aves carregadas', '4000');
      await app.digitar('Peso bruto', '12000');
      await app.digitar('Peso líquido', '11500');
      await app.tocar(/Salvar romaneio/, { esperar: 2000 });
      await capturar(c, 'd08-romaneio-aviso-ficha');
      await app.tocar(/^Entendi$/, { esperar: 800 }).catch(() => undefined);
      await app.abrir(`/chat/${lote}`);
      await estavel(page, 1500);
      await capturar(c, 'd09-chat-card-visita', 3, 0.5);
    },
  },
  // ── Técnico Carlos: visita técnica e ficha do técnico ────────────────
  {
    id: 'tecnico', quem: 'tecnico', run: async (c) => {
      const { app, page, lote } = c;
      await inicio(c);
      await app.abrir(`/lotes/${lote}/visita`);
      await estavel(page, 1200);
      await capturar(c, 'e01-visita-tecnica', 10);
      await app.abrir(`/lotes/${lote}`);
      await estavel(page, 800);
      await aba(c, 'Ficha');
      await estavel(page, 1500);
      await capturar(c, 'e02-ficha-tecnico', 24);
    },
  },
  // ── Foto de anotação: conferência com o simulador de IA ─────────────
  {
    id: 'foto-anotacao', quem: 'novo', run: async (c) => {
      const { app, page, lote } = c;
      const tipos: [string, number][] = [
        ['f02-foto-conferir-pesagem', 64], ['f03-foto-conferir-mortalidade', 11], ['f04-foto-conferir-racao', 12],
        ['f05-foto-conferir-gta', 14], ['f06-foto-conferir-grade-mortalidade', 20], ['f07-foto-conferir-cloro', 16],
        ['f08-foto-ilegivel', 13],
      ];
      for (const [i, [nome, w]] of tipos.entries()) {
        await app.abrir(`/lotes/${lote}`);
        await app.abrir(`/lotes/${lote}/foto-anotacao`, /Foto da anotação/);
        await estavel(page, 600);
        if (i === 0) await capturar(c, 'f01-foto-inicio', 2);
        const chooser = await escolherArquivo(app, page);
        await chooser.setFiles({ name: 'folha.png', mimeType: 'image/png', buffer: png(w) });
        await app.naoVer(/Lendo a foto/, 40_000).catch(() => undefined);
        await estavel(page, 800);
        await capturar(c, nome, 4);
      }
    },
  },
];

for (const vp of VIEWPORTS) {
  test.describe(`telas das fichas ${vp.id}`, () => {
    test.skip(!DIR, 'defina TELAS_DIR para gerar as capturas');
    test.use({ viewport: { width: vp.width, height: vp.height } });
    test.beforeAll(() => { if (DIR) fs.mkdirSync(path.join(DIR, '_textos'), { recursive: true }); });

    for (const g of GRUPOS) {
      test(`${g.id} (${vp.id})`, async ({ page }, info) => {
        test.setTimeout(600_000);
        let app: App; let api: Api; let lote: string;
        if (g.quem === 'novo') {
          ({ api } = await novoProdutor(`fichas-${g.id}`));
          if (g.id === 'alojamento') {
            const gr = await api.post('/granjas', { nome: 'Granja Nova', cidade: 'Chapeco', estado: 'SC', latitude: -27.1, longitude: -52.6 });
            await api.post('/galpaos', { granja_id: gr.data.id, nome: 'Aviário 1', capacidade: 30000, latitude: -27.1, longitude: -52.6, tipo_ventilacao: 'tunel' });
            lote = '';
          } else {
            lote = (await montarLote(api, { dias: 21 })).lote.id;
          }
          app = await App.comSessao(page, info, api);
        } else {
          const s = await dadosDoSeed();
          lote = s.loteAtivoA.id;
          ({ app, api } = await entrar(page, info, g.quem));
        }
        await g.run({ page, app, vp: vp.id, lote, api });
      });
    }
  });
}


