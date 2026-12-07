import * as fs from 'fs';
import * as path from 'path';
import { Page, TestInfo } from '@playwright/test';
import { test } from '../support/fixtures';
import { App } from '../support/app';
import { Api, CONTAS, OPERADOR_PIN, Perfil, TERMINAL_CHAVE, dadosDoSeed } from '../support/api';
import { esperarEstavel } from '../support/observador';

/**
 * Capturas de TODAS as rotas do app_router.dart (celular 390x844 e desktop 1280x900),
 * cada uma com o perfil que a usa de verdade, para revisão visual humana.
 * Só roda com TELAS_DIR definido (pasta de saída), por exemplo:
 *   TELAS_DIR=/telas/todas E2E_WORKERS=3 E2E_ARGS="tests/14-telas-todas.spec.ts" sh scripts/dev.sh e2e
 * Quando a tela rola, grava também `<nome>-rolada-<vp>.png` (só se a rolagem mudou o quadro).
 * O texto da árvore de semântica de cada tela vai para `<TELAS_DIR>/_textos/` (apoio à revisão).
 * O resultado revisado fica em docs/refatoracao/telas-granjex/todas/.
 */
const DIR = process.env.TELAS_DIR;

const VIEWPORTS = [
  { id: 'celular', width: 390, height: 844 },
  { id: 'desktop', width: 1280, height: 900 },
];

/** Contas além das 7 do support/api.ts (seed.RunContas, CREDENCIAIS_TESTE.md). */
const EXTRAS = {
  tania: { email: 'tania.tecnica@granjex.dev', senha: 'Tecnica@Dev2026' },
  rui: { email: 'rui.cooperado@granjex.dev', senha: 'Cooperado@Dev2026' },
  olga: { email: 'olga.gestora@granjex.dev', senha: 'Gestora@Dev2026' },
  beto: { email: 'beto.inadimplente@granjex.dev', senha: 'Produtor3@Dev2026' },
} as const;
type Quem = Perfil | keyof typeof EXTRAS | 'publico';

interface Ids {
  lote: string; loteFinal: string; granja: string; galpao: string;
  faturaJoao?: string; faturaOlga?: string; org?: string;
}

interface Item {
  nome: string;
  rota: (ids: Ids) => string | undefined;
  /** false: não rola (mapas: a roda do mouse dá zoom). */
  rolar?: boolean;
  /** espera extra (telas que buscam dados de fora). */
  esperar?: number;
}

interface Grupo { id: string; quem: Quem; inicio?: boolean; itens: Item[]; ids?: 'conta' }

const r = (nome: string, rota: string | ((ids: Ids) => string | undefined), extra: Partial<Item> = {}): Item => ({
  nome, rota: typeof rota === 'string' ? () => rota : rota, ...extra,
});

