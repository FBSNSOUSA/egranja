import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { Api, dadosDoSeed } from '../support/api';
import { esperarEstavel, observar, PADRAO_TEXTO_TECNICO } from '../support/observador';

/**
 * Revisao visual: uma captura por tela distinta, no desktop (1280x900) e no celular
 * (390x844), para olhar texto cortado, sobreposicao, faixas de overflow, contraste,
 * ingles, numeros fora do formato pt-BR e telas em branco. As checagens de texto
 * (ingles, formato numerico, erro tecnico, spinner infinito) rodam sobre a arvore de semantica.
 */

const INGLES_UI = /\b(Loading|Submit|Retry|Settings|Cancel|Save|Delete|Edit|Search|Error|Warning|Welcome|Sign in|Sign up|Log ?out|Log ?in|Password|Username|Home|Next|Back|Close|Confirm|Please|Failed|Success|No data|Empty|Unknown)\b/;
// numeros com ponto decimal e unidade ("2.5 kg", "12.50%"); milhar com ponto ("1.234") e data/hora ficam de fora
const NUM_FORA_PTBR = /(?<![\d.,/:-])\d{1,3}\.\d{1,2}\s?(kg|g|%|L|ppm|R\$|m²|°C)(?![\w])/;

interface Tela { nome: string; rota: string | ((s: any) => string); perfil?: 'produtorA' | 'tecnico' | 'admin' | 'operador' }

const TELAS: Tela[] = [
  { nome: 'home', rota: '/' },
  { nome: 'lote-detalhe', rota: (s) => `/lotes/${s.loteAtivoA.id}` },
  { nome: 'pesagem', rota: (s) => `/lotes/${s.loteAtivoA.id}/pesagem` },
  { nome: 'mortalidade', rota: (s) => `/lotes/${s.loteAtivoA.id}/mortalidade` },
  { nome: 'racao-recebimento', rota: (s) => `/lotes/${s.loteAtivoA.id}/recebimento` },
  { nome: 'agua-consumo', rota: (s) => `/lotes/${s.loteAtivoA.id}/agua` },
  { nome: 'finalizar', rota: (s) => `/lotes/${s.loteAtivoA.id}/finalizar` },
  { nome: 'granjas', rota: '/granjas' },
  { nome: 'granja-detalhe', rota: (s) => `/granjas/${s.granjaA.id}` },
  { nome: 'galpao-detalhe', rota: (s) => `/galpoes/${s.galpaoA1}` },
  { nome: 'painel', rota: '/painel' },
  { nome: 'mapa-galpoes', rota: '/galpoes' },
  { nome: 'chat', rota: '/chat' },
  { nome: 'checklist', rota: '/checklist' },
  { nome: 'vacinacoes', rota: '/sanidade/vacinacoes' },
  { nome: 'medicamentos', rota: '/sanidade/medicamentos' },
  { nome: 'biosseguridade', rota: '/sanidade/biosseguridade' },
  { nome: 'trilha', rota: '/sanidade/trilha' },
  { nome: 'financeiro', rota: '/financeiro' },
  { nome: 'custos', rota: '/financeiro/custos' },
  { nome: 'relatorios', rota: '/relatorios' },
  { nome: 'ia-assistente', rota: '/ia/assistente' },
  { nome: 'iot', rota: '/iot' },
  { nome: 'clima', rota: '/clima' },
  { nome: 'clima-mapa', rota: '/clima/mapa' },
  { nome: 'op-agua', rota: '/operacional/agua' },
  { nome: 'op-pragas', rota: '/operacional/pragas' },
  { nome: 'op-tarefas', rota: '/operacional/tarefas' },
  { nome: 'op-caixa', rota: '/operacional/caixa' },
  { nome: 'op-notas', rota: '/operacional/notas' },
  { nome: 'op-romaneio', rota: '/operacional/romaneio' },
  { nome: 'op-simulador', rota: '/operacional/simulador' },
  { nome: 'op-linha-do-tempo', rota: '/operacional/linha-do-tempo' },
  { nome: 'op-ciclo', rota: '/operacional/ciclo' },
  { nome: 'op-equipe', rota: '/operacional/equipe' },
  { nome: 'op-terminais', rota: '/operacional/terminais' },
  { nome: 'op-voz', rota: '/operacional/voz' },
  { nome: 'notificacoes', rota: '/notificacoes' },
  { nome: 'configuracoes', rota: '/configuracoes' },
  { nome: 'privacidade', rota: '/privacidade' },
  { nome: 'produtores-tecnico', rota: '/produtores', perfil: 'tecnico' },
  { nome: 'admin-ia', rota: '/admin/ia', perfil: 'admin' },
  { nome: 'home-admin', rota: '/', perfil: 'admin' },
];

