// Ordem global de IA em todas as capacidades.
//   PRIMEIRO=gemini (padrao): Gemini em 1o e o mock em seguida (uso manual).
//     sh scripts/dev.sh ia-gemini-primeiro
//   PRIMEIRO=mock: mock em 1o e o Gemini (se houver) em seguida. A suite E2E
//     espera as respostas simuladas do mock; `dev.sh e2e` chama isto antes.
// Variaveis: API (padrao http://localhost:8080), ADMIN_LOGIN, ADMIN_SENHA
// (padrao: conta admin do seed de desenvolvimento). Nunca imprime chaves.
const API = process.env.API || 'http://localhost:8080';
const login = process.env.ADMIN_LOGIN || 'admin@granjex.dev';
const senha = process.env.ADMIN_SENHA || 'Admin@Dev2026';
const primeiro = (process.env.PRIMEIRO || 'gemini').toLowerCase();

async function chamar(metodo, caminho, token, corpo) {
  const r = await fetch(API + caminho, {
    method: metodo,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: corpo ? JSON.stringify(corpo) : undefined,
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${metodo} ${caminho}: HTTP ${r.status} ${j?.error?.message || ''}`);
  return j.data;
}

const { access_token: token } = await chamar('POST', '/api/v1/auth/login', null, { login, senha });
const lista = await chamar('GET', '/api/v1/admin/ai/provedores', token);
const provedores = Array.isArray(lista) ? lista : lista.items || [];
const gemini = provedores.find((p) => p.tipo_adaptador === 'gemini' && p.ativo);
const mock = provedores.find((p) => p.tipo_adaptador === 'mock' && p.ativo);

let ordem;
if (primeiro === 'mock') {
  if (!mock) {
    console.log('nenhum provedor mock ativo (o bootstrap de desenvolvimento deveria cria-lo)');
    process.exit(1);
  }
  ordem = [mock, ...(gemini ? [gemini] : [])];
} else {
  if (!gemini) {
    console.log('nenhum provedor Gemini ativo (defina GEMINI_API_KEY antes do 1o boot ou cadastre na tela de provedores)');
    process.exit(1);
  }
  ordem = [gemini, ...(mock ? [mock] : [])];
}
for (const capacidade of ['text', 'vision', 'audio', 'embeddings']) {
  await chamar('PUT', '/api/v1/admin/ai/ordem', token, { escopo_tipo: 'global', capacidade, provider_ids: ordem.map((p) => p.id) });
  console.log(`${capacidade}: ${ordem.map((p) => p.nome).join(' -> ')}`);
}