const GRUPOS: Grupo[] = [
  // ── Públicas (sem sessão) ──────────────────────────────────────────
  {
    id: 'publicas', quem: 'publico', itens: [
      r('a01-login', '/login'),
      r('a02-cadastro', '/register'),
      r('a03-esqueci-senha', '/forgot-password'),
      r('a04-redefinir-senha', '/redefinir-senha?token=token-de-exemplo'),
      r('a05-convite-lia', '/convite/dev-convite-lia-granjex-0001'),
      r('a06-terminal-cadastro', '/terminal'),
    ],
  },
  // ── Produtor João (dono da Granja Boa Vista) ──────────────────────
  {
    id: 'produtor-lote', quem: 'produtorA', inicio: true, itens: [
      r('b01-inicio-produtor', '/'),
      r('b02-novo-lote', '/lotes/novo'),
      r('b03-lote-ativo', (i) => `/lotes/${i.lote}`),
      r('b04-lote-finalizado', (i) => `/lotes/${i.loteFinal}`),
      r('b05-pesagem', (i) => `/lotes/${i.lote}/pesagem`),
      r('b06-mortalidade', (i) => `/lotes/${i.lote}/mortalidade`),
      r('b07-recebimento-racao', (i) => `/lotes/${i.lote}/recebimento`),
      r('b08-consumo-racao', (i) => `/lotes/${i.lote}/consumo`),
      r('b09-consumo-agua', (i) => `/lotes/${i.lote}/agua`),
      r('b10-finalizar-lote', (i) => `/lotes/${i.lote}/finalizar`),
    ],
  },
  {
    id: 'produtor-chat-sanidade', quem: 'produtorA', inicio: true, itens: [
      r('c01-mensagens', '/chat'),
      r('c02-conversa-lote', (i) => `/chat/${i.lote}`),
      r('c03-checklist', '/checklist'),
      r('c04-vacinacoes', '/sanidade/vacinacoes'),
      r('c05-nova-vacinacao', (i) => `/sanidade/vacinacoes/nova?loteId=${i.lote}`),
      r('c06-medicamentos', '/sanidade/medicamentos'),
      r('c07-novo-medicamento', (i) => `/sanidade/medicamentos/novo?loteId=${i.lote}`),
      r('c08-visitantes', '/sanidade/visitantes'),
      r('c09-novo-visitante', (i) => `/sanidade/visitantes/novo?granjaId=${i.granja}`),
    ],
  },
  {
    id: 'produtor-sanidade2-financeiro', quem: 'produtorA', inicio: true, itens: [
      r('c10-gta', '/sanidade/gta'),
      r('c11-vacinas-programadas', '/sanidade/vacinas-programadas'),
      r('c12-biosseguridade', '/sanidade/biosseguridade'),
      r('c13-trilha-auditoria', '/sanidade/trilha'),
      r('d01-financeiro', '/financeiro'),
      r('d02-custos', '/financeiro/custos'),
      r('d03-novo-custo', (i) => `/financeiro/custos/novo?loteId=${i.lote}`),
      r('d04-remuneracao', (i) => `/financeiro/remuneracao?loteId=${i.lote}`),
    ],
  },
  {
    id: 'produtor-relatorios-ia', quem: 'produtorA', inicio: true, itens: [
      r('e01-relatorios', '/relatorios'),
      r('e02-comparativo-lotes', '/relatorios/comparativo'),
      r('e03-relatorio-pesagens', (i) => `/relatorios/pesagens?loteId=${i.lote}`),
      r('e04-relatorio-mortalidade', (i) => `/relatorios/mortalidade?loteId=${i.lote}`),
      r('e05-relatorio-conversao', (i) => `/relatorios/conversao?loteId=${i.lote}`),
      r('e06-relatorio-consumo', (i) => `/relatorios/consumo?loteId=${i.lote}`),
      r('f01-ia-assistente', '/ia/assistente'),
      r('f02-ia-analise', '/ia/analise', { esperar: 3000 }),
    ],
  },
  {
    id: 'produtor-ia-campo', quem: 'produtorA', inicio: true, itens: [
      r('f03-whatsapp-lote', (i) => `/lotes/${i.lote}/whatsapp`),
      r('f04-ia-campo', (i) => `/lotes/${i.lote}/ia-campo`),
      r('f05-ia-campo-foto', (i) => `/lotes/${i.lote}/ia-campo/foto`),
      r('f06-ia-campo-audio', (i) => `/lotes/${i.lote}/ia-campo/audio`),
      r('f07-ia-campo-rotulagem-produtor', (i) => `/lotes/${i.lote}/ia-campo/rotulagem`),
      r('f08-ia-campo-config-granja', (i) => `/granjas/${i.granja}/ia-campo`),
    ],
  },
  {
    id: 'produtor-monitoramento', quem: 'produtorA', inicio: true, itens: [
      r('g01-iot', '/iot'),
      r('g02-iot-historico', '/iot/historico'),
      r('g03-iot-config', '/iot/config'),
      r('g04-clima', '/clima', { esperar: 2000 }),
      r('g05-clima-mapa', '/clima/mapa', { rolar: false, esperar: 3000 }),
      r('g06-painel', '/painel'),
      r('g07-mapa-galpoes', '/galpoes', { rolar: false, esperar: 3000 }),
      r('g08-galpao-detalhe', (i) => `/galpoes/${i.galpao}`),
    ],
  },
  {
    id: 'produtor-granjas', quem: 'produtorA', inicio: true, itens: [
      r('h01-granjas', '/granjas'),
      r('h02-nova-granja', '/granjas/nova'),
      r('h03-granja-detalhe', (i) => `/granjas/${i.granja}`),
      r('h04-novo-galpao', (i) => `/granjas/${i.granja}/galpoes/novo`),
      r('h05-editar-granja', (i) => `/granjas/${i.granja}/editar`),
    ],
  },
  {
    id: 'produtor-operacional-1', quem: 'produtorA', inicio: true, itens: [
      r('i01-op-agua-cloro', '/operacional/agua'),
      r('i02-op-pragas', '/operacional/pragas'),
      r('i03-op-tarefas', '/operacional/tarefas'),
      r('i04-op-simulador', '/operacional/simulador'),
      r('i05-op-linha-do-tempo', '/operacional/linha-do-tempo'),
      r('i06-op-caixa', '/operacional/caixa'),
      r('i07-op-notas', '/operacional/notas'),
    ],
  },
  {
    id: 'produtor-operacional-2', quem: 'produtorA', inicio: true, itens: [
      r('i08-op-romaneio', '/operacional/romaneio'),
      r('i09-op-equipe', '/operacional/equipe'),
      r('i10-op-ciclo', '/operacional/ciclo'),
      r('i11-op-auditoria', '/operacional/auditoria'),
      r('i12-op-terminais', '/operacional/terminais'),
      r('i13-op-voz', '/operacional/voz'),
    ],
  },
  {
    id: 'produtor-conta', quem: 'produtorA', inicio: true, ids: 'conta', itens: [
      r('j01-meu-plano', '/conta/plano'),
      r('j02-fatura-paga', (i) => i.faturaJoao && `/conta/faturas/${i.faturaJoao}`),
      r('j03-configuracoes', '/configuracoes'),
      r('j04-editar-perfil', '/configuracoes/perfil'),
      r('j05-privacidade', '/privacidade'),
      r('j06-meus-dados', '/privacidade/dados'),
      r('j07-notificacoes', '/notificacoes'),
      r('j08-preferencias-notificacao', '/notificacoes/preferencias'),
    ],
  },
  // ── Técnicos ───────────────────────────────────────────────────────
  {
    id: 'tecnico-carlos', quem: 'tecnico', inicio: true, itens: [
      r('k01-inicio-tecnico', '/'),
      r('k02-produtores', '/produtores'),
      r('k03-painel-tecnico', '/painel'),
      r('k04-mensagens-tecnico', '/chat'),
    ],
  },
  {
    id: 'tecnica-tania', quem: 'tania', inicio: true, itens: [
      r('k05-inicio-tania', '/'),
      r('k06-cooperados', '/tecnico/cooperados'),
      r('k07-novo-cooperado', '/tecnico/cooperados/novo'),
      r('k08-patrocinios', '/tecnico/patrocinios'),
      r('k09-plano-tania', '/conta/plano'),
    ],
  },
  {
    id: 'veterinaria-vera', quem: 'veterinaria', inicio: true, itens: [
      r('k10-inicio-vera', '/'),
      r('k11-rotulagem-veterinaria', (i) => `/lotes/${i.lote}/ia-campo/rotulagem`),
    ],
  },
  // ── Administração ─────────────────────────────────────────────────
  {
    id: 'admin', quem: 'admin', inicio: true, itens: [
      r('l01-inicio-admin', '/'),
      r('l02-admin-ia', '/admin/ia'),
      r('l03-admin-planos', '/admin/planos'),
      r('l04-admin-assinaturas', '/admin/assinaturas'),
      r('l05-admin-organizacoes', '/admin/organizacoes'),
      r('l06-admin-cobranca', '/admin/cobranca'),
    ],
  },
  // ── Organização, cooperado, inadimplente ─────────────────────────
  {
    id: 'gestora-olga', quem: 'olga', inicio: true, ids: 'conta', itens: [
      r('m01-inicio-olga', '/'),
      r('m02-organizacao', (i) => i.org && `/organizacao/${i.org}`),
      r('m03-plano-olga', '/conta/plano'),
      r('m04-fatura-pendente', (i) => i.faturaOlga && `/conta/faturas/${i.faturaOlga}`),
    ],
  },
  {
    id: 'cooperado-rui', quem: 'rui', inicio: true, itens: [
      r('m05-inicio-rui', '/'),
      r('m06-plano-rui', '/conta/plano'),
    ],
  },
  {
    id: 'inadimplente-beto', quem: 'beto', inicio: true, itens: [
      r('m07-inicio-beto', '/'),
      r('m08-plano-beto', '/conta/plano'),
    ],
  },
  {
    id: 'produtora-maria-teste', quem: 'produtorB', inicio: true, itens: [
      r('m09-inicio-maria', '/'),
      r('m10-plano-maria-teste', '/conta/plano'),
    ],
  },
  // ── Operador e visualizadora ──────────────────────────────────────
  {
    id: 'operador-pedro', quem: 'operador', inicio: true, itens: [
      r('n01-inicio-operador', '/'),
      r('n02-lote-operador', (i) => `/lotes/${i.lote}`),
      r('n03-op-tarefas-operador', '/operacional/tarefas'),
    ],
  },
  {
    id: 'visualizadora-ana', quem: 'visualizadora', inicio: true, itens: [
      r('n04-inicio-visualizadora', '/'),
      r('n05-lote-visualizadora', (i) => `/lotes/${i.lote}`),
      r('n06-novo-custo-visualizadora', (i) => `/financeiro/custos/novo?loteId=${i.lote}`),
    ],
  },
];

