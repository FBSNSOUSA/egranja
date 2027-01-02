import { deflateSync } from 'zlib';
import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { Api } from '../support/api';

/** PNG sintetico (ruido) para a IA de campo: valido, sem depender de arquivo externo. */
function pngSintetico(w = 320, h = 240): Buffer {
  const crcTable = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
  const crc = (b: Buffer) => { let c = 0xffffffff; for (const x of b) c = crcTable[(c ^ x) & 0xff] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const chunk = (t: string, d: Buffer) => { const l = Buffer.alloc(4); l.writeUInt32BE(d.length); const td = Buffer.concat([Buffer.from(t), d]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([l, td, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2;
  const raw = Buffer.alloc((w * 3 + 1) * h);
  let seed = 7;
  for (let y = 0; y < h; y++) {
    raw[y * (w * 3 + 1)] = 0;
    for (let x = 0; x < w * 3; x++) { seed = (seed * 1103515245 + 12345) & 0x7fffffff; raw[y * (w * 3 + 1) + 1 + x] = 120 + (seed % 90) + (y > h / 2 ? 20 : 0); }
  }
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}

/** WAV sintetico: tom de 440 Hz + ruido, 8 kHz mono, `seg` segundos. */
function wavSintetico(seg = 5): Buffer {
  const sr = 8000; const n = sr * seg; const data = Buffer.alloc(n * 2);
  for (let i = 0; i < n; i++) data.writeInt16LE(Math.round(8000 * Math.sin((2 * Math.PI * 440 * i) / sr) + (Math.random() - 0.5) * 2000), i * 2);
  const h = Buffer.alloc(44);
  h.write('RIFF', 0); h.writeUInt32LE(36 + data.length, 4); h.write('WAVEfmt ', 8); h.writeUInt32LE(16, 16); h.writeUInt16LE(1, 20); h.writeUInt16LE(1, 22);
  h.writeUInt32LE(sr, 24); h.writeUInt32LE(sr * 2, 28); h.writeUInt16LE(2, 32); h.writeUInt16LE(16, 34); h.write('data', 36); h.writeUInt32LE(data.length, 40);
  return Buffer.concat([h, data]);
}

test.describe('IA com o provedor mock', () => {
  test('assistente: pergunta sobre o lote e recebe resposta do registro de provedores', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/ia/assistente', /Selecione um lote|Assistente do lote/); // D141: com 1 lote ativo ele já vem escolhido
    await app.escolher('Lote', /Avi[aá]rio 1/);
    const pergunta = 'Como está a conversão alimentar do meu lote?';
    const caixa = app.page.locator('textarea').first();
    await caixa.dispatchEvent('click'); await caixa.focus();
    await app.page.keyboard.type(pergunta, { delay: 8 });
    await app.foto('assistente-pergunta');
    await app.tocar(/Enviar/, { esperar: 4000 });
    await app.ver(pergunta);
    await app.foto('assistente-resposta');
    // a resposta nao pode ser um erro generico
    await app.naoVer(/Erro ao|Algo deu errado/);
  });

  test('análise com IA: explicar o lote (predição de peso, anomalias)', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/ia/analise', /Selecione um lote/);
    await app.escolher('Lote', /Avi[aá]rio 1/);
    await app.page.waitForTimeout(3500);
    await app.foto('analise-lote');
    if (await app.temControle(/Explicar/)) {
      await app.tocar(/Explicar/, { esperar: 4000 });
      await app.foto('analise-explicacao');
    }
  });

  test('administração de provedores: cadastrar, testar o mock, ordem e uso', async ({ entrar, seed }) => {
    const { app, api } = await entrar('admin');
    await app.abrir('/admin/ia', /Provedores/);
    await app.ver(/Mock \(desenvolvimento\)/);
    await app.foto('admin-ia-provedores');
    await app.tocar('Testar conexão', { esperar: 3500 });
    await app.foto('admin-ia-testar-mock');

    await app.tocar('Adicionar provedor', { esperar: 1500 });
    await app.foto('admin-ia-form');
    const nome = `Mock E2E ${Date.now() % 100000}`;
    await app.digitar('Nome', nome);
    await app.escolher('Tipo', /Mock/).catch(() => {});
    await app.digitar('Modelo', 'mock-e2e');
    await app.tocar(/^Salvar/, { esperar: 2500 });
    await app.foto('admin-ia-cadastrado');
    const provs = (await api.get('/admin/ai/provedores')).data as any[];
    expect(provs.map((p) => p.nome)).toContain(nome);

    await app.tocar(/Ordem de uso/, { esperar: 1500 });
    await app.foto('admin-ia-ordem');
    await app.tocar(/Uso e custo/, { esperar: 1500 });
    await app.foto('admin-ia-uso');
    await app.tocar(/Auditoria/, { esperar: 1500 });
    await app.foto('admin-ia-auditoria');

    // limite diario por usuario
    await app.tocar(/Provedores/, { esperar: 800 });
    await app.digitar('Limite de consultas', '50');
    await app.tocar('Salvar limite', { esperar: 2000 });

    // limpeza: remove o provedor criado pelo teste
    const meu = provs.find((p) => p.nome === nome);
    if (meu) await api.del(`/admin/ai/provedores/${meu.id}`);
  });

  test('produtor não administra provedores de IA', async ({ entrar }) => {
    const { api } = await entrar('produtorA');
    expect((await api.get('/admin/ai/provedores')).status).toBeGreaterThanOrEqual(403);
  });
});

test.describe('IA de campo (Beta)', () => {
  test.describe.configure({ mode: 'serial' });
  test('ligar a IA de campo na granja, enviar foto da cama e ver o resultado estimado', async ({ page, entrar, seed }) => {
    const { app, api } = await entrar('produtorA');
    await app.abrir(`/granjas/${seed.granjaA.id}/ia-campo`, /Cama|cama/);
    await app.foto('ia-campo-config');
    // liga tudo pela API se a tela ainda estiver desligada (a tela e conferida acima)
    await api.put(`/granjas/${seed.granjaA.id}/ia-campo/config`, { cama_habilitada: true, peso_habilitada: true, som_habilitada: true });
    await app.abrir(`/lotes/${seed.loteAtivoA.id}/ia-campo`, /Foto|foto|cama/i);
    await app.foto('ia-campo-lote');
    await app.abrir(`/lotes/${seed.loteAtivoA.id}/ia-campo/foto`, /Foto da cama/);
    await app.tocar(/^1$/);
    const chooserP = page.waitForEvent('filechooser', { timeout: 40_000 });
    await app.tocar(/Tirar foto|Galeria/, { esperar: 1200 });
    // primeiro uso: consentimento de audio e imagem (LGPD)
    if (await app.temControle('Aceito')) { await app.foto('ia-campo-consentimento'); await app.tocar('Aceito', { esperar: 800 }); }
    const chooser = await chooserP;
    await chooser.setFiles({ name: 'cama.png', mimeType: 'image/png', buffer: pngSintetico() });
    await page.waitForTimeout(1500);
    await app.foto('ia-campo-foto-escolhida');
    await app.tocar('Enviar para análise', { esperar: 6000 });
    await app.foto('ia-campo-foto-enviada');
    await expect.poll(async () => ((await api.get(`/lotes/${seed.loteAtivoA.id}/ia-campo/capturas`)).data as any[]).length, { timeout: 60_000 }).toBeGreaterThan(0);
    const caps = (await api.get(`/lotes/${seed.loteAtivoA.id}/ia-campo/capturas`)).data as any[];
    expect(JSON.stringify(caps)).toMatch(/estimado|Beta|cama/i);
  });

  test('áudio de exemplo é enviado, analisado e vira índice de som (Beta)', async ({ entrar, seed }) => {
    const { api } = await entrar('produtorA');
    await api.put(`/granjas/${seed.granjaA.id}/ia-campo/config`, { som_habilitada: true });
    await api.put('/privacidade/consentimentos/audio_imagem', { concedido: true });
    const base = process.env.BASE_URL || 'http://localhost:18000';
    const form = new FormData();
    form.append('contexto', 'ia_campo');
    form.append('lote_id', seed.loteAtivoA.id);
    form.append('file', new Blob([new Uint8Array(wavSintetico(6))], { type: 'audio/wav' }), 'galpao.wav');
    const up = await fetch(`${base}/api/v1/upload`, { method: 'POST', headers: { authorization: `Bearer ${api.sessao!.access_token}` }, body: form });
    expect(up.status, await up.clone().text()).toBeLessThan(300);
    const midia = ((await up.json()) as any).data;
    const cap = await api.post(`/lotes/${seed.loteAtivoA.id}/ia-campo/capturas`, { id: crypto.randomUUID(), midia_id: midia.id, tipo: 'som', metadados: { ventilacao: 'normal' } });
    expect(cap.status, JSON.stringify(cap.body)).toBeLessThan(300);
    await expect.poll(async () => {
      const g = await api.get(`/lotes/${seed.loteAtivoA.id}/ia-campo/capturas/${cap.data.id}`);
      return g.data.status;
    }, { timeout: 90_000 }).toMatch(/processada|rejeitada|erro/);
    const g = (await api.get(`/lotes/${seed.loteAtivoA.id}/ia-campo/capturas/${cap.data.id}`)).data;
    expect(JSON.stringify(g)).toMatch(/Beta/);
  });

  test('tela de gravação de som (Beta) com microfone de teste', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir(`/lotes/${seed.loteAtivoA.id}/ia-campo/audio`, /Som do galpão/);
    for (const c of [/Estou parado/, /Ninguém está falando/, /Ventilação no estado normal/, /Sem máquina ligada/]) await app.tocar(c, { esperar: 200 });
    await app.foto('ia-campo-audio-checklist');
    await app.tocar('Gravar', { esperar: 2500 });
    await app.foto('ia-campo-audio-gravando');
  });

  test('rotulagem por técnico e veterinário', async ({ entrar, seed }) => {
    for (const perfil of ['tecnico', 'veterinaria'] as const) {
      const { app } = await entrar(perfil);
      await app.abrir(`/lotes/${seed.loteAtivoA.id}/ia-campo/rotulagem`, /Rotul|captura/i);
      await app.foto(`rotulagem-${perfil}`);
    }
  });
});
