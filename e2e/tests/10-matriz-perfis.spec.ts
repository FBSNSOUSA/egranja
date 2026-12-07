import { test as base, expect } from '@playwright/test';
import * as fs from 'fs';
import * as path from 'path';
import { App, MENU_GRUPOS, grupoMenu } from '../support/app';
import { Api, CONTAS, Perfil, dadosDoSeed } from '../support/api';
import { esperarEstavel, observar, PADRAO_TEXTO_TECNICO } from '../support/observador';

/**
 * Matriz perfil x tela: todas as rotas do app (route_names.dart, app_router.dart e
 * operacional_routes.dart) para os 7 perfis, por navegacao (hash) e por URL direta.
 * Esperado conforme internal/authz: dono/editor escrevem; operador so registra o dia a dia
 * (sem gestao); visualizador, tecnico e admin nao escrevem; admin nao ve dados de granja;
 * /produtores so para tecnico; /admin/ia e terminais so para admin.
 * O resultado vai para e2e/matriz-perfis.md.
 */

type Recurso = 'lote' | 'granja' | 'galpao' | 'chat';
type Classe = 'rotula' | 'dono' | 'leitura' | 'escrita' | 'gestao' | 'conta' | 'lista' | 'publica' | 'admin' | 'tecnico' | 'terminal' | 'registro';
interface Rota { p: string; classe: Classe; recurso?: Recurso }