async function entrar(page: Page, info: TestInfo, quem: Quem): Promise<App> {
  if (quem === 'publico') return new App(page, info);
  const conta = quem in EXTRAS ? EXTRAS[quem as keyof typeof EXTRAS] : CONTAS[quem as Perfil];
  const api = await Api.login(conta.email, conta.senha);
  return App.comSessao(page, info, api);
}

async function idsDoSeed(conta: boolean): Promise<Ids> {
  const s = await dadosDoSeed();
  const ids: Ids = { lote: s.loteAtivoA.id, loteFinal: s.loteFinalA?.id ?? s.loteAtivoA.id, granja: s.granjaA.id, galpao: s.galpaoA1 };
  if (conta) {
    const fj = (await s.a.get('/conta/faturas')).data as any[];
    ids.faturaJoao = Array.isArray(fj) && fj.length ? fj[0].id : undefined;
    const olga = await Api.login(EXTRAS.olga.email, EXTRAS.olga.senha);
    const orgs = (await olga.get('/organizacoes')).data as any[];
    ids.org = Array.isArray(orgs) && orgs.length ? orgs[0].id : undefined;
    if (ids.org) {
      const fo = (await olga.get(`/organizacoes/${ids.org}/faturas`)).data as any[];
      const pend = Array.isArray(fo) ? (fo.find((f) => f.status !== 'paga' && f.status !== 'pago') ?? fo[0]) : undefined;
      ids.faturaOlga = pend?.id;
    }
  }
  return ids;
}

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

