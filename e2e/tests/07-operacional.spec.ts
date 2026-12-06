import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { montarLote, novoProdutor } from '../support/api';

/** Chave de acesso de NF-e com digito verificador (modulo 11). */
function chaveNFe(prefixo43 = '4226111234567800019555001000001234100000123'): string {
  let soma = 0; let peso = 2;
  for (let i = 42; i >= 0; i--) { soma += Number(prefixo43[i]) * peso; peso = peso === 9 ? 2 : peso + 1; }
  const r = soma % 11;
  const dv = r < 2 ? 0 : 11 - r;
  return `${prefixo43}${dv}`;
}

function xmlNFe(chave: string): string {
  return `<?xml version="1.0" encoding="UTF-8"?><nfeProc versao="4.00" xmlns="http://www.portalfiscal.inf.br/nfe"><NFe><infNFe Id="NFe${chave}" versao="4.00">
<ide><nNF>1234</nNF><serie>1</serie><dhEmi>2026-11-20T10:30:00-03:00</dhEmi></ide>
<emit><CNPJ>12345678000195</CNPJ><xNome>Racoes Boa Safra Ltda</xNome></emit>
<det nItem="1"><prod><cProd>R1</cProd><xProd>Racao inicial</xProd><uCom>KG</uCom><qCom>5000.0000</qCom><vUnCom>2.1000</vUnCom><vProd>10500.00</vProd></prod></det>
<total><ICMSTot><vNF>10500.00</vNF></ICMSTot></total>
<transp><vol><pesoL>5000.000</pesoL><pesoB>5100.000</pesoB></vol></transp>
</infNFe></NFe><protNFe/></nfeProc>`;
}

