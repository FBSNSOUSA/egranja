// Conceitos explorados para o símbolo (brand/exploracao/). Rode depois de gerar_svgs.mjs.
// Uso: node brand/src/exploracao.mjs
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const aqui = dirname(fileURLToPath(import.meta.url));
const raiz = join(aqui, '..');
const out = join(raiz, 'exploracao');
mkdirSync(out, { recursive: true });
const VERDE = '#1B6E3A', AMBAR = '#F2A51A', TINTA = '#17201B', BRANCO = '#FFFFFF';

// Cada conceito devolve o miolo (100 x 100) dadas a cor principal e a de destaque.
const conceitos = {
  // A. G-galpão: o símbolo gerado por gerar_svgs.mjs
  'a-g-galpao': (p, d) => {
    const s = readFileSync(join(raiz, 'logo', 'granjex-simbolo.svg'), 'utf8');
    const vb = s.match(/viewBox="0 ([\d.]+) 100 ([\d.]+)"/);
    const g = s.match(/<g[\s\S]*<\/g>/)[0].replaceAll('#1B6E3A', p).replaceAll('#F2A51A', d);
    const dy = -(+vb[1]) + (100 - +vb[2]) / 2;
    return `<g transform="translate(0 ${dy.toFixed(2)})">${g}</g>`;
  },
  // B. Monograma GX: quadrado aberto (G) com um X no miolo
  'b-monograma-gx': (p, d) =>
    `<path fill="${p}" d="M0 0H100V30H84V16H16V84H84V60H56V46H100V100H0Z"/>` +
    `<path fill="${d}" d="M26 26h9l8 10 8-10h9l-12.5 14L60 54h-9l-8-10-8 10h-9l12.5-14Z"/>`,
  // C. Sulcos de plantio: círculo com três faixas diagonais (linhas de lavoura)
  'c-sulcos': (p, d) =>
    `<defs><clipPath id="c"><circle cx="50" cy="50" r="50"/></clipPath></defs>` +
    `<g clip-path="url(#c)"><rect width="100" height="100" fill="${p}"/>` +
    `<path fill="${BRANCO === p ? VERDE : BRANCO}" d="M-10 62L62 -10H78L-10 78Z M8 96L96 8V26L26 96Z"/>` +
    `<path fill="${d}" d="M44 104L104 44V60L60 104Z"/></g>`,
  // D. X de grãos: quatro grãos (elipses) em X
  'd-x-graos': (p, d) => {
    const grao = (ang, cor) =>
      `<ellipse cx="50" cy="22" rx="12" ry="21" fill="${cor}" transform="rotate(${ang} 50 50)"/>`;
    return grao(45, p) + grao(135, d) + grao(225, p) + grao(315, p);
  },
};

const svg = (w, h, corpo) =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}">${corpo}</svg>\n`;

for (const [nome, f] of Object.entries(conceitos)) {
  writeFileSync(join(out, `${nome}.svg`), svg(100, 100, f(VERDE, AMBAR)));
  writeFileSync(join(out, `${nome}-mono.svg`), svg(100, 100, f(TINTA, TINTA)));
  // ícone: fundo verde, símbolo branco (o conceito C já é um disco, vai em branco)
  const miolo = nome === 'c-sulcos' ? f(BRANCO, AMBAR).replace(`fill="${BRANCO}" d="M-10`, `fill="${VERDE}" d="M-10`) : f(BRANCO, AMBAR);
  writeFileSync(
    join(out, `${nome}-icone.svg`),
    svg(100, 100, `<rect width="100" height="100" rx="22" fill="${VERDE}"/><g transform="translate(20 20) scale(0.6)">${miolo}</g>`),
  );
}
console.log('conceitos gerados em brand/exploracao');
