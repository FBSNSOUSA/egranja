import { defineConfig } from '@playwright/test';

// Testes de uso humano do eGranja: Playwright sobre o Flutter web buildado com
// --dart-define=E2E=true (semantica ligada, animacoes desligadas).
// BASE_URL: o app (padrao http://localhost:18000, a rede do container do flutter-web).
export default defineConfig({
  testDir: './tests',
  timeout: 120_000,
  expect: { timeout: 15_000 },
  fullyParallel: false,
  workers: Number(process.env.E2E_WORKERS || 2),
  retries: process.env.CI ? 1 : 0,
  reporter: [
    ['list'],
    ['html', { outputFolder: 'playwright-report', open: 'never' }],
  ],
  outputDir: 'test-results',
  use: {
    baseURL: process.env.BASE_URL || 'http://localhost:18000',
    // O container tem locale "en-US@posix", que o motor do Flutter rejeita.
    locale: 'pt-BR',
    timezoneId: 'America/Sao_Paulo',
    viewport: { width: 1280, height: 900 },
    screenshot: 'only-on-failure',
    trace: 'retain-on-failure',
    acceptDownloads: true,
    permissions: ['clipboard-read', 'clipboard-write', 'microphone', 'camera'],
    // microfone e camera de mentira: o Chromium gera audio/video de teste
    launchOptions: { args: ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'] },
  },
  projects: [{ name: 'chromium', use: { browserName: 'chromium' } }],
});
