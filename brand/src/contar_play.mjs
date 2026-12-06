// Confere os limites de caracteres da ficha da Google Play (brand/textos/google-play.md)
// e das bios (brand/textos/redes-sociais.md, blocos <!-- bio:rede:limite -->).
// Uso: node brand/src/contar_play.mjs
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const textos = join(dirname(fileURLToPath(import.meta.url)), '..', 'textos');
const conta = (s) => [...s].length;
let falhas = 0;

const play = readFileSync(join(textos, 'google-play.md'), 'utf8').replace(/\r\n/g, '\n');
for (const [campo, lim] of [['titulo', 30], ['curta', 80], ['longa', 4000]]) {
  const m = play.match(new RegExp(`<!-- ${campo} -->\\n([\\s\\S]*?)\\n<!-- /${campo} -->`));
  const c = conta(m[1]);
  if (c > lim) falhas++;
  console.log(`${c > lim ? 'ERRO' : 'OK  '} Play ${campo}: ${c}/${lim}`);
}

const redes = readFileSync(join(textos, 'redes-sociais.md'), 'utf8').replace(/\r\n/g, '\n');
for (const m of redes.matchAll(/<!-- bio:([\w-]+):(\d+) -->\n([\s\S]*?)\n<!-- \/bio -->/g)) {
  const c = conta(m[3]);
  const lim = +m[2];
  if (c > lim) falhas++;
  console.log(`${c > lim ? 'ERRO' : 'OK  '} ${m[1]}: ${c}/${lim}`);
}
process.exit(falhas ? 1 : 0);
