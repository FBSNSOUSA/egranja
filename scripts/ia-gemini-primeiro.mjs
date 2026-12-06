// Coloca o provedor Gemini em 1o lugar (e o mock em seguida) em todas as
// capacidades da ordem global de IA. Uso: sh scripts/dev.sh ia-gemini-primeiro
// Variaveis: API (padrao http://localhost:8080), ADMIN_LOGIN, ADMIN_SENHA
// (padrao: conta admin do seed de desenvolvimento). Nunca imprime chaves.
const API = process.env.API || 'http://localhost:8080';
const login = process.env.ADMIN_LOGIN || 'admin@granjex.dev';
const senha = process.env.ADMIN_SENHA || 'Admin@Dev2026';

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
if (!gemini) {
  console.log('nenhum provedor Gemini ativo (defina GEMINI_API_KEY antes do 1o boot ou cadastre na tela de provedores)');
  process.exit(1);
}
const mock = provedores.find((p) => p.tipo_adaptador === 'mock' && p.ativo);
for (const capacidade of ['text', 'vision', 'audio', 'embeddings']) {
  const ids = [gemini.id, ...(mock ? [mock.id] : [])];
  await chamar('PUT', '/api/v1/admin/ai/ordem', token, { escopo_tipo: 'global', capacidade, provider_ids: ids });
  console.log(`${capacidade}: ${gemini.nome}${mock ? ` -> ${mock.nome}` : ''}`);
}
