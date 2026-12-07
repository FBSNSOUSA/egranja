import { expect, Locator, Page, TestInfo } from '@playwright/test';
import { Api, BASE, CONTAS, Perfil } from './api';

/**
 * Helpers de "usuario humano" sobre o Flutter web com semantica ligada (E2E=true).
 * A arvore de semantica vira DOM: campos sao <input aria-label=...>, botoes sao
 * <flt-semantics role=button>, textos sao <span>. As Keys do Flutter nao aparecem no
 * DOM; o seletor que funciona e o rotulo acessivel (o que um leitor de tela ouve).
 */
/** Grupos (sempre recolhidos) do menu lateral, na ordem do app_shell.dart. */
export const MENU_GRUPOS = ['Tarefas do dia', 'Painel técnico', 'Monitoramento', 'Sanidade', 'Operacional', 'Análise', 'Conta e cobrança', 'Administração'];

/** Item do menu -> grupo(s) que o contem (app_shell.dart). Itens de topo (Início, Mensagens, Configurações, Privacidade, Sair) nao entram. */
export const MENU_GRUPO: Record<string, string[]> = {
  Produtores: ['Painel técnico'],
  Granjas: ['Tarefas do dia', 'Painel técnico'],
  'Checklist diário': ['Tarefas do dia', 'Painel técnico'],
  'Novo lote': ['Tarefas do dia'],
  Alertas: ['Tarefas do dia', 'Painel técnico'],
  'Sensores IoT': ['Monitoramento'], 'Configuração de IoT': ['Monitoramento'], Clima: ['Monitoramento'], 'Mapa dos galpões': ['Monitoramento'],
  'Vacinações': ['Sanidade'], Medicamentos: ['Sanidade'], Visitantes: ['Sanidade'], 'Vacinas programadas': ['Sanidade'],
  GTA: ['Sanidade'], Biosseguridade: ['Sanidade'], 'Trilha de auditoria': ['Sanidade'],
  Tarefas: ['Operacional'], "Cloro e caixa d'água": ['Operacional'], 'Pragas e roedores': ['Operacional'],
  'Linha do tempo do lote': ['Operacional'], 'Romaneio de entrega': ['Operacional'], 'Simulador do lote': ['Operacional'],
  'Caixa da propriedade': ['Operacional'], 'Notas fiscais': ['Operacional'], 'Ciclo do galpão': ['Operacional'],
  'Registro por voz': ['Operacional'], 'Auditoria sanitária (PDF)': ['Operacional'], Equipe: ['Operacional'], 'Tablets e PIN': ['Operacional'],
  'Painel e comparativo': ['Análise'], 'Relatórios': ['Análise'], 'Assistente de IA': ['Análise'], Financeiro: ['Análise'], 'Provedores de IA': ['Análise'],
  'Meu plano e faturas': ['Conta e cobrança'], Cooperados: ['Conta e cobrança'], 'Patrocínios': ['Conta e cobrança'], Faturas: ['Conta e cobrança'],
  Planos: ['Administração'], Assinaturas: ['Administração'], 'Organizações': ['Administração'], 'Parâmetros de cobrança': ['Administração'],
};

const escapar = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
/** Nome exato (evita "Tarefas" casar com o grupo "Tarefas do dia"). */
const exato = (s: string) => new RegExp(`^${escapar(s)}$`);
/** Grupo do menu: o rotulo semantico comeca pelo nome (o Flutter pode acrescentar o estado). */
export const grupoMenu = (s: string) => new RegExp(`^${escapar(s)}\\b`);

export class App {
  private n = 0;
  constructor(public page: Page, private info: TestInfo) {}

  // ---------- sessao ----------
  /** Entra pela API e injeta a sessao no localStorage (uma sessao nova por teste). */
  static async comSessao(page: Page, info: TestInfo, api: Api): Promise<App> {
    const s = api.sessao!;
    await page.context().addInitScript(([a, r, u]: any) => {
      localStorage.setItem('egranja_access_token', a);
      localStorage.setItem('egranja_refresh_token', r);
      localStorage.setItem('egranja_user', JSON.stringify({
        id: u.id, login: '', nome: u.nome, tipo: u.tipo, ativo: true, email: '', telefone: '', foto_url: '',
      }));
    }, [s.access_token, s.refresh_token, s.usuario]);
    return new App(page, info);
  }

  static async como(page: Page, info: TestInfo, p: Perfil): Promise<{ app: App; api: Api }> {
    const api = await Api.como(p);
    return { app: await App.comSessao(page, info, api), api };
  }