const VIEWPORTS = [
  { id: 'desktop', width: 1280, height: 900 },
  { id: 'celular', width: 390, height: 844 },
];

for (const vp of VIEWPORTS) {
  test.describe(`visual ${vp.id}`, () => {
    test.use({ viewport: { width: vp.width, height: vp.height } });

    test(`telas principais em ${vp.id}: sem ingles, sem numero fora do pt-BR, sem erro tecnico`, async ({ page }, info) => {
      test.setTimeout(20 * 60_000);
      const seed = await dadosDoSeed();
      const col = observar(page);
      const sessoes: Record<string, App> = {};
      const apis: Record<string, Api> = {};
      const problemas: string[] = [];
      const vistas = new Map<string, string>(); // texto -> tela (detecta tela repetida/vazia)
      const porPerfil: Record<string, Tela[]> = {};
      for (const t of TELAS) (porPerfil[t.perfil ?? 'produtorA'] ??= []).push(t);

      for (const [perfil, telas] of Object.entries(porPerfil)) {
        const ctx = await page.context().browser()!.newContext({ viewport: { width: vp.width, height: vp.height }, locale: 'pt-BR', timezoneId: 'America/Sao_Paulo' });
        const pg = await ctx.newPage();
        const c2 = observar(pg);
        apis[perfil] = await Api.como(perfil as any);
        sessoes[perfil] = await App.comSessao(pg, info, apis[perfil]);
        const app = sessoes[perfil];
        for (const t of telas) {
          const rota = typeof t.rota === 'function' ? t.rota(seed) : t.rota;
          c2.limpar();
          await app.abrir(rota);
          const { texto, carregando } = await esperarEstavel(pg, 10_000);
          await app.foto(`${vp.id}-${t.nome}`);
          const todo = `${texto} ${await app.todoTexto()}`;
          if (carregando) problemas.push(`${t.nome}: spinner/Carregando infinito`);
          if (texto.trim().length < 15) problemas.push(`${t.nome}: tela em branco`);
          if (PADRAO_TEXTO_TECNICO.test(todo)) problemas.push(`${t.nome}: texto tecnico (${todo.match(PADRAO_TEXTO_TECNICO)![0]})`);
          const ing = todo.match(INGLES_UI);
          if (ing) problemas.push(`${t.nome}: ingles na UI ("${ing[0]}")`);
          const num = todo.match(NUM_FORA_PTBR);
          if (num) problemas.push(`${t.nome}: numero fora do pt-BR ("${num[0]}")`);
          const f = c2.fatais();
          if (f.length) problemas.push(`${t.nome}: ${f[0]}`);
          const chave = texto.replace(/\s+/g, ' ').slice(0, 200);
          if (vistas.has(chave) && vistas.get(chave) !== t.nome && chave.length > 0) problemas.push(`${t.nome}: identica a ${vistas.get(chave)}`);
          vistas.set(chave, t.nome);
        }
        await ctx.close();
      }
      void col;
      expect(problemas, `achados da revisao visual (${vp.id})`).toEqual([]);
    });
  });
}