const ROTAS: Rota[] = [
  { p: '/login', classe: 'publica' }, { p: '/register', classe: 'publica' }, { p: '/forgot-password', classe: 'publica' },
  { p: '/terminal', classe: 'terminal' },
  { p: '/', classe: 'lista' },
  { p: '/lotes/novo', classe: 'lista' },
  { p: '/lotes/:lote', classe: 'leitura', recurso: 'lote' },
  { p: '/lotes/:lote/pesagem', classe: 'registro', recurso: 'lote' },
  { p: '/lotes/:lote/mortalidade', classe: 'registro', recurso: 'lote' },
  { p: '/lotes/:lote/recebimento', classe: 'registro', recurso: 'lote' },
  { p: '/lotes/:lote/consumo', classe: 'registro', recurso: 'lote' },
  { p: '/lotes/:lote/agua', classe: 'registro', recurso: 'lote' },
  { p: '/lotes/:lote/finalizar', classe: 'escrita', recurso: 'lote' },
  { p: '/chat', classe: 'lista' },
  { p: '/chat/:lote', classe: 'leitura', recurso: 'chat' },
  { p: '/checklist', classe: 'lista' },
  { p: '/sanidade/vacinacoes', classe: 'leitura' },
  { p: '/sanidade/vacinacoes/nova?loteId=:lote', classe: 'escrita', recurso: 'lote' },
  { p: '/sanidade/medicamentos', classe: 'leitura' },
  { p: '/sanidade/medicamentos/novo?loteId=:lote', classe: 'escrita', recurso: 'lote' },
  { p: '/sanidade/visitantes', classe: 'leitura' },
  { p: '/sanidade/visitantes/novo?granjaId=:granja', classe: 'escrita', recurso: 'granja' },
  { p: '/sanidade/gta', classe: 'leitura' },
  { p: '/sanidade/vacinas-programadas', classe: 'leitura' },
  { p: '/sanidade/biosseguridade', classe: 'leitura' },
  { p: '/sanidade/trilha', classe: 'leitura' },
  { p: '/financeiro', classe: 'gestao' },
  { p: '/financeiro/custos', classe: 'gestao' },
  { p: '/financeiro/custos/novo?loteId=:lote', classe: 'escrita', recurso: 'lote' },
  { p: '/financeiro/remuneracao?loteId=:lote', classe: 'escrita', recurso: 'lote' },
  { p: '/relatorios', classe: 'gestao' },
  { p: '/relatorios/comparativo', classe: 'gestao' },
  { p: '/relatorios/pesagens?loteId=:lote', classe: 'gestao', recurso: 'lote' },
  { p: '/relatorios/mortalidade?loteId=:lote', classe: 'gestao', recurso: 'lote' },
  { p: '/relatorios/conversao?loteId=:lote', classe: 'gestao', recurso: 'lote' },
  { p: '/relatorios/consumo?loteId=:lote', classe: 'gestao', recurso: 'lote' },
  { p: '/ia/assistente', classe: 'gestao' },
  { p: '/ia/analise', classe: 'gestao' },
  { p: '/admin/ia', classe: 'admin' },
  // enviar, destinatarios e convites sao todos loteW no servidor: quem nao escreve ve "somente leitura"
  { p: '/lotes/:lote/whatsapp', classe: 'escrita', recurso: 'lote' },
  { p: '/lotes/:lote/ia-campo', classe: 'leitura', recurso: 'lote' },
  { p: '/lotes/:lote/ia-campo/foto', classe: 'registro', recurso: 'lote' },
  { p: '/lotes/:lote/ia-campo/audio', classe: 'registro', recurso: 'lote' },
  { p: '/lotes/:lote/ia-campo/rotulagem', classe: 'rotula', recurso: 'lote' },
  { p: '/granjas/:granja/ia-campo', classe: 'leitura', recurso: 'granja' },
  { p: '/iot', classe: 'lista' },
  { p: '/iot/historico', classe: 'lista' },
  { p: '/iot/config', classe: 'lista' },
  { p: '/clima', classe: 'lista' },
  { p: '/clima/mapa', classe: 'lista' },
  { p: '/painel', classe: 'lista' },
  { p: '/galpoes', classe: 'lista' },
  { p: '/galpoes/:galpao', classe: 'leitura', recurso: 'galpao' },
  { p: '/granjas', classe: 'lista' },
  { p: '/granjas/nova', classe: 'lista' },
  { p: '/granjas/:granja', classe: 'leitura', recurso: 'granja' },
  { p: '/granjas/:granja/galpoes/novo', classe: 'escrita', recurso: 'granja' },
  { p: '/granjas/:granja/editar', classe: 'escrita', recurso: 'granja' },
  { p: '/produtores', classe: 'tecnico' },
  { p: '/configuracoes', classe: 'conta' },
  { p: '/configuracoes/perfil', classe: 'conta' },
  { p: '/privacidade', classe: 'conta' },
  { p: '/privacidade/dados', classe: 'conta' },
  { p: '/notificacoes', classe: 'conta' },
  { p: '/notificacoes/preferencias', classe: 'conta' },
  { p: '/operacional/agua', classe: 'registro' },
  { p: '/operacional/pragas', classe: 'registro' },
  { p: '/operacional/tarefas', classe: 'registro' },
  { p: '/operacional/simulador', classe: 'gestao' },
  { p: '/operacional/linha-do-tempo', classe: 'leitura' },
  { p: '/operacional/caixa', classe: 'gestao' },
  { p: '/operacional/notas', classe: 'gestao' },
  { p: '/operacional/romaneio', classe: 'registro' },
  { p: '/operacional/equipe', classe: 'dono' },
  { p: '/operacional/ciclo', classe: 'leitura' },
  { p: '/operacional/auditoria', classe: 'leitura' },
  { p: '/operacional/terminais', classe: 'dono' },
  { p: '/operacional/voz', classe: 'registro' },
];

const PERFIS: Perfil[] = ['produtorA', 'produtorB', 'tecnico', 'veterinaria', 'visualizadora', 'operador', 'admin'];
type Esp = 'abre' | 'leitura' | 'bloqueado';