  // ---------- navegacao ----------
  /** Abre uma rota (#/caminho). Na primeira vez carrega o app; depois troca o hash. */
  async abrir(rota: string, esperar?: string | RegExp) {
    const r = rota.startsWith('/') ? rota : `/${rota}`;
    if (this.page.url() === 'about:blank') {
      await this.page.goto(`${BASE}/#${r}`);
      await this.page.locator('flt-semantics-host').waitFor({ state: 'attached', timeout: 60_000 });
    } else {
      await this.page.evaluate((h) => { location.hash = h; }, `#${r}`);
    }
    if (esperar) await this.ver(esperar);
    else await this.page.waitForTimeout(1500);
  }

  async recarregar() {
    await this.page.reload();
    await this.page.locator('flt-semantics-host').waitFor({ state: 'attached', timeout: 60_000 });
    await this.page.waitForTimeout(2500);
  }

  hash(): Promise<string> { return this.page.evaluate(() => location.hash); }

  /**
   * Abre o menu lateral e toca nos itens. O menu e uma arvore com grupos sempre
   * recolhidos: se o item nao estiver visivel, expande o grupo que o contem
   * (MENU_GRUPO) ou, para itens fora do mapa, os grupos ate achar.
   */
  async menu(...caminho: string[]) {
    await this.tocar('Abrir menu de navegação');
    for (const item of caminho) {
      const alvo = exato(item);
      if (!(await this.temControle(alvo))) await this.expandirGrupoDe(item);
      await this.rolarAte(alvo, 120, 500);
      await this.tocar(alvo);
    }
  }

  /** Expande o grupo do menu que contem [item] (menu ja aberto). */
  async expandirGrupoDe(item: string) {
    const alvo = exato(item);
    const conhecidos = MENU_GRUPO[item] ?? [];
    const ordem = [...conhecidos, ...MENU_GRUPOS.filter((g) => !conhecidos.includes(g))];
    for (const grupo of ordem) {
      if (await this.temControle(alvo)) return;
      const g = grupoMenu(grupo);
      await this.rolarAte(g, 120, 500, 8);
      if (!(await this.temControle(g)) || (await this.alvo(g).getAttribute('aria-expanded')) === 'true') continue;
      await this.tocar(g, { esperar: 700 });
      await this.rolarAte(alvo, 120, 500, 6);
    }
  }

  /** Expande todos os grupos do menu lateral (menu ja aberto). */
  async expandirTodosOsGrupos() {
    for (const grupo of MENU_GRUPOS) {
      const g = grupoMenu(grupo);
      await this.rolarAte(g, 120, 500, 8);
      if (!(await this.temControle(g))) continue;
      if ((await this.alvo(g).getAttribute('aria-expanded')) === 'true') continue;
      await this.tocar(g, { esperar: 600 });
    }
  }

  // ---------- ver ----------
  private texto(t: string | RegExp): Locator {
    return this.page.locator('flt-semantics-host').getByText(t).or(this.page.getByLabel(t)).first();
  }

  async ver(t: string | RegExp, timeout = 20_000) {
    await expect(this.texto(t), `texto "${t}" na tela`).toBeAttached({ timeout });
  }

  async naoVer(t: string | RegExp, timeout = 5_000) {
    await expect(this.page.locator('flt-semantics-host').getByText(t).or(this.page.getByLabel(t))).toHaveCount(0, { timeout });
  }

  async temTexto(t: string | RegExp): Promise<boolean> {
    return (await this.texto(t).count()) > 0;
  }

  /** Todo o texto semantico visivel (para conferir valores). */
  async conteudo(): Promise<string> {
    return this.page.evaluate(() => (document.querySelector('flt-semantics-host') as HTMLElement | null)?.textContent || '');
  }

  /** Texto e rotulos acessiveis de toda a tela (inclui o que so existe em aria-label). */
  async todoTexto(): Promise<string> {
    return this.page.evaluate(() => [...document.querySelectorAll('flt-semantics-host *')].map((n) => (n.getAttribute('aria-label') || '') + ' ' + (n.childNodes.length === 1 && n.firstChild?.nodeType === 3 ? n.textContent : '')).join(' '));
  }

  // ---------- acoes ----------
  private alvo(nome: string | RegExp): Locator {
    const roles = ['button', 'tab', 'checkbox', 'radio', 'switch', 'link', 'menuitem', 'option'] as const;
    return roles.map((r) => this.page.getByRole(r, { name: nome })).reduce((a, b) => a.or(b)).first();
  }

