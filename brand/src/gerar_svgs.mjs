// Gera todos os SVGs da marca Granjex a partir de geometria e dos contornos da Barlow.
// Uso: node brand/src/gerar_svgs.mjs
// - brand/logo/*.svg: só caminhos (nenhum texto depende de fonte instalada).
// - brand/src/aplicacoes/*.svg: capas, cards e ícones; os textos de apoio usam
//   <text> com Barlow e Inter e são renderizados no container (renderizar.sh), que tem as fontes.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const aqui = dirname(fileURLToPath(import.meta.url));
const raiz = join(aqui, '..');
const tokens = JSON.parse(readFileSync(join(raiz, 'tokens.json'), 'utf8'));
const glifos = JSON.parse(readFileSync(join(aqui, 'glifos.json'), 'utf8'));
const C = Object.fromEntries(
  ['marca', 'neutro'].flatMap((g) => Object.entries(tokens.cor[g]).map(([k, v]) => [k, v.valor])),
);
const MOD = tokens.cor.modulo;

const n = (v) => +v.toFixed(2);

// ---------------------------------------------------------------------------
// Geometria: contorno de uma linha poligonal aberta com espessura t,
// junção em esquadria (miter) e ponta reta. Devolve os vértices do polígono.
function contorno(pts, t, { corteIni = null, corteFim = null } = {}) {
  const h = t / 2;
  const segs = [];
  for (let i = 0; i < pts.length - 1; i++) {
    const [x1, y1] = pts[i], [x2, y2] = pts[i + 1];
    const L = Math.hypot(x2 - x1, y2 - y1);
    const d = [(x2 - x1) / L, (y2 - y1) / L];
    segs.push({ p: pts[i], q: pts[i + 1], d, nl: [d[1], -d[0]] });
  }
  const off = (s, lado) => {
    const k = lado * h;
    return [
      [s.p[0] + s.nl[0] * k, s.p[1] + s.nl[1] * k],
      [s.q[0] + s.nl[0] * k, s.q[1] + s.nl[1] * k],
    ];
  };
  const inter = (a, b) => {
    const [[x1, y1], [x2, y2]] = a, [[x3, y3], [x4, y4]] = b;
    const den = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4);
    const u = ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / den;
    return [x1 + u * (x2 - x1), y1 + u * (y2 - y1)];
  };
  const lado = (s) => {
    const out = [];
    const ls = segs.map((sg) => off(sg, s));
    out.push(ls[0][0]);
    for (let i = 1; i < ls.length; i++) out.push(inter(ls[i - 1], ls[i]));
    out.push(ls[ls.length - 1][1]);
    return out;
  };
  const naVertical = (a, b, xc) => [xc, a[1] + ((xc - a[0]) * (b[1] - a[1])) / (b[0] - a[0])];
  const L1 = lado(1), L2 = lado(-1);
  for (const L of [L1, L2]) {
    if (corteIni !== null) L[0] = naVertical(L[0], L[1], corteIni);
    if (corteFim !== null) L[L.length - 1] = naVertical(L[L.length - 2], L[L.length - 1], corteFim);
  }
  return [...L1, ...L2.reverse()];
}
const poly = (pts) => 'M' + pts.map(([x, y]) => `${n(x)} ${n(y)}`).join('L') + 'Z';

