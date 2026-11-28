import { useEffect, useRef } from 'react';
import { useTheme, type Theme } from '../lib/theme';

/**
 * F2S (Find2Some) signature WebGL backdrop:
 * Normal-mapped 3D liquid-silk heightfield with dual studio area lights,
 * Fresnel rim highlights, thin-film Tide/Violet/Ember iridescence,
 * interactive cursor light + gentle fluid distortion, and parallax depth motes.
 */

const VERT = `attribute vec2 a; void main(){ gl_Position = vec4(a, 0.0, 1.0); }`;

const FRAG = `
precision highp float;
uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
uniform vec3 uBg, uBg2, uA, uB, uX;
uniform float uLight;

vec3 mod289(vec3 x){ return x - floor(x * (1.0 / 289.0)) * 289.0; }
vec2 mod289(vec2 x){ return x - floor(x * (1.0 / 289.0)) * 289.0; }
vec3 permute(vec3 x){ return mod289(((x * 34.0) + 1.0) * x); }

float snoise(vec2 v){
  const vec4 C = vec4(0.211324865405187, 0.366025403784439, -0.577350269189626, 0.024390243902439);
  vec2 i  = floor(v + dot(v, C.yy));
  vec2 x0 = v - i + dot(i, C.xx);
  vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
  vec4 x12 = x0.xyxy + C.xxzz;
  x12.xy -= i1;
  i = mod289(i);
  vec3 p = permute(permute(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0));
  vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0);
  m = m * m;
  m = m * m;
  vec3 x = 2.0 * fract(p * C.www) - 1.0;
  vec3 h = abs(x) - 0.5;
  vec3 ox = floor(x + 0.5);
  vec3 a0 = x - ox;
  m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
  vec3 g;
  g.x  = a0.x * x0.x + h.x * x0.y;
  g.yz = a0.yz * x12.xz + h.yz * x12.yw;
  return 130.0 * dot(m, g);
}

float hash21(vec2 p){
  p = fract(p * vec2(234.34, 435.345));
  p += dot(p, p + 34.23);
  return fract(p.x * p.y);
}

float fbm(vec2 p){
  float v = 0.0;
  float a = 0.54;
  mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
  for (int i = 0; i < 3; i++) {
    v += a * snoise(p);
    p = rot * p * 1.92 + vec2(11.3, 6.7);
    a *= 0.46;
  }
  return v;
}

// Continuous 3D liquid-silk elevation field
float surface(vec2 p, float t, vec2 m){
  // Pointer gentle fluid displacement
  vec2 dm = p - m;
  float md = dot(dm, dm);
  vec2 mp = p + normalize(dm + vec2(1e-4)) * (0.045 * exp(-md * 3.8));

  float w1 = fbm(mp * 0.95 + vec2(t * 0.42, -t * 0.28));
  float w2 = fbm(mp * 1.35 + vec2(-w1 * 0.65 - t * 0.31, w1 * 0.55 + t * 0.24));

  // Diagonal undulating silk ridges
  float waveA = sin(mp.x * 1.85 + mp.y * 1.45 + w1 * 3.1 + t * 0.95);
  float waveB = cos(mp.x * 1.20 - mp.y * 2.15 + w2 * 2.7 - t * 0.72);
  float ridge = smoothstep(-0.85, 0.85, 0.55 * waveA + 0.45 * waveB);

  return w1 * 0.34 + w2 * 0.24 + ridge * 0.42 - 0.12 * exp(-md * 4.5);
}

// Subtle bokeh depth motes
float sparks(vec2 uv, float scale, float t){
  vec2 gv = fract(uv * scale) - 0.5;
  vec2 id = floor(uv * scale);
  float n = hash21(id);
  if (n < 0.86) return 0.0;
  vec2 offs = vec2(sin(n * 63.1 + t * 0.7), cos(n * 31.7 + t * 0.5)) * 0.26;
  float d = length(gv - offs);
  float size = mix(0.015, 0.055, fract(n * 17.3));
  float pulse = 0.55 + 0.45 * sin(t * (1.2 + fract(n * 9.1) * 2.0) + n * 40.0);
  return smoothstep(size, 0.0, d) * pulse;
}

void main(){
  vec2 uv = gl_FragCoord.xy / uRes;
  float aspect = uRes.x / max(uRes.y, 1.0);
  vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
  vec2 m = (uMouse / uRes - 0.5) * vec2(aspect, 1.0);

  float t = uTime * 0.16;

  // Finite-difference surface normal for physical 3D light reflection
  float eps = 0.016;
  float h0 = surface(p, t, m);
  float hx = surface(p + vec2(eps, 0.0), t, m);
  float hy = surface(p + vec2(0.0, eps), t, m);

  float relief = mix(1.45, 0.95, uLight);
  vec3 N = normalize(vec3((h0 - hx) / eps * relief, (h0 - hy) / eps * relief, 1.0));
  vec3 V = normalize(vec3(-p * 0.25, 1.0));

  float ndotv = clamp(dot(N, V), 0.0, 1.0);
  float fresnel = pow(max(1.0 - ndotv, 1e-4), 2.8);

  // Studio key & rim lighting setup
  vec3 L1 = normalize(vec3(0.68, 0.54, 0.64));   // Tide cool studio key (top-right)
  vec3 L2 = normalize(vec3(-0.74, -0.42, 0.52)); // Ember warm rim (lower-left)
  vec3 L3 = normalize(vec3(m.x - p.x, m.y - p.y, 0.65)); // Interactive cursor spotlight

  vec3 H1 = normalize(L1 + V);
  vec3 H2 = normalize(L2 + V);
  vec3 H3 = normalize(L3 + V);

  float diff1 = max(dot(N, L1), 0.0);
  float diff2 = max(dot(N, L2), 0.0);
  float spec1 = pow(max(dot(N, H1), 1e-4), 42.0);
  float spec2 = pow(max(dot(N, H2), 1e-4), 26.0);

  float mDist = length(p - m);
  float mFalloff = exp(-mDist * mDist * 2.4);
  float spec3 = pow(max(dot(N, H3), 1e-4), 28.0) * mFalloff;

  // Thin-film iridescent blend driven by surface slope + elevation
  float phase = clamp(0.5 + 0.5 * (N.x * 0.8 + N.y * 0.6 + h0 * 0.9), 0.0, 1.0);
  vec3 irid = mix(uA, uX, smoothstep(0.15, 0.58, phase));
  irid = mix(irid, uB, smoothstep(0.45, 0.92, phase));

  // Base obsidian/porcelain satin body
  vec3 col = mix(uBg, uBg2, smoothstep(0.1, 0.95, h0 + 0.35));

  // Subsurface iridescent color absorption along lit slopes
  float silkMask = smoothstep(0.08, 0.92, h0 * 0.7 + 0.45);
  col = mix(col, mix(uBg2, irid, mix(0.62, 0.42, uLight)), silkMask * (0.30 + 0.42 * (diff1 * 0.6 + diff2 * 0.4)));

  // Fresnel rim glow catches Tide + Violet + Ember on curved crests
  vec3 rimTint = mix(uA, uB, smoothstep(-0.5, 0.5, N.x - N.y * 0.5));
  col += mix(rimTint, uX, 0.25) * fresnel * mix(0.68, 0.34, uLight);

  // Crisp studio specular sheen (dark: luminous glass-metal; light: pearlescent satin)
  vec3 specCol1 = mix(mix(uA, vec3(1.0), 0.48), vec3(1.0), uLight);
  vec3 specCol2 = mix(mix(uB, vec3(1.0), 0.38), mix(uB, vec3(1.0), 0.72), uLight);
  col += specCol1 * spec1 * mix(0.52, 0.40, uLight);
  col += specCol2 * spec2 * mix(0.40, 0.24, uLight);
  col += mix(uX, vec3(1.0), 0.45) * spec3 * mix(0.32, 0.16, uLight);

  // Subtle volumetric dust motes scrolling gently with parallax
  float star = sparks(p + vec2(0.0, -uTime * 0.012) - m * 0.04, 7.5, uTime);
  star += 0.6 * sparks(p * 1.4 + vec2(2.3, -uTime * 0.008) - m * 0.02, 11.0, uTime + 10.0);
  col += mix(vec3(0.85, 0.92, 1.0), uX, 0.35) * star * mix(0.22, 0.08, uLight) * (0.4 + 0.6 * fresnel);

  // Editorial framing: subtle dark calm behind left headline, richer depth across right stage
  float textSafe = exp(-dot((p - vec2(-0.42 * aspect, 0.05)) * vec2(0.78, 1.05), (p - vec2(-0.42 * aspect, 0.05)) * vec2(0.78, 1.05)) * 2.2);
  col = mix(col, mix(uBg, col, mix(0.56, 0.72, uLight)), textSafe * 0.72);

  // Soft outer vignette
  float vig = smoothstep(1.05, 0.22, length((uv - 0.5) * vec2(1.08, 1.15)));
  col = mix(uBg, col, 0.65 + 0.35 * vig);

  // Blue-noise-like dither
  float d = (hash21(gl_FragCoord.xy + fract(uTime * 13.7)) - 0.5) / 255.0;
  col += d * 2.2;

  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}`;

