import { Page } from '@playwright/test';

/** Erros que nunca podem aparecer: excecoes Dart, estouro de pilha, null check, 500. */
export const PADRAO_ERRO_FATAL =
  /Stack Overflow|StackOverflow|Maximum call stack|Null check operator|Unhandled Exception|Unhandled error|_TypeError|type '.*' is not a subtype|RangeError|NoSuchMethodError|LateInitializationError|Bad state|FormatException|Exception:|DioException|Another exception was thrown/i;

/** Texto tecnico que o usuario final nao deve ver na tela. */
export const PADRAO_TEXTO_TECNICO =
  /DioException|Exception|Null check|Instance of|StackTrace|stack trace|type '|status code|XMLHttpRequest|ClientException|Failed host lookup|SocketException|NoSuchMethod|_TypeError|RangeError|Bad state|FormatException|\bundefined\b|\bnull\b(?! )|TypeError|Unexpected character|\[object /i;

export interface Coleta {
  consoleErros: string[];
  pageErros: string[];
  http5xx: string[];
  limpar(): void;
  fatais(): string[];
}

/** Liga a captura de console/pageerror/5xx na pagina. */
export function observar(page: Page): Coleta {
  const c: Coleta = {
    consoleErros: [], pageErros: [], http5xx: [],
    limpar() { c.consoleErros = []; c.pageErros = []; c.http5xx = []; },
    fatais() {
      return [
        ...c.pageErros.map((e) => `pageerror: ${e}`),
        ...c.consoleErros.filter((e) => PADRAO_ERRO_FATAL.test(e)).map((e) => `console: ${e}`),
        ...c.http5xx.map((e) => `http: ${e}`),
      ];
    },
  };
  page.on('console', (m) => { if (m.type() === 'error') c.consoleErros.push(m.text().slice(0, 300)); });
  page.on('pageerror', (e) => c.pageErros.push(String(e).slice(0, 300)));
  page.on('response', (r) => { if (r.status() >= 500 && r.url().includes('/api/')) c.http5xx.push(`${r.status()} ${r.request().method()} ${r.url().replace(/^https?:\/\/[^/]+/, '')}`); });
  return c;
}

/** Espera a tela estabilizar (texto igual por 2 leituras e sem "Carregando"). Devolve o texto final. */
export async function esperarEstavel(page: Page, maxMs = 9000): Promise<{ texto: string; carregando: boolean }> {
  const ler = () => page.evaluate(() => (document.querySelector('flt-semantics-host') as HTMLElement | null)?.textContent || '');
  let anterior = '';
  let estaveis = 0;
  const fim = Date.now() + maxMs;
  let texto = '';
  while (Date.now() < fim) {
    await page.waitForTimeout(450);
    texto = await ler();
    const carregando = /Carregando|Aguarde|Sincronizando dados/i.test(texto);
    if (texto === anterior && texto.length > 0 && !carregando) { estaveis++; if (estaveis >= 2) return { texto, carregando: false }; } else estaveis = 0;
    anterior = texto;
  }
  return { texto, carregando: /Carregando|Aguarde|Sincronizando dados/i.test(texto) };
}