// ---------------------------------------------------------------------------
// Símbolo: um "G" cujo topo é o telhado de duas águas de um galpão, com beiral
// à esquerda (o que o separa do ícone genérico de "casa"). Desenhado numa grade
// de 120 x 100 e normalizado para 100 de largura, com o piso em y = 100.
// t = espessura do traço. A barra do G é a peça de destaque (âmbar): a luz da
// campânula, o grão, a energia. Nada de ave: serve para qualquer criação.
export const GEOM = {};
function simbolo(t = 14) {
  const h = t / 2;
  const incl = Math.tan((24 * Math.PI) / 180); // caimento de telhado de galpão (baixo)
  const pico = [60, 10];
  const yTelhado = (x) => pico[1] + Math.abs(x - pico[0]) * incl;
  const xParE = 14 + h, xParD = 120 - h, piso = 100 - h;
  const pontaE = [0, yTelhado(0)]; // beiral: o telhado passa da parede
  const xPonta = pico[0] + (xParD - pico[0]) * 0.6;
  const pontaD = [xPonta, yTelhado(xPonta)];
  const topoParede = 60;
  const telhado = contorno([pontaD, pico, pontaE], t, { corteIni: xPonta, corteFim: 0 });
  const paredes = contorno([[xParE, yTelhado(xParE)], [xParE, piso], [xParD, piso], [xParD, topoParede]], t);
  const barra = [[66, topoParede], [xParD - h, topoParede], [xParD - h, topoParede + t], [66, topoParede + t]];
  const todos = [...telhado, ...paredes];
  const minX = Math.min(...todos.map((p) => p[0])), maxX = Math.max(...todos.map((p) => p[0]));
  const minY = Math.min(...todos.map((p) => p[1]));
  const esc = 100 / (maxX - minX);
  const H = (100 - minY) * esc;
  const tr = ([x, y]) => [(x - minX) * esc, 100 - (100 - y) * esc];
  GEOM.H = H;
  GEOM.beiral = tr([xParE + h, yTelhado(xParE + h) + h / Math.cos(Math.atan(incl))])[1];
  GEOM.t = t * esc;
  GEOM.barraTopo = tr([0, topoParede])[1];
  GEOM.beiralLarg = (xParE - h - minX) * esc;
  GEOM.pico = tr(pico);
  GEOM.incl = 24;
  return {
    corpo: poly(telhado.map(tr)) + poly(paredes.map(tr)),
    barra: poly(barra.map(tr)),
    H,
  };
}

// ---------------------------------------------------------------------------
// Texto em curvas a partir dos contornos da Barlow (extrair_glifos.py).
function transformaPath(d, s, dx, dy) {
  const tk = d.match(/[MLHVCQZ]|-?\d*\.?\d+(?:e-?\d+)?/gi);
  let out = '', cmd = '', idx = 0;
  for (const t of tk) {
    if (/[A-Z]/i.test(t)) { cmd = t; idx = 0; out += t; continue; }
    const v = +t;
    let r;
    if (cmd === 'H') r = v * s + dx;
    else if (cmd === 'V') r = v * s + dy;
    else r = idx % 2 === 0 ? v * s + dx : v * s + dy;
    idx++;
    out += (out.match(/[A-Z]$/i) ? '' : ' ') + n(r);
  }
  return out;
}
const AJUSTE = { 'R>A': -10, 'A>N': -6, 'J>E': 4, 'E>X': -4, 'C>O': -4 };
function texto(str, { peso = 'bold', cap = 54, x = 0, base = 100, track = 0.02 } = {}) {
  const g = glifos[peso];
  const s = cap / g.capHeight;
  let cx = x, d = '';
  [...str].forEach((ch, i) => {
    const gl = g.glifos[ch];
    if (ch !== ' ') d += transformaPath(gl.d, s, cx, base);
    const par = AJUSTE[`${ch}>${str[i + 1]}`] || 0;
    cx += (gl.adv + par) * s + (i < str.length - 1 ? track * cap * 1.0 : 0);
  });
  // a Barlow tem margem lateral própria; removemos a do primeiro glifo para alinhar ao grid
  return { d, largura: cx - x };
}

// ---------------------------------------------------------------------------
const VERSOES = {
  cor: { corpo: C['verde-campo'], barra: C['ambar-campanula'], nome: C['verde-mata'] },
  mono: { corpo: C.tinta, barra: C.tinta, nome: C.tinta },
  negativo: { corpo: C.branco, barra: C['ambar-campanula'], nome: C.branco },
  'mono-branco': { corpo: C.branco, barra: C.branco, nome: C.branco },
};