const hex = (h: string): [number, number, number] => [
  parseInt(h.slice(1, 3), 16) / 255,
  parseInt(h.slice(3, 5), 16) / 255,
  parseInt(h.slice(5, 7), 16) / 255,
];

const PALETTE: Record<Theme, { bg: string; bg2: string; a: string; b: string; x: string; light: number }> = {
  dark: {
    bg: '#060512',
    bg2: '#131136',
    a: '#46e3d2',
    b: '#ff7e95',
    x: '#9a86ff',
    light: 0,
  },
  light: {
    bg: '#f4f6fc',
    bg2: '#e4e8fa',
    a: '#4ed9ca',
    b: '#f48fa9',
    x: '#9483fb',
    light: 1,
  },
};

export function LiquidBackground() {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const [theme] = useTheme();
  const themeRef = useRef(theme);
  themeRef.current = theme;
  const redrawRef = useRef<(() => void) | null>(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const gl = canvas.getContext('webgl', {
      antialias: false,
      alpha: false,
      preserveDrawingBuffer: true,
      powerPreference: 'default',
    });
    if (!gl) return;

    const compile = (type: number, src: string) => {
      const sh = gl.createShader(type);
      if (!sh) return null;
      gl.shaderSource(sh, src);
      gl.compileShader(sh);
      if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
        gl.deleteShader(sh);
        return null;
      }
      return sh;
    };

    const vs = compile(gl.VERTEX_SHADER, VERT);
    const fs = compile(gl.FRAGMENT_SHADER, FRAG);
    if (!vs || !fs) return;
    const prog = gl.createProgram();
    if (!prog) return;
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
      gl.deleteProgram(prog);
      return;
    }
    gl.useProgram(prog);

    const buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const loc = gl.getAttribLocation(prog, 'a');
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);

    const u = (n: string) => gl.getUniformLocation(prog, n);
    const U = {
      res: u('uRes'),
      time: u('uTime'),
      mouse: u('uMouse'),
      bg: u('uBg'),
      bg2: u('uBg2'),
      a: u('uA'),
      b: u('uB'),
      x: u('uX'),
      light: u('uLight'),
    };

    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let scale = 1;
    const mouse = { x: 0, y: 0, tx: 0, ty: 0 };
    const resize = () => {
      const rect = canvas.getBoundingClientRect();
      const w = rect.width || window.innerWidth;
      const h = rect.height || window.innerHeight;
      scale = Math.min(window.devicePixelRatio || 1, 1.5);
      canvas.width = Math.max(2, Math.ceil(w * scale));
      canvas.height = Math.max(2, Math.ceil(h * scale));
      gl.viewport(0, 0, canvas.width, canvas.height);
      mouse.x = mouse.tx = canvas.width * 0.68;
      mouse.y = mouse.ty = canvas.height * 0.52;
    };
    resize();

    const t0 = performance.now();
    const draw = (now: number) => {
      const pal = PALETTE[themeRef.current];
      gl.uniform2f(U.res, canvas.width, canvas.height);
      gl.uniform1f(U.time, reduced ? 16 : (now - t0) / 1000);
      gl.uniform2f(U.mouse, mouse.x, mouse.y);
      gl.uniform3f(U.bg, ...hex(pal.bg));
      gl.uniform3f(U.bg2, ...hex(pal.bg2));
      gl.uniform3f(U.a, ...hex(pal.a));
      gl.uniform3f(U.b, ...hex(pal.b));
      gl.uniform3f(U.x, ...hex(pal.x));
      gl.uniform1f(U.light, pal.light);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    };
    redrawRef.current = () => draw(performance.now());

    let raf = 0;
    const loop = (now: number) => {
      raf = requestAnimationFrame(loop);
      mouse.x += (mouse.tx - mouse.x) * 0.055;
      mouse.y += (mouse.ty - mouse.y) * 0.055;
      draw(now);
    };

    const onMove = (e: PointerEvent) => {
      mouse.tx = e.clientX * scale;
      mouse.ty = (window.innerHeight - e.clientY) * scale;
    };
    const onVisibility = () => {
      cancelAnimationFrame(raf);
      if (!document.hidden && !reduced) raf = requestAnimationFrame(loop);
    };
    const onResize = () => {
      resize();
      if (reduced) draw(performance.now());
    };

    window.addEventListener('resize', onResize);
    document.addEventListener('visibilitychange', onVisibility);
    if (reduced) draw(performance.now());
    else {
      window.addEventListener('pointermove', onMove, { passive: true });
      raf = requestAnimationFrame(loop);
    }

    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener('resize', onResize);
      window.removeEventListener('pointermove', onMove);
      document.removeEventListener('visibilitychange', onVisibility);
      redrawRef.current = null;
      gl.deleteBuffer(buf);
      gl.deleteShader(vs);
      gl.deleteShader(fs);
      gl.deleteProgram(prog);
      gl.getExtension('WEBGL_lose_context')?.loseContext();
    };
  }, []);

  useEffect(() => redrawRef.current?.(), [theme]);

  return (
    <div className="wave" aria-hidden="true">
      <canvas ref={canvasRef} />
      <div className="wave__veil" />
    </div>
  );
}
