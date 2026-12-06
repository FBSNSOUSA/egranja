// Cliente minimo da API (e do Mailpit) para preparar dados e conferir o resultado
// das acoes feitas na interface. Fala pelo mesmo endereco do app (proxy /api do nginx).
export const BASE = process.env.BASE_URL || 'http://localhost:18000';
export const API = `${BASE}/api/v1`;
export const MAILPIT = process.env.MAILPIT_URL || 'http://mailpit:8025';

export type Perfil =
  | 'produtorA' | 'produtorB' | 'tecnico' | 'visualizadora' | 'admin' | 'operador' | 'veterinaria';

export const CONTAS: Record<Perfil, { email: string; senha: string; nome: string }> = {
  produtorA: { email: 'joao.produtor@granjex.dev', senha: 'Produtor1@Dev2026', nome: 'João Produtor' },
  produtorB: { email: 'maria.produtora@granjex.dev', senha: 'Produtor2@Dev2026', nome: 'Maria Produtora' },
  tecnico: { email: 'carlos.tecnico@granjex.dev', senha: 'Tecnico@Dev2026', nome: 'Carlos Técnico' },
  visualizadora: { email: 'ana.visualizadora@granjex.dev', senha: 'Visual@Dev2026', nome: 'Ana Visualizadora' },
  admin: { email: 'admin@granjex.dev', senha: 'Admin@Dev2026', nome: 'Administradora Granjex' },
  operador: { email: 'pedro.operador@granjex.dev', senha: 'Operador@Dev2026', nome: 'Pedro Operador' },
  veterinaria: { email: 'vera.veterinaria@granjex.dev', senha: 'Vet@Dev2026', nome: 'Dra. Vera Veterinária' },
};

export const TERMINAL_CHAVE = 'dev-terminal-key-aviario1-0001';
export const OPERADOR_PIN = '2468';

export interface Sessao {
  access_token: string;
  refresh_token: string;
  usuario: { id: string; nome: string; tipo: string };
}

export class Api {
  constructor(public sessao?: Sessao) {}

  static async login(email: string, senha: string): Promise<Api> {
    const r = await fetch(`${API}/auth/login`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ login: email, senha }),
    });
    if (!r.ok) throw new Error(`login ${email}: ${r.status} ${await r.text()}`);
    const j: any = await r.json();
    return new Api(j.data as Sessao);
  }

  static async como(p: Perfil): Promise<Api> {
    return Api.login(CONTAS[p].email, CONTAS[p].senha);
  }

  async raw(method: string, path: string, body?: unknown, headers: Record<string, string> = {}) {
    const h: Record<string, string> = { ...headers };
    if (this.sessao) h.authorization = `Bearer ${this.sessao.access_token}`;
    if (body !== undefined) h['content-type'] = 'application/json';
    return fetch(`${API}${path}`, { method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) });
  }

  async json(method: string, path: string, body?: unknown): Promise<any> {
    const r = await this.raw(method, path, body);
    const t = await r.text();
    let j: any; try { j = JSON.parse(t); } catch { j = t; }
    return { status: r.status, body: j, data: j && j.data !== undefined ? j.data : j };
  }
  get = (p: string) => this.json('GET', p);
  post = (p: string, b?: unknown) => this.json('POST', p, b ?? {});
  put = (p: string, b?: unknown) => this.json('PUT', p, b ?? {});
  patch = (p: string, b?: unknown) => this.json('PATCH', p, b ?? {});
  del = (p: string) => this.json('DELETE', p);

  /** Ids do cenario semeado, descobertos pela API (mudam a cada seed). */
  async cenario() {
    const granjas = (await this.get('/granjas')).data as any[];
    const lotes = (await this.get('/lotes')).data as any[];
    return { granjas, lotes };
  }
}