test.describe('Operacional (produtor novo, lote próprio)', () => {
  test('cloro e higienização da caixa d\'água', async ({ page }, info) => {
    const { api } = await novoProdutor('cloro');
    const { galpao } = await montarLote(api, { dias: 9 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/agua', /Selecione um galp|Faixa-alvo/);
    await app.escolher('Galpão', /Aviario E2E/);
    await app.ver(/Faixa-alvo/);
    await app.foto('agua-inicial');
    await app.tocar(/^Caixa$/);
    await app.digitar('Cloro medido', '2,0');
    await app.tocar('Registrar medição', { esperar: 3000 });
    await app.foto('cloro-dentro-da-faixa');
    await app.digitar('Cloro medido', '6,5');
    await app.tocar('Registrar medição', { esperar: 3000 });
    await app.foto('cloro-fora-da-faixa');
    await expect.poll(async () => {
      const r = await api.get(`/galpoes/${galpao.id}/agua/resumo`);
      return JSON.stringify(r.body);
    }, { timeout: 30_000 }).toMatch(/6\.5|6,5/);
    await app.tocar(/Higienização da caixa/, { esperar: 800 }).catch(() => {});
    await app.foto('agua-higienizacao');
  });

  test('pragas e roedores: cadastrar ponto e inspecionar', async ({ page }, info) => {
    const { api } = await novoProdutor('pragas');
    const { galpao } = await montarLote(api, { dias: 9 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/pragas', /Selecione um galp|Novo ponto/);
    await app.escolher('Galpão', /Aviario E2E/);
    await app.ver(/Novo ponto/);
    await app.tocar(/^Novo ponto$/, { esperar: 1200 });
    await app.foto('pragas-novo-ponto');
    await app.digitar('Código', 'ISCA-01');
    await app.digitar('Posição', 'Porta norte, lado esquerdo');
    await app.tocar(/^Salvar$/, { esperar: 3000 });
    await app.foto('pragas-ponto-criado');
    const pontos = (await api.get(`/galpoes/${galpao.id}/pragas/pontos`)).data as any[];
    expect(pontos.length).toBe(1);
  });

  test('tarefas da equipe: criar e concluir', async ({ page }, info) => {
    const { api } = await novoProdutor('tarefas');
    const { granja } = await montarLote(api, { dias: 4 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/tarefas', /Nova/);
    await app.tocar(/^Equipe$/, { esperar: 800 });
    await app.tocar(/^Nova$/, { esperar: 1200 });
    await app.digitar('Título', 'Lavar bebedouros E2E').catch(async () => app.digitar('Titulo', 'Lavar bebedouros E2E'));
    await app.foto('tarefa-nova');
    await app.tocar(/^(Salvar|Criar)/, { esperar: 3000 });
    const t = (await api.get(`/granjas/${granja.id}/tarefas`)).data as any[];
    expect(t.length).toBe(1);
    await app.foto('tarefa-criada');
    const c = await api.post(`/tarefas/${t[0].id}/concluir`);
    expect(c.status).toBeLessThan(300);
  });

  test('simulador de resultado do lote: premissas mudam o resultado', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/operacional/simulador', /Premissas|Simulação|Simula/i);
    await app.foto('simulador-inicial');
    const antes = await app.conteudo();
    await app.digitar('Peso final', '3200');
    await app.digitar('Conversão alimentar', '1,70');
    await app.tocar('Simular', { esperar: 3500 });
    await app.foto('simulador-resultado');
    expect(await app.conteudo()).not.toEqual(antes);
    const r = await seed.a.post(`/lotes/${seed.loteAtivoA.id}/simulacao`, { peso_final_g: 3200, ca: 1.7 });
    expect([200, 201, 422]).toContain(r.status);
  });

  test('romaneio de apanha alimenta o fechamento', async ({ page }, info) => {
    const { api } = await novoProdutor('romaneio');
    const { lote } = await montarLote(api, { dias: 40 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/romaneio', /Romaneios do lote/);
    await app.digitar('Veículo', 'ABC1D23');
    await app.digitar('Aves carregadas', '9000');
    await app.digitar('Peso bruto', '28000');
    await app.digitar('Peso líquido entregue', '25600,5');
    await app.digitar('Mortas na chegada', '12');
    await app.digitar('Condenadas', '8');
    await app.foto('romaneio-preenchido');
    await app.tocar('Salvar romaneio', { esperar: 3500 });
    await app.foto('romaneio-salvo');
    const resumo = await api.get(`/lotes/${lote.id}/romaneios/resumo`);
    expect(resumo.status).toBe(200);
    expect(JSON.stringify(resumo.body)).toMatch(/9000|8980|25600/);
  });

  test('NF-e: importar XML de exemplo e criar rascunho pela chave', async ({ page }, info) => {
    const { api } = await novoProdutor('nfe');
    const { granja } = await montarLote(api, { dias: 12 });
    const app = await App.comSessao(page, info, api);
    const chave = chaveNFe();
    await app.abrir('/operacional/notas', /Importar arquivo XML|Selecione/);
    await app.page.waitForTimeout(3000);
    const [chooser] = await Promise.all([
      page.waitForEvent('filechooser', { timeout: 15_000 }),
      app.tocar('Importar arquivo XML', { esperar: 300 }),
    ]);
    await chooser.setFiles({ name: 'nfe.xml', mimeType: 'text/xml', buffer: Buffer.from(xmlNFe(chave)) });
    await page.waitForTimeout(3000);
    await app.foto('nfe-xml-importado');
    await app.ver(/Revisar nota/);
    await app.ver(/Boa Safra/);
    await app.tocar(/Confirmar nota/, { esperar: 3500 });
    await app.ver(/Chave de acesso/);
    const notas = (await api.get(`/granjas/${granja.id}/notas`)).data as any[];
    expect(notas.length).toBe(1);

    const chave2 = chaveNFe('4226111234567800019555001000009999100000123');
    await app.digitar('Chave de acesso', chave2);
    await app.tocar('Criar rascunho pela chave', { esperar: 3000 });
    await app.ver(/Revisar nota/);
    await app.foto('nfe-rascunho-pela-chave');
    await app.tocar(/Confirmar nota/, { esperar: 3500 });
    await app.ver(/Chave de acesso/);
    expect(((await api.get(`/granjas/${granja.id}/notas`)).data as any[]).length).toBe(2);

    // chave com digito errado e recusada
    await app.digitar('Chave de acesso', chave2.slice(0, 43) + ((Number(chave2[43]) + 1) % 10));
    await app.tocar('Criar rascunho pela chave', { esperar: 2500 });
    await app.foto('nfe-chave-invalida');
    expect(((await api.get(`/granjas/${granja.id}/notas`)).data as any[]).length).toBe(2);
  });

  test('ciclo do galpão e vazio sanitário (galpão do lote finalizado do seed)', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/operacional/ciclo', /Selecione um galp|Saída do lote/);
    await app.escolher('Galpão', /Avi[aá]rio 2/);
    await app.page.waitForTimeout(2000);
    await app.foto('ciclo-aviario-2');
    await app.ver(/Vazio sanitário/);
    if (await app.temControle(/Registrar limpeza/)) {
      await app.tocar(/Registrar limpeza/, { esperar: 2500 });
      await app.foto('ciclo-limpeza-registrada');
    }
  });

  test('auditoria sanitária em PDF', async ({ page, entrar, seed }) => {
    const { app, api } = await entrar('produtorA');
    await app.abrir('/operacional/auditoria', /Da granja inteira/);
    await app.foto('auditoria');
    const [download] = await Promise.all([
      page.waitForEvent('download', { timeout: 30_000 }).catch(() => null),
      app.tocar('Gerar PDF da granja', { esperar: 4000 }),
    ]);
    await app.foto('auditoria-gerada');
    if (download) {
      const p = await download.path();
      expect(p).toBeTruthy();
    }
    const r = await api.raw('GET', `/granjas/${seed.granjaA.id}/auditoria-sanitaria.pdf`);
    expect(r.status).toBe(200);
    const buf = Buffer.from(await r.arrayBuffer());
    expect(buf.subarray(0, 4).toString()).toBe('%PDF');
  });

  test('linha do tempo do lote e equipe', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/operacional/linha-do-tempo', /Alojamento/);
    await app.tocar(/^Pesagens$/);
    await app.foto('linha-do-tempo');
    await app.abrir('/operacional/equipe', /Adicionar/);
    await app.foto('equipe');
  });

  test('registro por voz (mock): texto vira proposta e só grava depois de confirmar', async ({ page }, info) => {
    const { api } = await novoProdutor('voz');
    const { lote } = await montarLote(api, { dias: 14 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/operacional/voz', /Fale algo como/);
    const caixa = page.locator('textarea').first();
    await caixa.dispatchEvent('click'); await caixa.focus();
    await page.keyboard.type('Hoje morreram doze aves e consumiram 340 quilos de ração', { delay: 8 });
    await app.foto('voz-texto');
    await app.tocar('Interpretar texto', { esperar: 3500 });
    await app.foto('voz-consentimento-ou-proposta');
    // consentimento de voz (LGPD), se ainda nao dado
    if (await app.temControle(/Aceitar|Concordo/)) await app.tocar(/Aceitar|Concordo/, { esperar: 4000 });
    await app.foto('voz-proposta');
    // nada gravado antes da confirmacao
    expect(((await api.get(`/lotes/${lote.id}/mortalidades`)).data as any[]).length).toBe(0);
  });
});