const ESCRITA_REGEX = /^(Novo|Nova|Adicionar|Registrar|Cadastrar|Criar|Salvar|Excluir|Editar|Finalizar|Emitir|Remover|Concluir|Nova tarefa|Importar|Gerar)\b/i;
const BLOQUEIO_REGEX = /sem acesso|n[aã]o tem acesso|sem permiss|não tem permiss|nao tem permiss|não encontrad|nao encontrad|acesso negado|não autorizad|nao autorizad|não pode acessar|sem autoriza|restrito|apenas (o )?(dono|propriet|admin)|somente (o )?(dono|propriet|admin)|somente leitura|s[oó] pode consultar/i;
const ERRO_AMIGAVEL = /Erro ao carregar|Algo deu errado|Não foi possível carregar|Nao foi possivel carregar|Tentar novamente/i;

function esperado(perfil: Perfil, r: Rota, propria: boolean): Esp {
  const adm = perfil === 'admin';
  if (r.classe === 'publica') return 'bloqueado'; // com sessao volta para /
  if (r.classe === 'terminal') return 'bloqueado'; // tela publica: com sessao volta para /
  if (r.classe === 'conta') return 'abre';
  if (r.classe === 'rotula') return perfil === 'produtorA' || perfil === 'produtorB' || perfil === 'tecnico' || perfil === 'veterinaria' ? 'abre' : 'leitura';
  if (r.classe === 'dono') return perfil === 'produtorA' || perfil === 'produtorB' ? 'abre' : 'leitura';
  if (r.classe === 'admin') return adm ? 'abre' : 'bloqueado';
  if (r.classe === 'tecnico') return perfil === 'tecnico' || perfil === 'veterinaria' ? 'abre' : 'bloqueado';
  if (r.recurso && !propria) return 'bloqueado'; // objeto de outro produtor: 404/403 amigavel
  if (r.classe === 'lista') return 'abre';
  const escreve = perfil === 'produtorA' || perfil === 'produtorB';
  if (adm) return r.recurso ? 'bloqueado' : r.classe === 'leitura' ? 'abre' : 'abre';
  if (perfil === 'operador') {
    if (r.classe === 'gestao') return 'bloqueado';
    if (r.classe === 'escrita') return 'bloqueado';
    return 'abre';
  }
  if (escreve) return 'abre';
  // tecnico, veterinaria, visualizadora: leem; telas de escrita ficam somente leitura/bloqueadas
  if (r.classe === 'escrita' || r.classe === 'registro') return 'leitura';
  return 'abre';
}

interface Obs {
  perfil: Perfil; rota: string; modo: 'nav' | 'url'; esp: Esp; resultado: string; ok: boolean; detalhe: string;
}

const test = base.extend<{}>({});
test.describe.configure({ mode: 'parallel' });
const todos: Obs[] = [];

function resolver(r: Rota, ids: Record<string, string>) {
  return r.p.replace(':lote', ids.lote).replace(':granja', ids.granja).replace(':galpao', ids.galpao);
}

async function botoes(page: any): Promise<{ nome: string; desabilitado: boolean }[]> {
  return page.evaluate(() => [...document.querySelectorAll('flt-semantics[role="button"]')].map((n: any) => ({
    nome: (n.getAttribute('aria-label') || n.textContent || '').trim().replace(/\s+/g, ' '),
    desabilitado: n.getAttribute('aria-disabled') === 'true',
  })).filter((b) => b.nome));
}

