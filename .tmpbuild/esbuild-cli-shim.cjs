'use strict';
/* Preloaded with --require: makes every esbuild import (CJS and ESM) use the CLI bridge. */
const path = require('path');
const Module = require('module');
const { registerHooks } = require('node:module');
const { pathToFileURL } = require('node:url');

const api = require('./esbuild-api.cjs');
const esmUrl = pathToFileURL(path.join(__dirname, 'esbuild-esm.mjs')).href;

/* Vite's Windows path normalization shells out to `dir /x` / `net use` over child pipes,
   which this sandbox refuses. Degrade those to no-ops (Vite handles the error path). */
const cp = require('child_process');
for (const name of ['exec', 'execFile']) {
  const orig = cp[name];
  cp[name] = function (cmd, opts, cb) {
    if (typeof opts === 'function') { cb = opts; opts = null; }
    try {
      return orig.apply(cp, arguments);
    } catch (err) {
      if (typeof cb === 'function') process.nextTick(() => cb(err, ''));
      return { kill() {}, on() {}, stderr: null, stdout: null };
    }
  };
}

const isEsbuildPath = (p) => /(^|[\\/])node_modules[\\/]([^\\/]+[\\/])*esbuild[\\/]lib[\\/]main(\.js)?$/i.test(String(p || ''));
const isEsbuildName = (s) => s === 'esbuild' || s === 'esbuild-wasm';

const load = Module._load;
Module._load = function (request, parent, isMain) {
  if (isEsbuildName(request)) return api;
  try {
    if (isEsbuildPath(Module._resolveFilename(request, parent, isMain))) return api;
  } catch {}
  return load.apply(this, arguments);
};

if (process.env.ESBUILD_ESM_HOOK === '1') {
  registerHooks({
    resolve(specifier, context, nextResolve) {
      if (isEsbuildName(specifier)) return { url: esmUrl, shortCircuit: true };
      return nextResolve(specifier, context);
    },
  });
}
