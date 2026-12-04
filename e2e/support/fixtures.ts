import { test as base, expect } from '@playwright/test';
import { App } from './app';
import { Api, dadosDoSeed, Perfil } from './api';

type Seed = Awaited<ReturnType<typeof dadosDoSeed>>;

/** Fixtures: `entrar(perfil)` devolve app+api ja autenticados; `seed` traz os ids do cenario. */
export const test = base.extend<{
  entrar: (p: Perfil) => Promise<{ app: App; api: Api }>;
  seed: Seed;
}>({
  entrar: async ({ page }, use, info) => {
    await use((p) => App.como(page, info, p));
  },
  seed: async ({}, use) => {
    await use(await dadosDoSeed());
  },
});

export { expect };
