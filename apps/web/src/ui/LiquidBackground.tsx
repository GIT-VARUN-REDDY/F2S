import { useEffect, useRef } from 'react';
import { useTheme, type Theme } from '../lib/theme';

/**
 * F2S (Find2Some) minimalist architectural WebGL backdrop:
 * Smooth, slow-breathing Gaussian light lobes in Tide, Violet, and Ember over a calm studio base,
 * subtly warmed by cursor proximity and micro-dithered for zero banding. Zero noise clutter, zero harsh shapes.
 */

const VERT = `attribute vec2 a; void main(){ gl_Position = vec4(a, 0.0, 1.0); }`;

const FRAG = `
precision highp float;
uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
uniform vec3 uBg, uBg2, uA, uB, uX;
uniform float uLight;

float hash21(vec2 p){
  p = fract(p * vec2(234.34, 435.345));
  p += dot(p, p + 34.23);
  return fract(p.x * p.y);
}

// Smooth value noise purely for imperceptible organic drift
float vnoise(vec2 p){
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Soft anisotropic Gaussian ellipse
float lobe(vec2 p, vec2 center, vec2 scale, float angle){
  vec2 d = p - center;
  float cs = cos(angle);
  float sn = sin(angle);
  vec2 r = vec2(cs * d.x + sn * d.y, -sn * d.x + cs * d.y) * scale;
  return exp(-dot(r, r));
}

void main(){
  vec2 uv = gl_FragCoord.xy / uRes;
  float aspect = uRes.x / max(uRes.y, 1.0);
  vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
  vec2 m = (uMouse / uRes - 0.5) * vec2(aspect, 1.0);

  // Glacial, calm ambient drift
  float t = uTime * 0.055;

  // Base vertical-diagonal architectural gradient
  float sky = clamp(0.18 + 0.68 * (1.0 - uv.y) + 0.14 * uv.x, 0.0, 1.0);
  vec3 col = mix(uBg, uBg2, smoothstep(0.0, 1.0, sky));

  // Subtle organic breathing modulation (ultra-low frequency, zero edges)
  float breath = 0.90 + 0.10 * vnoise(p * 0.6 + vec2(t * 0.35, -t * 0.25));

  // Lobe 1: Serene Tide cyan glow behind top-right / preview side
  vec2 cA = vec2(
    aspect * (0.24 + 0.06 * sin(t * 0.9)),
    0.16 + 0.05 * cos(t * 0.7)
  ) + m * 0.045;
  float gA = lobe(p, cA, vec2(1.15, 1.65), -0.35 + 0.12 * sin(t * 0.5));

  // Lobe 2: Soft Violet cross radiance centered softly toward upper horizon
  vec2 cX = vec2(
    aspect * (0.04 + 0.07 * cos(t * 0.65)),
    0.26 + 0.05 * sin(t * 0.85)
  ) - m * 0.03;
  float gX = lobe(p, cX, vec2(1.05, 1.55), 0.28);

  // Lobe 3: Understated Ember warmth tucked gently along bottom-right / periphery
  vec2 cB = vec2(
    aspect * (-0.18 + 0.07 * sin(t * 0.6 + 1.8)),
    -0.30 + 0.06 * cos(t * 0.8)
  ) + m * 0.035;
  float gB = lobe(p, cB, vec2(1.20, 1.85), 0.42);

  // Additive / screen-soft studio wash — balanced for crisp readability
  float wX = mix(0.24, 0.20, uLight) * breath;
  float wA = mix(0.18, 0.16, uLight) * breath;
  float wB = mix(0.16, 0.15, uLight) * breath;

  col = mix(col, uX, clamp(gX * wX, 0.0, 0.45));
  col = mix(col, uA, clamp(gA * wA, 0.0, 0.40));
  col = mix(col, uB, clamp(gB * wB, 0.0, 0.38));

  // Whisper-soft top architectural horizon sheen (classic Linear/Stripe top rim)
  float topGlow = exp(-pow(max(1.0 - uv.y, 0.0) * 3.1, 2.0)) * (0.65 + 0.35 * exp(-pow((uv.x - 0.55) * 1.9, 2.0)));
  vec3 sheenTint = mix(uX, uA, smoothstep(0.25, 0.85, uv.x));
  col += sheenTint * topGlow * mix(0.085, 0.055, uLight);

  // Subtle interactive cursor ambient wash
  float cursorGlow = exp(-dot(p - m, p - m) * 2.1);
  col += mix(uX, uA, 0.4) * cursorGlow * mix(0.048, 0.025, uLight);

  // Soft perimeter vignette keeps edges calm
  float vig = smoothstep(1.18, 0.20, length((uv - 0.5) * vec2(1.0, 1.1)));
  col = mix(uBg, col, 0.68 + 0.32 * vig);

  // Micro-dither eliminates 8-bit gradient banding cleanly
  float d = (hash21(gl_FragCoord.xy + fract(uTime * 7.3)) - 0.5) / 255.0;
  col += d * 1.8;

  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}`;

const hex = (h: string): [number, number, number] => [
  parseInt(h.slice(1, 3), 16) / 255,
  parseInt(h.slice(3, 5), 16) / 255,
  parseInt(h.slice(5, 7), 16) / 255,
];

const PALETTE: Record<Theme, { bg: string; bg2: string; a: string; b: string; x: string; light: number }> = {
  dark: {
    bg: '#080716',
    bg2: '#11102d',
    a: '#46e3d2',
    b: '#ff7e95',
    x: '#9a86ff',
    light: 0,
  },
  light: {
    bg: '#f7f8fd',
    bg2: '#eceffb',
    a: '#7ee6db',
    b: '#f7b4c6',
    x: '#b8acff',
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
      mouse.x = mouse.tx = canvas.width * 0.65;
      mouse.y = mouse.ty = canvas.height * 0.55;
    };
    resize();

    const t0 = performance.now();
    const draw = (now: number) => {
      const pal = PALETTE[themeRef.current];
      gl.uniform2f(U.res, canvas.width, canvas.height);
      gl.uniform1f(U.time, reduced ? 12 : (now - t0) / 1000);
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
      mouse.x += (mouse.tx - mouse.x) * 0.05;
      mouse.y += (mouse.ty - mouse.y) * 0.05;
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
