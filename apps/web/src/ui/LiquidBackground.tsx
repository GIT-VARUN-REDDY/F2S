import { useEffect, useRef } from 'react';
import { useTheme, type Theme } from '../lib/theme';

/**
 * F2S (Find2Some) atmospheric WebGL backdrop:
 * A calm, layered volumetric mesh aurora using true 2D simplex noise,
 * slow curl-like domain warping, delicate silk light-caustic ribbons,
 * and subtle pointer-responsive luminescence — tuned for effortless text legibility
 * across both dark cosmic obsidian and light porcelain-silk themes.
 */

const VERT = `attribute vec2 a; void main(){ gl_Position = vec4(a, 0.0, 1.0); }`;

const FRAG = `
precision highp float;
uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
uniform vec3 uBg, uBg2, uA, uB, uX;
uniform float uLight;

// True 2D Simplex Noise (Ashima Arts) — artifact-free organic flow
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

float fbm(vec2 p){
  float v = 0.0;
  float a = 0.52;
  mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
  for (int i = 0; i < 4; i++) {
    v += a * snoise(p);
    p = rot * p * 1.95 + vec2(13.7, 7.3);
    a *= 0.48;
  }
  return v;
}

float dither(vec2 p){
  return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

void main(){
  vec2 uv = gl_FragCoord.xy / uRes;
  float aspect = uRes.x / max(uRes.y, 1.0);
  vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
  vec2 m = (uMouse / uRes - 0.5) * vec2(aspect, 1.0);

  float t = uTime * 0.042;

  // Gentle ambient parallax shift + soft pointer aura
  vec2 drift = m * 0.065;
  vec2 sp = p * 0.88 - drift;

  // Two-stage fluid domain warp for silky aurora curtains
  vec2 q = vec2(
    fbm(sp * 1.15 + vec2(t * 0.85, -t * 0.45)),
    fbm(sp * 1.15 + vec2(4.2 - t * 0.55, 1.9 + t * 0.7))
  );
  vec2 r = vec2(
    fbm(sp * 1.35 + q * 1.3 + vec2(-t * 0.6, t * 0.4)),
    fbm(sp * 1.35 + q * 1.3 + vec2(8.1 + t * 0.5, 3.4))
  );

  // Diagonal silk flow tilted gracefully (avoids harsh horizontal bands behind hero copy)
  float flow = dot(p + r * 0.34, vec2(0.55, 0.83));

  // Soft depth base gradient
  float depthGrad = smoothstep(-0.7, 0.9, uv.y * 0.75 + uv.x * 0.25);
  vec3 col = mix(uBg, uBg2, depthGrad);

  // Volumetric color wells (Tide, Cross Violet, Ember) smoothly sculpted in space
  float nA = smoothstep(-0.25, 0.68, fbm(sp * 0.9 + r * 0.85 + vec2(1.4, t * 0.4)));
  float nB = smoothstep(-0.22, 0.70, fbm(sp * 0.95 - q * 0.8 + vec2(6.3, -t * 0.35)));
  float nX = smoothstep(-0.15, 0.72, 0.5 + 0.5 * sin(flow * 2.1 + r.x * 2.4 - t * 2.0));

  // Asymmetric luminous framing: richer energy toward the right/upper-diagonal preview & periphery
  float focusAura = exp(-dot(p - vec2(0.32 * aspect, 0.08), p - vec2(0.32 * aspect, 0.08)) * 1.25);
  float cornerGlow = exp(-dot(p - vec2(-0.36 * aspect, -0.34), p - vec2(-0.36 * aspect, -0.34)) * 1.1);
  float atmosphere = 0.48 + 0.52 * max(focusAura, cornerGlow * 0.85);

  float meshStrength = mix(0.28, 0.22, uLight) * atmosphere;
  col = mix(col, uA, nA * meshStrength);
  col = mix(col, uB, nB * meshStrength);
  col = mix(col, uX, nX * meshStrength * 0.85);

  // Subtle folded silk caustic filaments (glass-like atmospheric depth, never harsh lines)
  float fold1 = exp(-pow(abs(sin(flow * 2.6 + q.y * 2.2 + t * 1.6)) * 4.5, 2.0));
  float fold2 = exp(-pow(abs(cos(flow * 1.9 - r.x * 2.5 - t * 1.2)) * 5.2, 2.0));
  vec3 silkTint = mix(uA, uB, smoothstep(-0.4, 0.5, q.x));
  silkTint = mix(silkTint, uX, 0.38);

  float causticAlpha = mix(0.11, 0.075, uLight);
  col += silkTint * (fold1 * 0.65 + fold2 * 0.5) * causticAlpha * (0.65 + 0.35 * focusAura);

  // Gentle breathing cursor illumination (halo radius tuned for subtle luxury feel)
  float cursorGlow = exp(-dot(p - m, p - m) * 2.8);
  vec3 cursorTint = mix(uA, uX, 0.45);
  col += cursorTint * cursorGlow * mix(0.085, 0.045, uLight);

  // Clean editorial vignette so peripheral edges feel grounded
  float edgeDist = length((uv - 0.5) * vec2(1.05, 1.15));
  float vig = smoothstep(0.95, 0.18, edgeDist);
  col = mix(uBg, col, 0.58 + 0.42 * vig);

  // Ultra-fine dithering prevents 8-bit gradient banding
  col += (dither(gl_FragCoord.xy + fract(uTime)) / 255.0) * 1.8;

  gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}`;

const hex = (h: string): [number, number, number] => [
  parseInt(h.slice(1, 3), 16) / 255,
  parseInt(h.slice(3, 5), 16) / 255,
  parseInt(h.slice(5, 7), 16) / 255,
];

const PALETTE: Record<Theme, { bg: string; bg2: string; a: string; b: string; x: string; light: number }> = {
  dark: {
    bg: '#070614',
    bg2: '#111030',
    a: '#2cd4c4',
    b: '#e85d82',
    x: '#7d68f2',
    light: 0,
  },
  light: {
    bg: '#f4f6fc',
    bg2: '#e9ecfa',
    a: '#78ded3',
    b: '#f4a9bd',
    x: '#a99bf9',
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
      gl.uniform1f(U.time, reduced ? 18 : (now - t0) / 1000);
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

  // A frozen (reduced-motion) frame still needs to follow the theme.
  useEffect(() => redrawRef.current?.(), [theme]);

  return (
    <div className="wave" aria-hidden="true">
      <canvas ref={canvasRef} />
      <div className="wave__veil" />
    </div>
  );
}
