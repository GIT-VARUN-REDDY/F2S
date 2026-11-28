import { useEffect, useRef } from 'react';
import { useTheme, type Theme } from '../lib/theme';

/**
 * Twyne's signature: two liquid strands (tide and ember) that twist around each other, with a warped
 * aurora behind them. The whole thing is one fragment shader over a fullscreen triangle, rendered at
 * reduced resolution (it is soft by design), paused when the tab is hidden, and frozen under
 * prefers-reduced-motion. If WebGL is unavailable the CSS gradient on <body> remains.
 */

const VERT = `attribute vec2 a; void main(){ gl_Position = vec4(a, 0.0, 1.0); }`;

const FRAG = `
precision highp float;
uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
uniform vec3 uBg, uA, uB, uX;
uniform float uLight;

float hash(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p){
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p){
  float v = 0.0, a = 0.5;
  for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + vec2(17.3, 9.1); a *= 0.5; }
  return v;
}

void main(){
  vec2 frag = gl_FragCoord.xy;
  float s = min(uRes.x, uRes.y);
  vec2 p = (frag - 0.5 * uRes) / s;
  float t = uTime * 0.05;

  // liquid domain warp
  vec2 q = vec2(fbm(p * 1.4 + vec2(0.0, t)), fbm(p * 1.4 + vec2(5.2, 1.3) - t));
  vec2 w = p + (q - 0.5) * 0.55;

  // the pointer sends a soft ripple through the liquid
  vec2 m = (uMouse - 0.5 * uRes) / s;
  vec2 dm = p - m;
  float dist = length(dm);
  w += normalize(dm + 1e-4) * 0.03 * exp(-dist * 4.0) * sin(dist * 24.0 - uTime * 2.2);

  // aurora clouds
  float ca = smoothstep(0.35, 0.95, fbm(w * 1.5 + vec2(0.0, t * 1.5)));
  float cb = smoothstep(0.35, 0.95, fbm(w * 1.5 + vec2(9.0, -t * 1.5)));
  vec3 col = uBg;
  col = mix(col, uA, ca * mix(0.20, 0.30, uLight));
  col = mix(col, uB, cb * mix(0.20, 0.30, uLight));

  // two strands: mirror images that cross every half-twist
  float k = 2.4;
  float ph = t * 9.0 + w.x * k;
  float yo = -0.05 + 0.03 * sin(t * 3.0);
  float wob = 0.05 * sin(w.x * 5.3 - t * 8.0) + 0.025 * sin(w.x * 9.1 + t * 5.0);
  float yA = yo + 0.20 * sin(ph) + wob;
  float yB = yo - 0.20 * sin(ph) - wob;
  float depth = cos(ph);
  float thickA = 0.050 + 0.030 * depth;
  float thickB = 0.050 - 0.030 * depth;
  float rA = 1.0 - smoothstep(0.0, thickA, abs(w.y - yA));
  float rB = 1.0 - smoothstep(0.0, thickB, abs(w.y - yB));
  vec3 cA = uA * (0.85 + 0.35 * pow(rA, 3.0));
  vec3 cB = uB * (0.85 + 0.35 * pow(rB, 3.0));

  float gA = exp(-abs(w.y - yA) * 9.0);
  float gB = exp(-abs(w.y - yB) * 9.0);
  col += (uA * gA + uB * gB) * 0.16 * (1.0 - uLight * 0.75);

  float strand = 0.80 - 0.12 * uLight;
  if (depth > 0.0) { col = mix(col, cB, rB * strand); col = mix(col, cA, rA * strand); }
  else             { col = mix(col, cA, rA * strand); col = mix(col, cB, rB * strand); }

  // where the strands cross, they blend into violet
  float knot = exp(-abs(yA - yB) * 10.0) * exp(-abs(w.y - yo) * 14.0);
  col += uX * knot * 0.38 * (1.0 - uLight * 0.7);

  // vignette keeps the edges calm so content reads
  float v = smoothstep(1.35, 0.15, length(p));
  col = mix(uBg, col, 0.5 + 0.5 * v);

  col += (hash(frag + fract(uTime)) - 0.5) / 255.0 * 1.6; // dither against banding
  gl_FragColor = vec4(col, 1.0);
}`;

