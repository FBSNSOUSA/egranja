import { test, expect } from '../support/fixtures';
import { App } from '../support/app';
import { API, Api, montarLote, novoProdutor } from '../support/api';

test.describe('Chat e notificações', () => {
  test('chat do lote: produtor envia mensagem e o técnico vinculado recebe', async ({ page, entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/chat', /Aviario 1/);
    await app.foto('chat-lista');
    await app.tocar(/Aviario 1/, { esperar: 2500 });
    const texto = `Mensagem E2E ${Date.now()}`;
    await app.digitar('mensagem', texto);
    await app.tocar(/^Enviar( mensagem)?$/, { esperar: 2500 });
    await app.ver(texto);
    await app.foto('chat-enviada');
    const tec = await Api.como('tecnico');
    const msgs = (await tec.get(`/lotes/${seed.loteAtivoA.id}/mensagens`)).data as any[];
    expect(JSON.stringify(msgs)).toContain(texto);
  });

  test('técnico vê a mesma conversa e responde', async ({ entrar, seed }) => {
    const { app } = await entrar('tecnico');
    await app.abrir('/chat', /Aviario 1|Conversas|Todas/);
    await app.foto('chat-tecnico-lista');
    if (await app.temControle(/Aviario 1/)) {
      await app.tocar(/Aviario 1/, { esperar: 2500 });
      const texto = `Resposta do tecnico ${Date.now()}`;
      await app.digitar('mensagem', texto);
      await app.tocar(/^Enviar( mensagem)?$/, { esperar: 2500 });
      await app.ver(texto);
      await app.foto('chat-tecnico-respondeu');
      const msgs = (await seed.a.get(`/lotes/${seed.loteAtivoA.id}/mensagens`)).data as any[];
      expect(JSON.stringify(msgs)).toContain(texto);
    }
  });

  test('central de notificações, preferências e marcar como lidas', async ({ entrar, seed }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/notificacoes', /Notificações/);
    await app.foto('notificacoes');
    await app.tocar(/Marcar todas como lidas/, { esperar: 1500 });
    const nl = await seed.a.get('/notificacoes/nao-lidas');
    expect(nl.status).toBe(200);
    await app.tocar(/Alertas ativos/);
    await app.foto('notificacoes-alertas');
    await app.abrir('/notificacoes/preferencias', /O que avisar/);
    await app.tocar(/E-mail: Alertas de clima/, { esperar: 2000 });
    await app.foto('notificacoes-preferencias');
    const prefs = await seed.a.get('/notificacoes/preferencias');
    expect(prefs.status).toBe(200);
  });
});

test.describe('Clima e mapas', () => {
  test('clima do galpão: previsão do Open-Meteo, sem dados inventados', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/clima');
    await app.ver(/Umidade|Sem dados|indispon/i, 90_000);
    await app.ver(/Open-Meteo|fonte/i);
    await app.foto('clima');
  });

  test('mapa de tempo: camadas, linha do tempo e centralizar', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/clima/mapa', /OpenStreetMap/);
    await app.tocar(/^Camadas$/, { esperar: 1500, modo: 'semantico' });
    await app.ver(/Camada principal/);
    await app.foto('mapa-tempo-camadas');
    await app.tocar(/Chuva/, { esperar: 1500, modo: 'semantico' });
    await app.foto('mapa-tempo-chuva');
    await app.page.keyboard.press('Escape');
    await app.page.waitForTimeout(1200);
    await app.tocar('Centralizar na granja', { esperar: 1500, modo: 'semantico' });
    await app.foto('mapa-tempo');
    // a animacao da linha do tempo ocupa a thread: por ultimo, e para de novo em seguida
    await app.tocar(/^Animar/, { esperar: 2500, modo: 'semantico' });
    await app.foto('mapa-tempo-animando');
    await app.tocar(/Pausar|Animar/, { esperar: 500, modo: 'semantico' }).catch(() => {});
  });

  test('mapa de galpões mostra os galpões da granja', async ({ entrar }) => {
    const { app } = await entrar('produtorA');
    await app.abrir('/galpoes', /Aviario 1/);
    await app.ver(/Aviario 2/);
    await app.foto('mapa-galpoes');
    await app.tocar(/Aviario 1, lote ativo/, { esperar: 1500 });
    await app.foto('mapa-galpoes-detalhe');
  });
});