/** Fotografa a tela; se a rolagem mudar o quadro, grava também a rolada. */
async function capturar(page: Page, nome: string, vp: string, rolar: boolean) {
  await longe(page);
  await page.waitForTimeout(600);
  const a = await page.screenshot({ path: path.join(DIR!, `${nome}-${vp}.png`) });
  fs.writeFileSync(path.join(DIR!, '_textos', `${nome}-${vp}.txt`), await textoSemantico(page).catch(() => ''));
  if (!rolar) return;
  const tam = page.viewportSize()!;
  await page.mouse.move(Math.round(tam.width / 2), Math.round(tam.height * 0.6));
  await page.mouse.wheel(0, Math.round(tam.height * 0.75));
  await page.waitForTimeout(900);
  await longe(page);
  await page.waitForTimeout(400);
  const b = await page.screenshot();
  if (!a.equals(b)) fs.writeFileSync(path.join(DIR!, `${nome}-rolada-${vp}.png`), b);
}

async function estavel(page: Page, extra = 0) {
  await esperarEstavel(page).catch(() => undefined);
  await page.waitForTimeout(800 + extra);
}

for (const vp of VIEWPORTS) {
  test.describe(`todas as telas ${vp.id}`, () => {
    test.skip(!DIR, 'defina TELAS_DIR para gerar as capturas');
    test.describe.configure({ mode: 'parallel' });
    test.use({ viewport: { width: vp.width, height: vp.height } });
    test.beforeAll(() => { if (DIR) fs.mkdirSync(path.join(DIR, '_textos'), { recursive: true }); });

    for (const g of GRUPOS) {
      test(`${g.id} (${vp.id})`, async ({ page }, info) => {
        test.setTimeout(360_000);
        const ids = await idsDoSeed(g.ids === 'conta');
        const app = await entrar(page, info, g.quem);
        if (g.inicio) {
          // o início carrega os lotes e escolhe o lote ativo usado pelas telas do menu
          await app.abrir('/');
          await app.naoVer(/Sincronizando dados|Carregando seus lotes/, 90_000).catch(() => undefined);
          await estavel(page);
        }
        for (const it of g.itens) {
          const rota = it.rota(ids);
          if (!rota) { console.log(`[telas] sem id para ${it.nome}`); continue; }
          await app.abrir(rota);
          await estavel(page, it.esperar ?? 0);
          await capturar(page, it.nome, vp.id, it.rolar !== false);
        }
      });
    }

    test(`terminal com PIN (${vp.id})`, async ({ page }, info) => {
      test.setTimeout(240_000);
      const app = new App(page, info);
      await app.abrir('/terminal', /Cadastrar este tablet/);
      await app.digitar('Chave do dispositivo', TERMINAL_CHAVE);
      await app.tocar('Cadastrar tablet', { esperar: 3000 });
      await estavel(page);
      await capturar(page, 'a07-terminal-operadores', vp.id, true);
      await app.tocar(/Pedro Operador/, { esperar: 1500, modo: 'esquerda' });
      await estavel(page);
      await capturar(page, 'a08-terminal-pin', vp.id, false);
      for (const d of OPERADOR_PIN) await app.tocar(new RegExp(`^${d}( ${d})?$`), { esperar: 250 });
      await app.tocar(/^Entrar$/, { esperar: 3500 });
      await app.ver(/Avi[aá]rio 1/, 20_000).catch(() => undefined);
      await estavel(page);
      await capturar(page, 'a09-terminal-registro', vp.id, true);
    });
  });
}