const svg = (w, h, corpo, titulo, minY = 0) =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 ${n(minY)} ${n(w)} ${n(h)}" width="${n(w)}" height="${n(h)}">
<title>${titulo}</title>
${corpo}
</svg>
`;

const T_PADRAO = 16, T_PEQUENO = 22;
const SB = simbolo(T_PADRAO);
const H = SB.H; // altura do símbolo quando a largura é 100
// centrar: centraliza o símbolo num quadro 100 x 100; senão, o piso fica em y = 100
function grupoSimbolo(v, { x = 0, y = 0, tam = 100, t = T_PADRAO, centrar = true } = {}) {
  const sb = simbolo(t);
  const k = tam / 100;
  const dy = centrar ? -(100 - sb.H) / 2 : 0;
  // centro óptico: o beiral pesa à esquerda, então o símbolo centralizado anda 1,5% para a direita
  const dx = centrar ? 1.5 : 0;
  return `<g transform="translate(${n(x + dx * k)} ${n(y + dy * k)}) scale(${n(k)})"><path fill="${v.corpo}" d="${sb.corpo}"/><path fill="${v.barra}" d="${sb.barra}"/></g>`;
}

const LOGO = join(raiz, 'logo');
const APL = join(aqui, 'aplicacoes');
mkdirSync(LOGO, { recursive: true });
mkdirSync(join(LOGO, 'modulos'), { recursive: true });
mkdirSync(APL, { recursive: true });
const grava = (dir, nome, conteudo) => writeFileSync(join(dir, nome), conteudo);

// Logotipo: caixa-alta da Barlow Bold. A linha de base fica no piso do galpão e
// o topo das versais na linha de baixo do beiral (construção do manual).
simbolo(T_PADRAO);
const CAP = 100 - GEOM.beiral;
const MARGEM_BARLOW = 47 * (CAP / 700); // lado esquerdo do G na Barlow
const GAP = 0.5 * CAP;
const TOPO = 100 - H;
console.log(`símbolo: H=${n(H)} beiral=${n(GEOM.beiral)} CAP=${n(CAP)} traço=${n(GEOM.t)}`);

for (const [ver, v] of Object.entries(VERSOES)) {
  const sufixo = ver === 'cor' ? '' : `-${ver}`;
  const so = (t) => grupoSimbolo(v, { centrar: false, t });
  grava(LOGO, `granjex-simbolo${sufixo}.svg`, svg(100, H, so(T_PADRAO), 'Granjex - símbolo', TOPO));
  grava(LOGO, `granjex-simbolo-pequeno${sufixo}.svg`, svg(100, simbolo(T_PEQUENO).H, so(T_PEQUENO), 'Granjex - símbolo para 16 a 48 px', 100 - simbolo(T_PEQUENO).H));
  // horizontal
  const xNome = 100 + GAP - MARGEM_BARLOW;
  const nm = texto('GRANJEX', { cap: CAP, x: xNome, base: 100 });
  grava(LOGO, `granjex-horizontal${sufixo}.svg`,
    svg(xNome + nm.largura, H, `${so(T_PADRAO)}
<path fill="${v.nome}" d="${nm.d}"/>`, 'Granjex - logotipo horizontal', TOPO));
  // empilhado: nome com a mesma largura visual do símbolo
  const capE = CAP * 0.62;
  const nmE0 = texto('GRANJEX', { cap: capE, x: 0, base: 0 });
  const largE = Math.max(nmE0.largura, 100);
  const base = 100 + 0.62 * CAP + capE;
  const nmE = texto('GRANJEX', { cap: capE, x: (largE - nmE0.largura) / 2 - 47 * (capE / 700) / 2, base });
  grava(LOGO, `granjex-empilhado${sufixo}.svg`,
    svg(largE, base - TOPO, `${grupoSimbolo(v, { x: (largE - 100) / 2, centrar: false })}