const hex = (h: string): [number, number, number] => [
  parseInt(h.slice(1, 3), 16) / 255,
  parseInt(h.slice(3, 5), 16) / 255,
  parseInt(h.slice(5, 7), 16) / 255,
];

const PALETTE: Record<Theme, { bg: string; a: string; b: string; x: string; light: number }> = {
  dark: { bg: '#090818', a: '#46e3d2', b: '#ff7e95', x: '#9a86ff', light: 0 },
  light: { bg: '#eef0ff', a: '#27cdbd', b: '#ff7f9f', x: '#8a78ff', light: 1 },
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
    const gl = canvas.getContext('webgl', { antialias: false, alpha: false, powerPreference: 'low-power' });
    if (!gl) return;

    const compile = (type: number, src: string) => {
      const sh = gl.createShader(type)!;
      gl.shaderSource(sh, src);
      gl.compileShader(sh);
      return gl.getShaderParameter(sh, gl.COMPILE_STATUS) ? sh : null;
    };
    const vs = compile(gl.VERTEX_SHADER, VERT);
    const fs = compile(gl.FRAGMENT_SHADER, FRAG);
    if (!vs || !fs) return;
    const prog = gl.createProgram()!;
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) return;
    gl.useProgram(prog);

    const buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const loc = gl.getAttribLocation(prog, 'a');
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);

    const u = (n: string) => gl.getUniformLocation(prog, n);
    const U = { res: u('uRes'), time: u('uTime'), mouse: u('uMouse'), bg: u('uBg'), a: u('uA'), b: u('uB'), x: u('uX'), light: u('uLight') };

    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let scale = 1;
    const mouse = { x: 0, y: 0, tx: 0, ty: 0 };
    const resize = () => {
      const rect = canvas.getBoundingClientRect();
      const w = rect.width || window.innerWidth;
      const h = rect.height || window.innerHeight;
      scale = Math.min(window.devicePixelRatio || 1, 2);
      canvas.width = Math.max(2, Math.ceil(w * scale));
      canvas.height = Math.max(2, Math.ceil(h * scale));
      gl.viewport(0, 0, canvas.width, canvas.height);
      mouse.x = mouse.tx = canvas.width * 0.7;
      mouse.y = mouse.ty = canvas.height * 0.5;
    };
    resize();

    const t0 = performance.now();
    const draw = (now: number) => {
      const pal = PALETTE[themeRef.current];
      gl.uniform2f(U.res, canvas.width, canvas.height);
      gl.uniform1f(U.time, reduced ? 14 : (now - t0) / 1000);
      gl.uniform2f(U.mouse, mouse.x, mouse.y);
      gl.uniform3f(U.bg, ...hex(pal.bg));
      gl.uniform3f(U.a, ...hex(pal.a));
      gl.uniform3f(U.b, ...hex(pal.b));
      gl.uniform3f(U.x, ...hex(pal.x));
      gl.uniform1f(U.light, pal.light);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    };
    redrawRef.current = () => draw(performance.now());

    let raf = 0;
    let last = 0;
    const loop = (now: number) => {
      raf = requestAnimationFrame(loop);
      if (now - last < 28) return; // ~35fps is plenty for slow liquid and halves the GPU cost
      last = now;
      mouse.x += (mouse.tx - mouse.x) * 0.06;
      mouse.y += (mouse.ty - mouse.y) * 0.06;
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
      gl.getExtension('WEBGL_lose_context')?.loseContext();
    };
  }, []);

  // A frozen (reduced-motion) frame still needs to follow the theme.
  useEffect(() => redrawRef.current?.(), [theme]);

  return (
    <div className="wave" aria-hidden="true">
      <canvas ref={canvasRef} />
      <div className="wave__veil" />
    </div>
  );
}