  /**
   * Toca num botao, aba, opcao ou chave pelo nome acessivel.
   * modo "centro" (padrao): clique de mouse no centro da caixa semantica;
   * modo "esquerda": perto da borda esquerda (tile desenhado so numa parte da linha);
   * modo "semantico": acao de toque da arvore de acessibilidade, sem depender da
   * geometria (caixa mesclada maior que o botao desenhado).
   */
  async tocar(nome: string | RegExp, opts: { esperar?: number; modo?: 'centro' | 'esquerda' | 'semantico' } = {}) {
    let el = this.alvo(nome);
    try {
      await expect(el, `controle "${nome}"`).toBeAttached({ timeout: 12_000 });
    } catch (e) {
      // nem todo toque expoe papel de botao: ultimo recurso, o texto visivel
      const porTexto = this.page.locator('flt-semantics-host').getByText(nome).first();
      if (!(await porTexto.count())) throw e;
      el = porTexto;
    }
    const modo = opts.modo ?? 'centro';
    if (modo === 'semantico') {
      await el.dispatchEvent('click', undefined, { timeout: 20_000 });
    } else {
      try {
        const box = await el.boundingBox();
        const pos = modo === 'esquerda' && box ? { x: Math.min(30, box.width / 2), y: box.height / 2 } : undefined;
        await el.click({ timeout: 3_000, position: pos });
      } catch {
        // fora da area visivel (lista rolavel): o clique semantico dispara o toque do Flutter
        await el.dispatchEvent('click');
      }
    }
    await this.page.waitForTimeout(opts.esperar ?? 600);
  }

  /** Rola uma lista/menu (roda do mouse) ate o controle existir no DOM. */
  async rolarAte(nome: string | RegExp, x = 640, y = 500, max = 25) {
    for (let i = 0; i < max; i++) {
      if (await this.alvo(nome).count()) return;
      await this.page.mouse.move(x, y);
      await this.page.mouse.wheel(0, 350);
      await this.page.waitForTimeout(250);
    }
  }

  async temControle(nome: string | RegExp): Promise<boolean> {
    return (await this.alvo(nome).count()) > 0;
  }

  /** Campo pelo rotulo acessivel (aceita trecho do rotulo). */
  campo(rotulo: string): Locator {
    return this.page.locator(`input[aria-label*="${rotulo}" i],textarea[aria-label*="${rotulo}" i]`).first();
  }

  /** Digita no campo como uma pessoa: toca, limpa e digita (virgula decimal inclusa). */
  async digitar(rotulo: string, valor: string) {
    const c = this.campo(rotulo);
    await expect(c, `campo "${rotulo}"`).toBeAttached({ timeout: 20_000 });
    try { await c.click({ timeout: 3_000 }); } catch { await c.dispatchEvent('click'); await c.focus(); }
    await this.page.waitForTimeout(400);
    await this.page.keyboard.press('Control+A');
    await this.page.keyboard.type(valor, { delay: 12 });
    await this.page.waitForTimeout(150);
  }

  /** Abre um seletor (campo de selecao) e escolhe a opcao. */
  async escolher(rotulo: string, opcao: string | RegExp) {
    // seletor de bottom sheet (input "..., campo de selecao") ou dropdown (botao com o nome do campo)
    const c = this.campo(`${rotulo}, campo de sele`).or(this.page.getByRole('button', { name: rotulo, exact: false })).first();
    await expect(c, `seletor "${rotulo}"`).toBeAttached({ timeout: 20_000 });
    const busca = this.page.locator('input[aria-label*="Buscar" i]').first();
    // a lista pode abrir vazia se os dados ainda estao carregando: fecha e abre de novo
    for (let tentativa = 0; tentativa < 4 && !(await this.alvo(opcao).count()); tentativa++) {
      if (tentativa > 0) { await this.page.keyboard.press('Escape'); await this.page.waitForTimeout(1200); }
      try { await c.click({ timeout: 3_000 }); } catch { await c.dispatchEvent('click'); }
      for (let i = 0; i < 12 && !(await this.alvo(opcao).count()); i++) await this.page.waitForTimeout(300);
    }
    if ((await busca.count()) && !(await this.alvo(opcao).count())) {
      const termo = typeof opcao === 'string' ? opcao : opcao.source.split(String.fromCharCode(92)).join('');
      if (/^[\w\s.-]+$/.test(termo)) {
        await busca.dispatchEvent('click'); await busca.focus();
        await this.page.keyboard.type(termo, { delay: 10 });
        await this.page.waitForTimeout(700);
      }
    }
    await this.tocar(opcao, { esperar: 800 });
  }

  async valorCampo(rotulo: string): Promise<string> {
    return this.campo(rotulo).inputValue();
  }

  async voltar() { await this.page.goBack(); await this.page.waitForTimeout(800); }

  // ---------- evidencia ----------
  /** Screenshot numerado por passo, anexado ao relatorio HTML. */
  async foto(nome: string) {
    this.n += 1;
    const arq = `${String(this.n).padStart(2, '0')}-${nome.replace(/[^a-z0-9]+/gi, '_')}.png`;
    const buf = await this.page.screenshot({ path: this.info.outputPath(arq) });
    await this.info.attach(`${String(this.n).padStart(2, '0')} ${nome}`, { body: buf, contentType: 'image/png' });
  }
}