<path fill="${v.nome}" d="${nmE.d}"/>`, 'Granjex - logotipo empilhado', TOPO));
}

// Selos de módulo: logotipo horizontal + pílula com o nome do módulo na cor de apoio.
const NOMES_MOD = { corte: 'CORTE', postura: 'POSTURA', matrizes: 'MATRIZES', suinos: 'SUÍNOS', leite: 'LEITE', piscicultura: 'PISCICULTURA' };
for (const [k, m] of Object.entries(MOD).filter(([k]) => !k.startsWith("$"))) {
  const v = VERSOES.cor;
  const xNome = 100 + GAP - MARGEM_BARLOW;
  const nm = texto('GRANJEX', { cap: CAP, x: xNome, base: 100 });
  const capM = CAP * 0.42;
  const xP = xNome + nm.largura + CAP * 0.4;
  const tm0 = texto(NOMES_MOD[k], { peso: 'semibold', cap: capM, x: 0, base: 0, track: 0.08 });
  const padX = capM * 0.7, altP = capM * 2;
  const largP = tm0.largura + padX * 2;
  const yP = 100 - CAP + (CAP - altP) / 2;
  const tm = texto(NOMES_MOD[k], { peso: 'semibold', cap: capM, x: xP + padX, base: yP + (altP + capM) / 2, track: 0.08 });
  const corpo = `${grupoSimbolo(v, { centrar: false })}\n<path fill="${v.nome}" d="${nm.d}"/>\n<rect x="${n(xP)}" y="${n(yP)}" width="${n(largP)}" height="${altP}" rx="${altP / 2}" fill="${m.valor}"/>\n<path fill="${m.texto}" d="${tm.d}"/>`;
  grava(join(LOGO, 'modulos'), `granjex-${k}.svg`, svg(xP + largP, H, corpo, `Granjex ${NOMES_MOD[k]} - selo de módulo`, TOPO));
}

// ---------------------------------------------------------------------------
// Aplicações (fonte para os PNGs)
const FT = "font-family=\"Barlow\"";
const FI = "font-family=\"Inter\"";

// Galpões em perspectiva: padrão decorativo discreto (sem animais)
function galpoes(w, h, cor, op, { passo = 120, base = h } = {}) {
  let d = '';
  for (let x = -passo; x < w + passo; x += passo) {
    const l = passo * 0.78, a = l * 0.2; // oitão de galpão: largo, parede baixa, telhado de pouco caimento
    d += `M${n(x)} ${n(base)}V${n(base - a)}L${n(x + l / 2)} ${n(base - a - l * 0.16)}L${n(x + l)} ${n(base - a)}V${n(base)}`;
  }
  return `<path d="${d}" fill="none" stroke="${cor}" stroke-width="${n(passo * 0.03)}" stroke-linejoin="miter" opacity="${op}"/>`;
}
function linhasTelhado(w, h, cor, op, passo = 90) {
  // chevrons de telhado repetidos em diagonal suave
  let d = '';
  for (let y = passo / 2; y < h + passo; y += passo) {
    for (let x = (y / passo) % 2 ? 0 : passo / 2; x < w + passo; x += passo) {
      d += `M${n(x - passo * 0.22)} ${n(y + passo * 0.1)}L${n(x)} ${n(y - passo * 0.08)}L${n(x + passo * 0.22)} ${n(y + passo * 0.1)}`;
    }
  }
  return `<path d="${d}" fill="none" stroke="${cor}" stroke-width="${n(passo * 0.05)}" stroke-linecap="square" opacity="${op}"/>`;
}

// alt = altura do logotipo inteiro (a do símbolo)
function logoH(v, { x, y, alt }) {
  const k = alt / H;
  const xNome = 100 + GAP - MARGEM_BARLOW;
  const nm = texto('GRANJEX', { cap: CAP, x: xNome, base: 100 });
  return {
    svg: `<g transform="translate(${n(x)} ${n(y - TOPO * k)}) scale(${n(k)})">${grupoSimbolo(v, { centrar: false })}<path fill="${v.nome}" d="${nm.d}"/></g>`,
    largura: (xNome + nm.largura) * k,
  };
}
const larguraLogoH = (alt) => logoH(VERSOES.cor, { x: 0, y: 0, alt }).largura;

// Ícone do app (quadrado cheio; o sistema aplica a máscara)
function icone(lado, { fracao = 0.62, fundo = C['verde-campo'], t = T_PADRAO, raio = 0 } = {}) {
  const tam = lado * fracao;
  const v = { corpo: C.branco, barra: C['ambar-campanula'] };
  const bg = raio ? `<rect width="${lado}" height="${lado}" rx="${raio}" fill="${fundo}"/>` : `<rect width="${lado}" height="${lado}" fill="${fundo}"/>`;
  // compensação óptica: o telhado pesa em cima, desce 2%
  return svg(lado, lado, `${bg}\n${grupoSimbolo(v, { x: (lado - tam) / 2, y: (lado - tam) / 2 + lado * 0.01, tam, t })}`, 'Granjex - ícone');
}
grava(APL, 'icone-app.svg', icone(1024));
grava(APL, 'icone-maskable.svg', icone(512, { fracao: 0.5 }));
grava(APL, 'icone-pequeno.svg', icone(48, { fracao: 0.8, t: T_PEQUENO, raio: 9 }));
// Favicon desenhado na grade de 16 px (cada traço cai em pixel inteiro); 32 e 48 são 2x e 3x.
grava(APL, 'favicon-grade16.svg', svg(16, 16, `<rect width="16" height="16" rx="3" fill="${C['verde-campo']}"/>
<path fill="${C.branco}" d="M1 6.5L8 3L11 4.5V6.5L8 5L5 6.5V12H11V8H13V14H3V7.5L1 8.5Z"/>
<rect x="8" y="8" width="3" height="2" fill="${C['ambar-campanula']}"/>`, 'Granjex - favicon'));
// Android adaptativo: 108 dp -> 432 px; zona segura = círculo de 66% (72 dp)
grava(
  APL,
  'android-foreground.svg',
  svg(432, 432, grupoSimbolo({ corpo: C.branco, barra: C['ambar-campanula'] }, { x: 216 - 98, y: 216 - 98 + 3, tam: 196 }), 'Granjex - Android foreground'),
);
grava(APL, 'android-background.svg', svg(432, 432, `<rect width="432" height="432" fill="${C['verde-campo']}"/>`, 'Granjex - Android background'));
grava(
  APL,
  'android-monochrome.svg',
  svg(432, 432, grupoSimbolo(VERSOES['mono-branco'], { x: 216 - 98, y: 216 - 98 + 3, tam: 196 }), 'Granjex - Android ícone temático'),
);

// Avatar 1080 (funciona recortado em círculo)
grava(
  APL,
  'avatar.svg',
  svg(1080, 1080, `<rect width="1080" height="1080" fill="${C['verde-campo']}"/>\n${grupoSimbolo({ corpo: C.branco, barra: C['ambar-campanula'] }, { x: 540 - 280, y: 540 - 280 + 8, tam: 560 })}`, 'Granjex - avatar'),
);

// Google Play 1024 x 500
{
  const L = logoH(VERSOES.negativo, { x: 96, y: 150, alt: 104 });
  const c = `<rect width="1024" height="500" fill="${C['verde-mata']}"/>