export async function dadosDoSeed() {
  const a = await Api.como('produtorA');
  const b = await Api.como('produtorB');
  const ca = await a.cenario();
  const cb = await b.cenario();
  const granjaA = ca.granjas.find((g) => g.nome === 'Granja Boa Vista');
  const loteAtivoA = ca.lotes.find((l) => l.status === 'ativo');
  const loteFinalA = ca.lotes.find((l) => l.status === 'finalizado');
  const granjaB = cb.granjas[0];
  const loteB = cb.lotes[0];
  return { a, b, granjaA, granjaB, loteAtivoA, loteFinalA, loteB, galpaoA1: loteAtivoA.galpao_id as string };
}

// ---- Mailpit ----
export async function mailpitLimpar() {
  await fetch(`${MAILPIT}/api/v1/messages`, { method: 'DELETE' });
}

export async function mailpitUltimo(para: string, timeoutMs = 30_000): Promise<{ id: string; texto: string; assunto: string }> {
  const fim = Date.now() + timeoutMs;
  while (Date.now() < fim) {
    const r = await fetch(`${MAILPIT}/api/v1/search?query=${encodeURIComponent('to:' + para)}`);
    const j: any = await r.json();
    if (j.messages && j.messages.length) {
      const m = j.messages[0];
      const d: any = await (await fetch(`${MAILPIT}/api/v1/message/${m.ID}`)).json();
      return { id: m.ID, texto: `${d.Text || ''}\n${d.HTML || ''}`, assunto: d.Subject };
    }
    await new Promise((r) => setTimeout(r, 1000));
  }
  throw new Error(`nenhum e-mail para ${para} no Mailpit`);
}

export const AVISO_VERSAO = '2026-12-03';
/** Versao vigente do termo de uso (D83, GET /termos/uso). */
export const TERMO_USO_VERSAO = '2026-12-06';

/** Cria uma conta de produtor so deste teste (nao mexe nas contas do seed). */
export async function novoProdutor(prefixo = 'e2e'): Promise<{ api: Api; email: string; senha: string }> {
  const email = `${prefixo}.${Date.now()}.${Math.floor(Math.random() * 1e4)}@granjex.dev`;
  const senha = 'Teste@E2E2026';
  const r = await fetch(`${API}/auth/register`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ nome: `Produtor ${prefixo}`, email, senha, telefone: '49999990000', aceite_privacidade_versao: AVISO_VERSAO, aceite_termo_uso_versao: TERMO_USO_VERSAO }),
  });
  if (!r.ok) throw new Error(`register: ${r.status} ${await r.text()}`);
  return { api: await Api.login(email, senha), email, senha };
}

export function dataISO(diasAtras = 0): string {
  const d = new Date(Date.now() - diasAtras * 86_400_000);
  return d.toISOString().slice(0, 10);
}

/** Granja + galpao + lote ativo (alojado ha `dias`) para o dono `api`. */
export async function montarLote(api: Api, opts: { dias?: number; quantidade?: number; nome?: string } = {}) {
  const dias = opts.dias ?? 10;
  const g = await api.post('/granjas', { nome: opts.nome ?? 'Granja E2E', cidade: 'Chapeco', estado: 'SC', latitude: -27.1, longitude: -52.6 });
  if (g.status >= 300) throw new Error(`granja: ${JSON.stringify(g.body)}`);
  const p = await api.post('/galpaos', { granja_id: g.data.id, nome: 'Aviario E2E', capacidade: 30000, latitude: -27.1, longitude: -52.6, tipo_ventilacao: 'tunel' });
  if (p.status >= 300) throw new Error(`galpao: ${JSON.stringify(p.body)}`);
  const l = await api.post('/lotes', {
    galpao_id: p.data.id, data_alojamento: dataISO(dias), data_prevista_abate: dataISO(-(42 - dias)),
    quantidade: opts.quantidade ?? 20000, tipo: 'Misto', linhagem: 'Cobb 500', peso_inicial_g: 42,
  });
  if (l.status >= 300) throw new Error(`lote: ${JSON.stringify(l.body)}`);
  return { granja: g.data, galpao: p.data, lote: l.data };
}
