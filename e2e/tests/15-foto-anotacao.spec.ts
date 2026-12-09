import { deflateSync } from 'node:zlib';
import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { API, montarLote, novoProdutor } from '../support/api';

// Foto de anotação (D101) com o provedor mock (1º em todas as capacidades em
// desenvolvimento). O servidor reencoda a foto (tira EXIF/GPS), então o mock
// escolhe a leitura pela LARGURA da imagem: 11 px = mortalidade, 12 px =
// ração, 13 px = ilegível; outra largura = folha de pesagem com 8 pesos.

const LARGURA: Record<string, number> = { mortalidade: 11, racao: 12, ilegivel: 13 };

/** PNG válido (cinza); a largura escolhe a leitura simulada. */
function pngAnotacao(chave = '', h = 48): Buffer {
  const w = LARGURA[chave] ?? 64;
  const crcTable = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
  const crc = (b: Buffer) => { let c = 0xffffffff; for (const x of b) c = crcTable[(c ^ x) & 0xff] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const chunk = (t: string, d: Buffer) => { const l = Buffer.alloc(4); l.writeUInt32BE(d.length); const td = Buffer.concat([Buffer.from(t), d]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([l, td, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 0;
  const raw = Buffer.alloc((w + 1) * h, 200);
  for (let y = 0; y < h; y++) raw[y * (w + 1)] = 0;
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0)),
  ]);
}

async function lerFoto(token: string, loteId: string, img: Buffer, nome = 'anotacao.png', tipo = 'image/png') {
  const form = new FormData();
  form.append('imagem', new Blob([new Uint8Array(img)], { type: tipo }), nome);
  const r = await fetch(`${API}/lotes/${loteId}/foto-anotacao/propostas`, { method: 'POST', headers: { authorization: `Bearer ${token}` }, body: form });
  const t = await r.text();
  let j: any; try { j = JSON.parse(t); } catch { j = t; }
  return { status: r.status, body: j, data: j?.data };
}

test.describe('Foto de anotação (mock)', () => {
  test('API: consentimento, imagem inválida e leitura por tipo sem gravar nada', async () => {
    const { api } = await novoProdutor('foto-api');
    const { lote } = await montarLote(api, { dias: 14 });
    const token = api.sessao!.access_token;

    // Sem consentimento: 428 com os que faltam.
    let r = await lerFoto(token, lote.id, pngAnotacao());
    expect(r.status, JSON.stringify(r.body)).toBe(428);
    expect(r.body.error.code).toBe('CONSENTIMENTO_NECESSARIO');

    await api.put('/privacidade/consentimentos/audio_imagem', { concedido: true });
    await api.put('/privacidade/consentimentos/ia_externa', { concedido: true });

    // Arquivo que não é foto: 422 (o tipo é conferido pelo conteúdo).
    r = await lerFoto(token, lote.id, Buffer.from('isto nao e uma foto'), 'falsa.png');
    expect(r.status).toBe(422);

    r = await lerFoto(token, lote.id, pngAnotacao('mortalidade'));
    expect(r.status, JSON.stringify(r.body)).toBe(200);
    expect(r.data.tipo).toBe('mortalidade');
    expect(r.data.mortalidades).toHaveLength(2);
    expect(r.data.mortalidades[0].causa).toBe('Ascite');
    expect(r.data.aviso).toMatch(/Nada foi gravado/);

    r = await lerFoto(token, lote.id, pngAnotacao('racao'));
    expect(r.data.tipo).toBe('recebimento_racao');
    expect(r.data.recebimentos[0].tipo_racao_nome).toBe('Inicial');

    r = await lerFoto(token, lote.id, pngAnotacao('ilegivel'));
    expect(r.data.legivel).toBe(false);

    expect(((await api.get(`/lotes/${lote.id}/mortalidades`)).data as any[]).length).toBe(0);
  });

  test('tela: escolher a foto, conferir os pesos e salvar a pesagem', async ({ page }, info) => {
    const { api } = await novoProdutor('foto-tela');
    const { lote } = await montarLote(api, { dias: 21 });
    const app = await App.comSessao(page, info, api);
    await app.abrir(`/lotes/${lote.id}/foto-anotacao`, /Foto da anotação/);
    await app.foto('foto-anotacao-inicio');

    const chooserP = page.waitForEvent('filechooser', { timeout: 30_000 });
    await app.tocar(/Escolher arquivo/, { esperar: 800 });
    // primeiro uso: consentimento de imagem e IA externa (LGPD)
    if (await app.temControle('Aceito')) { await app.foto('foto-anotacao-consentimento'); await app.tocar('Aceito', { esperar: 800 }); }
    const chooser = await chooserP;
    await chooser.setFiles({ name: 'folha.png', mimeType: 'image/png', buffer: pngAnotacao() });

    await app.ver(/Peso de cada ave/, 40_000);
    await app.ver(/Nada foi gravado ainda/);
    await app.foto('foto-anotacao-conferir');
    expect(((await api.get(`/lotes/${lote.id}/pesagens`)).data as any[]).length, 'nada gravado antes de confirmar').toBe(0);

    await app.tocar('Confirmar e salvar', { esperar: 2500 });
    await expect.poll(async () => ((await api.get(`/lotes/${lote.id}/pesagens`)).data as any[]).length, { timeout: 60_000 }).toBe(1);
    const p = ((await api.get(`/lotes/${lote.id}/pesagens`)).data as any[])[0];
    expect(p.quantidade_total).toBe(8);
    await app.foto('foto-anotacao-salva');
  });
});