${grupoSimbolo({ corpo: '#165A30', barra: '#165A30' }, { x: 770, y: 60, tam: 400 })}
${galpoes(1024, 500, C['verde-campo'], 0.7, { passo: 170, base: 500 })}
<rect x="0" y="0" width="1024" height="6" fill="${C['ambar-campanula']}"/>
${L.svg}
<text x="96" y="330" ${FT} font-weight="700" font-size="46" fill="${C.branco}">Funciona onde o sinal não chega.</text>
<text x="96" y="378" ${FI} font-weight="500" font-size="24" fill="${C['verde-broto']}">Sua granja sob controle.</text>`;
  grava(APL, 'google-play-destaque.svg', svg(1024, 500, c, 'Granjex - destaque Google Play'));
}

// YouTube 2560 x 1440, área segura central 1546 x 423 (x 507..2053, y 508..931)
{
  const alt = 150;
  const lw = larguraLogoH(alt);
  const L = logoH(VERSOES.negativo, { x: 1280 - lw / 2, y: 540, alt });
  const c = `<rect width="2560" height="1440" fill="${C['verde-mata']}"/>
${linhasTelhado(2560, 1440, C['verde-campo'], 0.35, 120)}
<rect x="507" y="508" width="1546" height="423" fill="${C['verde-mata']}"/>
${L.svg}
<text x="1280" y="800" text-anchor="middle" ${FT} font-weight="700" font-size="64" fill="${C.branco}">Funciona onde o sinal não chega.</text>
<text x="1280" y="872" text-anchor="middle" ${FI} font-weight="500" font-size="36" fill="${C['ambar-campanula']}">Tutoriais, manejo e números da granja</text>`;
  grava(APL, 'youtube-capa.svg', svg(2560, 1440, c, 'Granjex - capa YouTube'));
}

// LinkedIn 1584 x 396 (a foto de perfil cobre o canto inferior esquerdo)
{
  const alt = 92;
  const L = logoH(VERSOES.negativo, { x: 640, y: 96, alt });
  const c = `<rect width="1584" height="396" fill="${C['verde-mata']}"/>