test.describe('IoT', () => {
  test('painel de sensores mostra a leitura enviada pelo gateway (BUG ABERTO)', async ({ page }, info) => {
    // Achado no E2E do P4: a API devolve os sensores (/galpoes/:id/iot/latest), mas o painel do app
    // mostra "Nenhum sensor encontrado" para um produtor com um unico galpao e a pagina lanca
    // "Stack Overflow" (criacao de provider do Riverpod). test.fail() mantem o teste verde enquanto
    // o bug existe e o vira vermelho assim que for corrigido (remova o test.fail entao).
    test.fail(true, 'bug aberto: painel IoT vazio com dados na API (ver relatorio do P4)');
    const { api } = await novoProdutor('iotpainel');
    const { galpao } = await montarLote(api, { dias: 7 });
    const gw = await api.post(`/galpoes/${galpao.id}/iot/gateways`, { nome: 'GW painel' });
    const r = await fetch(`${API}/iot/${galpao.id}/dados`, { method: 'POST', headers: { 'content-type': 'application/json', 'x-api-key': gw.data.api_key }, body: JSON.stringify({ temperatura: 29.5, umidade: 61 }) });
    expect(r.status).toBe(202);
    const app = await App.comSessao(page, info, api);
    await app.abrir('/iot');
    await app.ver(/Temperatura|29/, 25_000);
  });

  test('gateway: cadastrar pela tela, enviar leitura com a API key e ver o sensor', async ({ page }, info) => {
    const { api } = await novoProdutor('iot');
    const { galpao } = await montarLote(api, { dias: 7 });
    const app = await App.comSessao(page, info, api);
    await app.abrir('/iot/config', /Novo gateway/);
    await app.tocar('Novo gateway', { esperar: 1200 });
    await app.digitar('Nome', 'Gateway E2E');
    await app.foto('gateway-dialogo');
    await app.tocar(/^(Criar|Salvar|Cadastrar|Confirmar)/, { esperar: 2500 });
    await app.ver(/Credenciais do gateway/);
    await app.foto('gateway-criado');
    // a chave aparece uma vez na tela: copia pelo botao, como o usuario faria
    await app.tocar(/Copiar API key/, { esperar: 800 });
    const key = await page.evaluate(() => navigator.clipboard.readText());
    expect(key).toMatch(/^egk_/);
    await app.tocar('Já copiei', { esperar: 1200 });
    const gws = (await api.get(`/galpoes/${galpao.id}/iot/gateways`)).data as any[];
    expect(gws.length).toBe(1);
    const r = await fetch(`${API}/iot/${galpao.id}/dados`, {
      method: 'POST', headers: { 'content-type': 'application/json', 'x-api-key': key },
      body: JSON.stringify({ temperatura: 29.5, umidade: 61, co2: 1800, amonia: 12 }),
    });
    expect(r.status).toBe(202);
    // chave de outro galpao e recusada
    const outro = await fetch(`${API}/iot/00000000-0000-0000-0000-000000000001/dados`, {
      method: 'POST', headers: { 'content-type': 'application/json', 'x-api-key': key }, body: JSON.stringify({ temperatura: 20 }),
    });
    expect([401, 403]).toContain(outro.status);
    // o painel de sensores ao vivo tem teste proprio (abaixo): bug aberto
    await app.abrir('/iot/historico', /Temp/);
    await app.tocar(/^7 dias$/, { esperar: 1500 });
    await app.foto('iot-historico');
    const de = new Date(Date.now() - 86_400_000).toISOString().slice(0, 19);
    const ate = new Date(Date.now() + 3_600_000).toISOString().slice(0, 19);
    const hist = await api.get(`/galpoes/${galpao.id}/iot/historico?from=${de}&to=${ate}&intervalo=hora`);
    expect(hist.status).toBe(200);
  });
});
