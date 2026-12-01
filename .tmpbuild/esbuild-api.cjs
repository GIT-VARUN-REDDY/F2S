'use strict';
/* Bridge the esbuild JS API to the esbuild CLI binary via temp files, because this
   sandbox refuses child stdio pipes (spawn EPERM) and esbuild's stdin service dies. */
const cp = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const Module = require('module');

const EXE = path.resolve(__dirname, '..', 'node_modules', '@esbuild', 'win32-x64', 'esbuild.exe');
const ROOT = path.join(os.tmpdir(), 'esbuild-cli-' + process.pid);
fs.mkdirSync(ROOT, {recursive: true});
let seq = 0;

const EXT = {ts: 'ts', tsx: 'tsx', js: 'js', jsx: 'jsx', css: 'css', json: 'json', text: 'txt', txt: 'txt', base64: 'txt', dataurl: 'txt', binary: 'bin'};

function run(args, cwd) {
  const r = cp.spawnSync(EXE, args, {encoding: 'utf8', cwd: cwd || process.cwd(), maxBuffer: 1 << 28});
  if (r.error) throw r.error;
  return r;
}

function walk(dir) {
  const out = [];
  for (const name of fs.readdirSync(dir)) {
    const p = path.join(dir, name);
    if (fs.statSync(p).isDirectory()) out.push(...walk(p));
    else out.push(p);
  }
  return out;
}

function commonFlags(o, args) {
  if (o.format) args.push('--format=' + o.format);
  if (o.target) args.push('--target=' + (Array.isArray(o.target) ? o.target.join(',') : o.target));
  if (o.minify) args.push('--minify');
  if (o.keepNames) args.push('--keep-names');
  if (o.charset) args.push('--charset=' + o.charset);
  if (o.legalComments) args.push('--legal-comments=' + o.legalComments);
  if (o.jsx) args.push('--jsx=' + o.jsx);
  if (o.jsxImportSource) args.push('--jsx-import-source=' + o.jsxImportSource);
  if (o.jsxFactory) args.push('--jsx-factory=' + o.jsxFactory);
  if (o.jsxFragment) args.push('--jsx-fragment=' + o.jsxFragment);
  if (o.define) for (const [k, v] of Object.entries(o.define)) args.push('--define:' + k + '=' + v);
  if (o.pure) for (const p of o.pure) args.push('--pure:' + p);
  if (o.loader && typeof o.loader === 'object') for (const [k, v] of Object.entries(o.loader)) args.push('--loader:' + k + '=' + v);
}

function transformSync(input, options) {
  const o = options || {};
  const id = ++seq;
  const loader = o.loader || 'js';
  const ext = EXT[loader] || 'js';
  const inFile = path.join(ROOT, 'in' + id + '.' + ext);
  const outFile = path.join(ROOT, 'out' + id + '.' + (ext === 'css' ? 'css' : ext === 'json' ? 'json' : 'js'));
  fs.writeFileSync(inFile, typeof input === 'string' ? input : Buffer.from(input));
  const args = [inFile, '--outfile=' + outFile, '--log-level=warning'];
  commonFlags(o, args);
  if (o.sourcemap === 'inline') args.push('--sourcemap=inline');
  else if (o.sourcemap && o.sourcemap !== false) args.push('--sourcemap=external');
  let tsconfig;
  if (o.tsconfigRaw && Object.keys(o.tsconfigRaw).length) {
    tsconfig = path.join(ROOT, 'tsconfig' + id + '.json');
    fs.writeFileSync(tsconfig, JSON.stringify(o.tsconfigRaw));
    args.push('--tsconfig=' + tsconfig);
  }
  const r = run(args);
  if (r.status !== 0) {
    const err = new Error((r.stderr || 'esbuild transform failed').trim());
    err.errors = [{text: r.stderr || '', location: null}];
    throw err;
  }
  let code = '';
  try { code = fs.readFileSync(outFile, 'utf8'); } catch {}
  let map = '';
  if (o.sourcemap && o.sourcemap !== 'inline') {
    try { map = fs.readFileSync(outFile + '.map', 'utf8'); fs.unlinkSync(outFile + '.map'); } catch { map = '{"version":3,"sources":[],"names":[],"mappings":""}'; }
  }
  try { fs.unlinkSync(inFile); } catch {}
  try { fs.unlinkSync(outFile); } catch {}
  if (tsconfig) try { fs.unlinkSync(tsconfig); } catch {}
  const warnings = (r.stderr || '').trim() ? [{text: r.stderr.trim()}] : [];
  return {code, map, warnings, mtimeMs: Date.now()};
}