${galpoes(1584, 396, C['verde-campo'], 0.7, { passo: 150, base: 396 })}
<rect x="0" y="0" width="1584" height="6" fill="${C['ambar-campanula']}"/>
${L.svg}
<text x="640" y="262" ${FT} font-weight="700" font-size="44" fill="${C.branco}">A gestão da sua granja na palma da mão.</text>
<text x="640" y="306" ${FI} font-weight="500" font-size="24" fill="${C['verde-broto']}">Para produtores, técnicos de campo e integradoras.</text>`;
  grava(APL, 'linkedin-capa.svg', svg(1584, 396, c, 'Granjex - capa LinkedIn'));
}

// Card de post Instagram 1080 x 1350 (modelo: dica técnica)
{
  const L = logoH(VERSOES.cor, { x: 80, y: 80, alt: 56 });
  const c = `<rect width="1080" height="1350" fill="${C.papel}"/>
<rect x="0" y="0" width="1080" height="12" fill="${C['verde-campo']}"/>
${L.svg}
<rect x="80" y="236" width="300" height="56" rx="28" fill="${C['ambar-campanula']}"/>
<text x="230" y="274" text-anchor="middle" ${FT} font-weight="700" font-size="26" letter-spacing="2" fill="${C.tinta}">DICA DE MANEJO</text>
<text ${FT} font-weight="700" font-size="84" fill="${C['verde-mata']}"><tspan x="80" y="410">Pesou o lote?</tspan><tspan x="80" y="506">Anote no dia.</tspan></text>
<text ${FI} font-weight="400" font-size="38" fill="${C.tinta}"><tspan x="80" y="616">A conversão alimentar só fecha certo quando</tspan><tspan x="80" y="668">o peso e a ração são da mesma data. No</tspan><tspan x="80" y="720">Granjex você registra no galpão, mesmo sem</tspan><tspan x="80" y="772">sinal, e o número sai na hora.</tspan></text>
<rect x="80" y="900" width="920" height="236" rx="16" fill="${C['verde-broto']}"/>
<text x="120" y="972" ${FI} font-weight="600" font-size="30" fill="${C['verde-mata']}">Conversão alimentar (CA)</text>
<text x="120" y="1060" ${FT} font-weight="700" font-size="54" fill="${C['verde-mata']}">ração consumida ÷ peso vivo total</text>
<text x="120" y="1106" ${FI} font-weight="500" font-size="26" fill="${C['cinza-texto']}">quanto menor, melhor (menos ração por quilo de frango)</text>
<rect x="0" y="1206" width="1080" height="144" fill="${C['verde-mata']}"/>
<text x="80" y="1290" ${FI} font-weight="600" font-size="32" fill="${C.branco}">@granjex</text>
<text x="1000" y="1290" text-anchor="end" ${FT} font-weight="700" font-size="34" fill="${C['ambar-campanula']}">Funciona onde o sinal não chega.</text>`;
  grava(APL, 'instagram-card.svg', svg(1080, 1350, c, 'Granjex - card Instagram'));
}
// ---------------------------------------------------------------------------
// Diagramas do manual (construção e área de proteção)
{
  simbolo(T_PADRAO);
  const MAN = join(raiz, 'manual', 'img');
  mkdirSync(MAN, { recursive: true });
  const t = GEOM.t;
  const fonte = 'font-family="Inter, Arial, sans-serif"';
  const cota = (x1, y1, x2, y2, txt, tx, ty, anc = 'start') =>
    `<path d="M${n(x1)} ${n(y1)}L${n(x2)} ${n(y2)}" stroke="#B42318" stroke-width="0.5"/><text x="${n(tx)}" y="${n(ty)}" ${fonte} font-size="4.2" fill="#B42318" text-anchor="${anc}">${txt}</text>`;
  const tracej = (y, x1, x2) => `<path d="M${n(x1)} ${n(y)}H${n(x2)}" stroke="#1D5FA6" stroke-width="0.4" stroke-dasharray="1.5 1"/>`;
  // grade em módulos de 1 traço
  let grade = '';
  for (let x = 0; x <= 100.01; x += t / 2) grade += `M${n(x)} ${n(TOPO)}V100`;
  for (let y = 100; y >= TOPO - 0.01; y -= t / 2) grade += `M0 ${n(y)}H100`;
  const corpo = `<rect x="-30" y="${n(TOPO - 14)}" width="210" height="${n(H + 30)}" fill="#fff"/>
