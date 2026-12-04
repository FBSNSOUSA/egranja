// Cliente minimo da API (e do Mailpit) para preparar dados e conferir o resultado
// das acoes feitas na interface. Fala pelo mesmo endereco do app (proxy /api do nginx).
export const BASE = process.env.BASE_URL || 'http://localhost:18000';
export const API = `${BASE}/api/v1`;
export const MAILPIT = process.env.MAILPIT_URL || 'http://mailpit:8025';

export type Perfil =
  | 'produtorA' | 'produtorB' | 'tecnico' | 'visualizadora' | 'admin' | 'operador' | 'veterinaria';

export const CONTAS: Record<Perfil, { email: string; senha: string; nome: string }> = {
  produtorA: { email: 'joao.produtor@egranja.dev', senha: 'Produtor1@Dev2026', nome: 'Joao Produtor' },
  produtorB: { email: 'maria.produtora@egranja.dev', senha: 'Produtor2@Dev2026', nome: 'Maria Produtora' },
  tecnico: { email: 'carlos.tecnico@egranja.dev', senha: 'Tecnico@Dev2026', nome: 'Carlos Tecnico' },
  visualizadora: { email: 'ana.visualizadora@egranja.dev', senha: 'Visual@Dev2026', nome: 'Ana Visualizadora' },
  admin: { email: 'admin@egranja.dev', senha: 'Admin@Dev2026', nome: 'Administradora eGranja' },
  operador: { email: 'pedro.operador@egranja.dev', senha: 'Operador@Dev2026', nome: 'Pedro Operador' },
  veterinaria: { email: 'vera.veterinaria@egranja.dev', senha: 'Vet@Dev2026', nome: 'Dra. Vera Veterinaria' },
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
  const galpoes = (await a.get(`/granjas/${granjaA.id}/galpoes`)).data as any[] | undefined;
  return { a, b, granjaA, granjaB, loteAtivoA, loteFinalA, loteB, galpaoA1: loteAtivoA.galpao_id as string, galpoes };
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