function buildSync(options) {
  const o = options || {};
  const id = ++seq;
  const dir = path.join(ROOT, 'b' + id);
  const wrapped = path.join(dir, 'in');
  fs.mkdirSync(wrapped, {recursive: true});
  const outdir = path.join(dir, 'out');
  fs.mkdirSync(outdir, {recursive: true});
  const args = [];
  if (o.stdin) {
    const ext = EXT[o.stdin.loader] || 'js';
    const f = path.join(wrapped, 'stdin' + id + '.' + ext);
    fs.writeFileSync(f, o.stdin.contents);
    args.push(f);
  } else {
    const eps = o.entryPoints || [];
    const list = Array.isArray(eps) ? eps : Object.values(eps);
    for (const e of list) args.push(typeof e === 'string' ? e : e.in);
  }
  if (o.bundle !== false) args.push('--bundle');
  args.push('--outdir=' + outdir);
  if (o.splitting) args.push('--splitting');
  if (o.platform) args.push('--platform=' + o.platform);
  if (o.mainFields) args.push('--main-fields=' + o.mainFields.join(','));
  if (o.conditions) args.push('--conditions=' + o.conditions.join(','));
  if (o.assetNames) args.push('--asset-names=' + o.assetNames);
  if (o.chunkNames) args.push('--chunk-names=' + o.chunkNames);
  if (o.treeShaking === false) args.push('--tree-shaking=false');
  if (o.packages) args.push('--packages=' + o.packages);
  else if (o.plugins && o.plugins.length) args.push('--packages=external');
  if (o.logLevel === 'silent') args.push('--log-level=silent');
  commonFlags(o, args);
  for (const e of [].concat(o.external || [])) args.push('--external:' + e);
  if (o.sourcemap) args.push('--sourcemap=' + (o.sourcemap === true ? 'external' : o.sourcemap));
  const metaFile = path.join(dir, 'meta.json');
  args.push('--metafile=' + metaFile);
  if (o.tsconfigRaw && Object.keys(o.tsconfigRaw).length) {
    const t = path.join(dir, 'tsconfig.json');
    fs.writeFileSync(t, JSON.stringify(o.tsconfigRaw));
    args.push('--tsconfig=' + t);
  }
  const r = run(args, o.absWorkingDir);
  if (r.status !== 0) {
    const err = new Error((r.stderr || 'esbuild build failed').trim());
    err.errors = [{text: r.stderr || '', location: null}];
    throw err;
  }
  let metafile = {};
  try { metafile = JSON.parse(fs.readFileSync(metaFile, 'utf8')); } catch {}
  const outputFiles = walk(outdir).map(f => {
    const contents = fs.readFileSync(f);
    return {path: path.join(process.cwd(), path.relative(outdir, f)), contents, text: contents.toString('utf8'), hash: '', bytes: contents.length};
  });
  return {errors: [], warnings: [], outputFiles, metafile};
}

const api = {
  version: '0.27.7',
  transform: (input, options) => Promise.resolve().then(() => transformSync(input, options)),
  transformSync,
  build: (options) => Promise.resolve().then(() => buildSync(options)),
  buildSync,
  context: (options) => Promise.resolve({
    rebuild: () => Promise.resolve(buildSync(options)),
    watch: () => {},
    cancel: () => {},
    dispose: () => Promise.resolve(),
  }),
  formatMessages: (msgs) => Promise.resolve([].concat(msgs || []).map(m => (typeof m === 'string' ? m : m.text || ''))),
  formatMessagesSync: (msgs) => [].concat(msgs || []).map(m => (typeof m === 'string' ? m : m.text || '')),
  analyzeMetafile: () => Promise.resolve(''),
  analyzeMetafileSync: () => '',
  stop: () => {},
  initialize: () => Promise.resolve(),
};

module.exports = api;
module.exports.default = api;
