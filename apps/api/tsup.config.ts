import { defineConfig } from 'tsup';

export default defineConfig({
  entry: ['src/index.ts', 'src/serverless.ts'],
  format: ['esm'],
  target: 'node20',
  platform: 'node',
  sourcemap: true,
  clean: true,
  // The shared workspace package ships TypeScript source, so it must be bundled.
  noExternal: ['@twyne/shared'],
});