async function classificar(app: App, rota: string, hashInicial: string) {
  const { texto, carregando } = await esperarEstavel(app.page);
  const hash = await app.hash();
  const bots = await botoes(app.page);
  const escritaAtiva = bots.filter((b) => ESCRITA_REGEX.test(b.nome) && !b.desabilitado && !/chat|Enviar mensagem/i.test(rota + b.nome)).map((b) => b.nome);
  const hashLimpo = hash.replace(/^#/, '').split('?')[0] || '/';
  const redirecionou = rota !== '' && hashLimpo !== (rota.split('?')[0] || '/');
  let resultado: string;
  if (PADRAO_TEXTO_TECNICO.test(texto)) resultado = 'ERRO-TECNICO';
  else if (carregando) resultado = 'SPINNER-INFINITO';
  else if (redirecionou) resultado = 'redireciona';
  else if (BLOQUEIO_REGEX.test(texto)) resultado = 'sem-acesso';
  else if (texto.trim().length < 15) resultado = 'EM-BRANCO';
  else if (ERRO_AMIGAVEL.test(texto)) resultado = 'erro-amigavel';
  else if (escritaAtiva.length === 0) resultado = 'abre';
  else resultado = 'abre+escrita';
  return { resultado, hash, escritaAtiva, texto, bots, hashInicial };
}

function avaliar(esp: Esp, resultado: string, escritaAtiva: string[], classe: Classe, perfil: Perfil, propria: boolean): { ok: boolean; motivo: string } {
  const bloqueou = resultado === 'redireciona' || resultado === 'sem-acesso';
  if (['ERRO-TECNICO', 'SPINNER-INFINITO', 'EM-BRANCO'].includes(resultado)) return { ok: false, motivo: resultado };
  if (esp === 'bloqueado') return bloqueou ? { ok: true, motivo: '' } : { ok: false, motivo: `deveria bloquear, mas ${resultado}` };
  if (esp === 'abre') {
    if (bloqueou) return { ok: false, motivo: `deveria abrir, mas ${resultado}` };
    if (resultado === 'erro-amigavel') return { ok: false, motivo: 'erro ao carregar dados' };
    return { ok: true, motivo: '' };
  }
  // leitura: ou bloqueia, ou abre sem escrita ativa
  if (bloqueou) return { ok: true, motivo: '' };
  if (resultado === 'erro-amigavel') return { ok: false, motivo: 'erro ao carregar dados' };
  if (escritaAtiva.length) return { ok: false, motivo: `escrita ativa para perfil somente leitura: ${escritaAtiva.slice(0, 3).join(', ')}` };
  return { ok: true, motivo: '' };
}

for (const perfil of PERFIS) {
  test(`matriz de rotas: ${perfil}`, async ({ page }, info) => {
    test.setTimeout(25 * 60_000);
    const seed = await dadosDoSeed();
    const api = await Api.como(perfil);
    const proprio = perfil === 'produtorB';
    
    
    const ids = proprio
      ? { lote: seed.loteB.id, granja: seed.granjaB.id, galpao: seed.loteB.galpao_id }
      : { lote: seed.loteAtivoA.id, granja: seed.granjaA.id, galpao: seed.galpaoA1 };
    const donoDosIds = (perfil === 'produtorB');

    const coleta = observar(page);
    const app = await App.comSessao(page, info, api);
    await app.abrir('/', undefined);
    await esperarEstavel(page);

    const fatais: string[] = [];
    for (const r of ROTAS) {
      const rota = resolver(r, ids);
      coleta.limpar();
      await app.abrir(rota);
      const c = await classificar(app, rota, '');
      // propria: B so enxerga os proprios ids; A/tecnico/vet/visual/operador enxergam os de A; admin nao enxerga nenhum
      const propria = perfil !== 'admin';
      const espFinal = esperado(perfil, r, propria);
      const av = avaliar(espFinal, c.resultado, c.escritaAtiva, r.classe, perfil, propria);
      const f = coleta.fatais();
      if (f.length) fatais.push(`${rota}: ${f.join(' | ')}`);
      todos.push({
        perfil, rota: r.p, modo: 'nav', esp: espFinal, resultado: c.resultado + (f.length ? ' +console' : ''),
        ok: av.ok && f.length === 0, detalhe: [av.motivo, ...f.slice(0, 1)].filter(Boolean).join('; ') + (c.hash.replace(/^#/, '') !== rota ? ' -> ' + c.hash : ''),
      });
      if (['/', '/financeiro', '/lotes/:lote', '/produtores', '/operacional/caixa', '/lotes/:lote/pesagem'].includes(r.p)) {
        await app.foto(`${perfil}-${r.p.replace(/[/:]/g, '_')}`);
      }
    }

    // URL direta (carga fria, como link colado): amostra das rotas que mais variam por papel
    const amostra = ['/financeiro', '/produtores', '/lotes/:lote', '/lotes/:lote/pesagem', '/operacional/caixa', '/admin/ia'];
    for (const p of amostra) {
      const r = ROTAS.find((x) => x.p === p)!;
      const rota = resolver(r, ids);
      coleta.limpar();
      const pg = await page.context().newPage();
      const col2 = observar(pg);
      const app2 = new App(pg, info);
      await app2.abrir(rota);
      const c = await classificar(app2, rota, '');
      const espFinal = esperado(perfil, r, perfil !== 'admin');
      const av = avaliar(espFinal, c.resultado, c.escritaAtiva, r.classe, perfil, true);
      const f = col2.fatais();
      if (f.length) fatais.push(`[url direta] ${rota}: ${f.join(' | ')}`);
      todos.push({
        perfil, rota: r.p, modo: 'url', esp: espFinal, resultado: c.resultado + (f.length ? ' +console' : ''),
        ok: av.ok && f.length === 0, detalhe: [av.motivo, ...f.slice(0, 1)].filter(Boolean).join('; ') + (c.hash.replace(/^#/, '') !== rota ? ' -> ' + c.hash : ''),
      });
      await pg.close();
    }

    // Menu (drawer): cada item do menu abre sem erro
    await app.abrir('/');
    await esperarEstavel(page);
    const itens = await descobrirMenu(app);
    for (const item of itens) {
      coleta.limpar();
      await app.abrir('/');
      await page.waitForTimeout(800);
      try {
        await app.menu(item);
      } catch (e) {
        todos.push({ perfil, rota: `menu: ${item}`, modo: 'nav', esp: 'abre', resultado: 'ITEM-NAO-TOCAVEL', ok: false, detalhe: String(e).slice(0, 100) });
        continue;
      }
      const c = await classificar(app, '', '');
      const f = coleta.fatais();
      if (f.length) fatais.push(`[menu ${item}]: ${f.join(' | ')}`);
      const ok = !['ERRO-TECNICO', 'SPINNER-INFINITO', 'EM-BRANCO'].includes(c.resultado) && f.length === 0;
      todos.push({ perfil, rota: `menu: ${item}`, modo: 'nav', esp: 'abre', resultado: c.resultado, ok, detalhe: c.hash });
    }

    escreverRelatorio();
    expect(fatais, `erros fatais de console/rede para ${perfil}`).toEqual([]);
    const ruins = todos.filter((o) => o.perfil === perfil && !o.ok);
    expect(ruins.map((o) => `${o.rota} [${o.modo}] esperado=${o.esp} obtido=${o.resultado} ${o.detalhe}`), `pares com problema para ${perfil}`).toEqual([]);
  });
}

async function descobrirMenu(app: App): Promise<string[]> {
  const page = app.page;
  const antes = new Set((await botoes(page)).map((b) => b.nome));
  await app.tocar('Abrir menu de navegação');
  // menu em arvore: grupos sempre recolhidos; abre todos para ver os itens
  await app.expandirTodosOsGrupos();
  await page.mouse.move(120, 300);
  for (let i = 0; i < 10; i++) await page.mouse.wheel(0, -600);
  await page.waitForTimeout(300);
  const vistos = new Set<string>();
  for (let i = 0; i < 14; i++) {
    for (const b of await botoes(page)) if (!antes.has(b.nome)) vistos.add(b.nome);
    await page.mouse.move(120, 500);
    await page.mouse.wheel(0, 400);
    await page.waitForTimeout(250);
  }
  await page.keyboard.press('Escape');
  const ignorar = /sair|logout|fechar|menu|voltar/i;
  // nomes dos grupos nao sao itens (so expandem); o Flutter pode acrescentar o estado ao rotulo
  const ehGrupo = (n: string) => MENU_GRUPOS.some((g) => grupoMenu(g).test(n));
  return [...vistos].filter((n) => !ignorar.test(n) && !ehGrupo(n)).slice(0, 60);
}

function escreverRelatorio() {
  const linhas: string[] = ['# Matriz perfil x tela', '', 'Gerada por `e2e/tests/10-matriz-perfis.spec.ts`. Esperado conforme `internal/authz`: dono/editor escrevem; operador so registra o dia a dia (sem gestao); visualizador, tecnico e admin nao escrevem; admin nao ve dados de granja; `/produtores` so tecnico; `/admin/ia` e terminais so admin.', ''];
  const total = todos.length;
  const ok = todos.filter((o) => o.ok).length;
  linhas.push(`**${total} pares (nav + URL direta + itens do menu): ${ok} ok, ${total - ok} com problema.**`, '');
  for (const perfil of PERFIS) {
    const lista = todos.filter((o) => o.perfil === perfil);
    if (!lista.length) continue;
    linhas.push(`## ${perfil} (${CONTAS[perfil].email})`, '', '| Rota | Modo | Esperado | Obtido | OK | Detalhe |', '|---|---|---|---|---|---|');
    for (const o of lista) linhas.push(`| \`${o.rota}\` | ${o.modo} | ${o.esp} | ${o.resultado} | ${o.ok ? 'sim' : '**NAO**'} | ${o.detalhe.replace(/\|/g, '/')} |`);
    linhas.push('');
  }
  // cada worker escreve o seu; o arquivo final e mesclado por perfil
  const dir = path.resolve(__dirname, '..');
  const parcial = path.join(dir, 'test-results', `matriz-${process.pid}.json`);
  fs.mkdirSync(path.dirname(parcial), { recursive: true });
  fs.writeFileSync(parcial, JSON.stringify(todos));
  // mescla todos os parciais existentes
  const merged: Obs[] = [];
  for (const f of fs.readdirSync(path.dirname(parcial))) {
    if (/^matriz-\d+\.json$/.test(f)) {
      try { merged.push(...JSON.parse(fs.readFileSync(path.join(path.dirname(parcial), f), 'utf8'))); } catch { /* parcial em escrita */ }
    }
  }
  const unicos = new Map<string, Obs>();
  for (const o of merged) unicos.set(`${o.perfil}|${o.modo}|${o.rota}`, o);
  const finais = [...unicos.values()];
  const out: string[] = [linhas[0], '', linhas[2], ''];
  const t = finais.length; const k = finais.filter((o) => o.ok).length;
  out.push(`**${t} pares (navegacao + URL direta + itens do menu): ${k} ok, ${t - k} com problema.**`, '');
  out.push('| Perfil | Pares | Ok | Problemas |', '|---|---|---|---|');
  for (const perfil of PERFIS) {
    const l = finais.filter((o) => o.perfil === perfil);
    if (l.length) out.push(`| ${perfil} | ${l.length} | ${l.filter((o) => o.ok).length} | ${l.filter((o) => !o.ok).length} |`);
  }
  out.push('');
  for (const perfil of PERFIS) {
    const l = finais.filter((o) => o.perfil === perfil);
    if (!l.length) continue;
    out.push(`## ${perfil} (${CONTAS[perfil].email})`, '', '| Rota | Modo | Esperado | Obtido | OK | Detalhe |', '|---|---|---|---|---|---|');
    for (const o of l) out.push(`| \`${o.rota}\` | ${o.modo} | ${o.esp} | ${o.resultado} | ${o.ok ? 'sim' : '**NAO**'} | ${o.detalhe.replace(/\|/g, '/')} |`);
    out.push('');
  }
  fs.writeFileSync(path.join(dir, 'matriz-perfis.md'), out.join('\n'));
}