<path d="${grade}" stroke="#D3DAD5" stroke-width="0.25" fill="none"/>
${grupoSimbolo({ corpo: C['verde-campo'], barra: C['ambar-campanula'] }, { centrar: false }).replace('<g ', '<g opacity="0.92" ')}
${tracej(GEOM.beiral, -4, 102)}${tracej(100, -4, 102)}${tracej(GEOM.barraTopo, 60, 102)}
<text x="104" y="${n(GEOM.beiral - 1.5)}" ${fonte} font-size="4.2" fill="#1D5FA6">linha do beiral = topo das versais</text>
<text x="104" y="98.5" ${fonte} font-size="4.2" fill="#1D5FA6">piso = linha de base do nome</text>
<text x="104" y="${n(GEOM.barraTopo - 1.5)}" ${fonte} font-size="4.2" fill="#1D5FA6">barra âmbar: 1 traço de altura</text>
${cota(GEOM.beiralLarg, 104, GEOM.beiralLarg + t, 104, '1 traço (t)', GEOM.beiralLarg, 109)}
${cota(0, GEOM.beiral + 3, GEOM.beiralLarg, GEOM.beiral + 3, '', 0, 0)}
<text x="-3" y="${n(GEOM.beiral + 4.5)}" text-anchor="end" ${fonte} font-size="4.2" fill="#B42318">beiral ≈ 1 t</text>
<text x="${n(GEOM.pico[0] + 14)}" y="${n(TOPO - 2)}" ${fonte} font-size="4.2" fill="#B42318">caimento de 24°</text>
<text x="-26" y="${n(TOPO + 4)}" ${fonte} font-size="3.6" fill="#525D56">grade: ½ traço</text>`;
  writeFileSync(join(MAN, 'construcao.svg'), svg(206, H + 30, corpo, 'Granjex - construção do símbolo', TOPO - 14).replace('viewBox="0 ', 'viewBox="-30 '));

  // Área de proteção: x = 2 traços em volta do logotipo horizontal
  const xNome = 100 + GAP - MARGEM_BARLOW;
  const nm = texto('GRANJEX', { cap: CAP, x: xNome, base: 100 });
  const L = xNome + nm.largura;
  const x = 2 * t;
  const caixa = (cx, cy) => `<rect x="${n(cx)}" y="${n(cy)}" width="${n(x)}" height="${n(x)}" fill="#1D5FA6" opacity="0.18"/><text x="${n(cx + x / 2)}" y="${n(cy + x / 2 + 3)}" text-anchor="middle" ${fonte} font-size="8" fill="#1D5FA6">x</text>`;
  const prot = `<rect x="${n(-x)}" y="${n(TOPO - x)}" width="${n(L + 2 * x)}" height="${n(H + 2 * x)}" fill="#fff" stroke="#1D5FA6" stroke-width="0.6" stroke-dasharray="3 2"/>
${caixa(-x, TOPO - x)}${caixa(L, TOPO - x)}${caixa(-x, 100)}${caixa(L, 100)}
${grupoSimbolo(VERSOES.cor, { centrar: false })}<path fill="${C['verde-mata']}" d="${nm.d}"/>`;
  writeFileSync(join(MAN, 'protecao.svg'), svg(L + 2 * x + 2, H + 2 * x + 2, prot, 'Granjex - área de proteção', TOPO - x - 1).replace('viewBox="0 ', `viewBox="${n(-x - 1)} `));
  console.log(`área de proteção: x = ${n(x)} (${n((x / H) * 100)}% da altura do símbolo)`);
}
console.log('SVGs gerados em brand/logo e brand/src/aplicacoes');
