import { useEffect, useRef, useState } from 'react';
import { useTheme, type Theme } from '../lib/theme';

<<<<<<< Updated upstream
=======
/**
 * Pairzee minimalist architectural WebGL backdrop:
 * Smooth, slow-breathing Gaussian light lobes in Tide, Violet, and Ember over a calm studio base,
 * subtly warmed by cursor proximity and micro-dithered for zero banding. Zero noise clutter, zero harsh shapes.
 */

>>>>>>> Stashed changes
const VERT = `attribute vec2 a; void main(){ gl_Position = vec4(a, 0.0, 1.0); }`;

const FRAG = `
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform vec2 uRes;
uniform float uTime;
uniform vec3 uBg, uBg2, uA, uB, uX;
uniform float uLight;

float softBand(float distance, float width) {
  float d = distance / width;
  return exp(-d * d);
}

void main() {
  vec2 uv = gl_FragCoord.xy / uRes;
  float t = uTime * 0.16;
  float approach = 0.5 + 0.5 * sin(t);
  float spread = mix(0.25, 0.045, approach);
  float center = 0.5 + 0.035 * sin(t * 0.5);
  float bend = sin((uv.y - 0.5) * 3.4);
  float tide = uv.x - (center - spread + 0.17 * bend);
  float violet = uv.x - (center + spread - 0.17 * bend);

  vec3 color = mix(uBg, uBg2, smoothstep(0.0, 1.0, uv.x * 0.55 + uv.y * 0.45));
  float tealBand = softBand(tide, 0.12);
  float lavenderBand = softBand(violet, 0.12);
  color = mix(color, uA, tealBand * mix(0.48, 0.34, uLight));
  color = mix(color, uX, lavenderBand * mix(0.53, 0.39, uLight));
  float overlap = tealBand * lavenderBand * softBand(uv.y - 0.5, 0.23);
  color = mix(color, uB, overlap * approach * mix(0.42, 0.29, uLight));

  // Anchor the grain to the screen so the silk moves without flickering.
  vec3 grain = fract(mod(gl_FragCoord.xy, 127.0).xyx * 0.1031);
  grain += dot(grain, grain.yzx + 33.33);
  float noise = fract((grain.x + grain.y) * grain.z) - 0.5;
  color += noise * mix(0.028, 0.022, uLight);
  gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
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
  const [contextVersion, setContextVersion] = useState(0);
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
      powerPreference: 'low-power',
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
    const prog = vs && fs ? gl.createProgram() : null;
    if (!vs || !fs || !prog) {
      gl.deleteShader(vs);
      gl.deleteShader(fs);
      return;
    }
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    gl.deleteShader(vs);
    gl.deleteShader(fs);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
      gl.deleteProgram(prog);
      return;
    }
    gl.useProgram(prog);

    const buf = gl.createBuffer();
    if (!buf) {
      gl.deleteProgram(prog);
      return;
    }
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const loc = gl.getAttribLocation(prog, 'a');
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);

    const u = (n: string) => gl.getUniformLocation(prog, n);
    const U = {
      res: u('uRes'),
      time: u('uTime'),
      bg: u('uBg'),
      bg2: u('uBg2'),
      a: u('uA'),
      b: u('uB'),
      x: u('uX'),
      light: u('uLight'),
    };

    const motion = window.matchMedia('(prefers-reduced-motion: reduce)');
    const resize = () => {
      const { width, height } = canvas.getBoundingClientRect();
      const scale = Math.min(1, Math.sqrt(1_000_000 / Math.max(width * height, 1)));
      canvas.width = Math.max(2, Math.round(width * scale));
      canvas.height = Math.max(2, Math.round(height * scale));
      gl.viewport(0, 0, canvas.width, canvas.height);
    };

    let elapsed = 0;
    let lastFrame = 0;
    let raf = 0;
    const draw = () => {
      if (gl.isContextLost()) return;
      const pal = PALETTE[themeRef.current];
      gl.uniform2f(U.res, canvas.width, canvas.height);
      gl.uniform1f(U.time, motion.matches ? 0 : elapsed / 1000);
      gl.uniform3f(U.bg, ...hex(pal.bg));
      gl.uniform3f(U.bg2, ...hex(pal.bg2));
      gl.uniform3f(U.a, ...hex(pal.a));
      gl.uniform3f(U.b, ...hex(pal.b));
      gl.uniform3f(U.x, ...hex(pal.x));
      gl.uniform1f(U.light, pal.light);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      canvas.classList.add('is-ready');
    };
    redrawRef.current = draw;

    const loop = (now: number) => {
      raf = requestAnimationFrame(loop);
      const delta = now - lastFrame;
      if (delta < 1000 / 30 - 1) return;
      elapsed += Math.min(delta, 50);
      lastFrame = now;
      draw();
    };
    const syncMotion = () => {
      cancelAnimationFrame(raf);
      if (document.hidden || gl.isContextLost()) return;
      draw();
      if (!motion.matches) {
        lastFrame = performance.now();
        raf = requestAnimationFrame(loop);
      }
    };
    const onResize = () => {
      resize();
      draw();
    };
    const onContextLost = (event: Event) => {
      event.preventDefault();
      cancelAnimationFrame(raf);
      canvas.classList.remove('is-ready');
    };
    const onContextRestored = () => setContextVersion((version) => version + 1);

    window.addEventListener('resize', onResize);
    document.addEventListener('visibilitychange', syncMotion);
    motion.addEventListener('change', syncMotion);
    canvas.addEventListener('webglcontextlost', onContextLost);
    canvas.addEventListener('webglcontextrestored', onContextRestored);
    resize();
    syncMotion();

    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener('resize', onResize);
      document.removeEventListener('visibilitychange', syncMotion);
      motion.removeEventListener('change', syncMotion);
      canvas.removeEventListener('webglcontextlost', onContextLost);
      canvas.removeEventListener('webglcontextrestored', onContextRestored);
      canvas.classList.remove('is-ready');
      redrawRef.current = null;
      gl.deleteBuffer(buf);
      gl.deleteProgram(prog);
    };
  }, [contextVersion]);

  useEffect(() => redrawRef.current?.(), [theme]);

  return (
    <div className="wave" aria-hidden="true">
      <canvas ref={canvasRef} />
      <div className="wave__veil" />
    </div>
  );
}
