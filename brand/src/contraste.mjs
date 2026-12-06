// Verifica o contraste (WCAG 2.x) das pareações aprovadas em brand/tokens.json.
// Uso: node brand/src/contraste.mjs   (sai com código 1 se algum par reprovar)
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const aqui = dirname(fileURLToPath(import.meta.url));
const tokens = JSON.parse(readFileSync(join(aqui, '..', 'tokens.json'), 'utf8'));

const nomes = {};
for (const grupo of ['marca', 'neutro']) {
  for (const [k, v] of Object.entries(tokens.cor[grupo])) nomes[k] = v.valor;
}
for (const [k, v] of Object.entries(tokens.cor.estado)) nomes[k] = v.valor;

const hex = (c) => (c.startsWith('#') ? c : nomes[c]);
const canal = (v) => {
  const s = v / 255;
  return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
};
const lum = (h) => {
  const n = parseInt(h.slice(1), 16);
  return 0.2126 * canal((n >> 16) & 255) + 0.7152 * canal((n >> 8) & 255) + 0.0722 * canal(n & 255);
};
export const razao = (a, b) => {
  const [l1, l2] = [lum(hex(a)), lum(hex(b))].sort((x, y) => y - x);
  return (l1 + 0.05) / (l2 + 0.05);
};
const nivel = (r) => (r >= 7 ? 'AAA' : r >= 4.5 ? 'AA' : r >= 3 ? 'AA grande/UI' : 'reprovado');

let falhas = 0;
console.log('Pareações aprovadas');
for (const p of tokens.contraste.pares) {
  const r = razao(p.texto, p.fundo);
  const ok = r >= p.minimo;
  if (!ok) falhas++;
  console.log(
    `${ok ? 'OK ' : 'ERRO'} ${r.toFixed(2).padStart(5)}:1  ${nivel(r).padEnd(13)} ${p.texto} sobre ${p.fundo} (mín. ${p.minimo}) - ${p.uso}`,
  );
}
console.log('\nPareações proibidas (devem ficar abaixo de 3:1 ou ser só decorativas)');
for (const p of tokens.contraste.proibidos) {
  const r = razao(p.texto, p.fundo);
  console.log(`     ${r.toFixed(2).padStart(5)}:1  ${p.texto} sobre ${p.fundo} - ${p.motivo}`);
}

// Daltonismo: verde-campo e âmbar precisam diferir em luminância, não só em matiz.
const dl = razao('verde-campo', 'ambar-campanula');
console.log(`\nVerde-campo x âmbar-campânula: ${dl.toFixed(2)}:1 de diferença de luminância`);
if (dl < 3) {
  console.log('ERRO: verde e âmbar indistinguíveis em escala de cinza');
  falhas++;
}
process.exit(falhas ? 1 : 0);
