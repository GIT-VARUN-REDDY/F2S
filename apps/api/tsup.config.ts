import { defineConfig } from 'tsup';

export default defineConfig({
  entry: ['src/index.ts', 'src/serverless.ts'],
  format: ['esm'],
  target: 'node20',
  platform: 'node',
  sourcemap: false,
  minify: true,
  clean: true,
  // The shared workspace package ships TypeScript source, so it must be bundled.
  noExternal: ['@f2s/shared'],
});
