/** Tiny WebAudio cues so we ship no audio files. Everything fails silently: sound is never essential. */
let ctx: AudioContext | null = null;

function audio(): AudioContext | null {
  try {
    ctx ??= new (window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext)();
    if (ctx.state === 'suspended') void ctx.resume();
    return ctx;
  } catch {
    return null;
  }
}

function tone(freq: number, start: number, dur: number, gain = 0.05) {
  const a = audio();
  if (!a) return;
  const o = a.createOscillator();
  const g = a.createGain();
  o.type = 'sine';
  o.frequency.value = freq;
  g.gain.setValueAtTime(0.0001, a.currentTime + start);
  g.gain.exponentialRampToValueAtTime(gain, a.currentTime + start + 0.02);
  g.gain.exponentialRampToValueAtTime(0.0001, a.currentTime + start + dur);
  o.connect(g).connect(a.destination);
  o.start(a.currentTime + start);
  o.stop(a.currentTime + start + dur + 0.05);
}

export const chime = () => {
  tone(784, 0, 0.18);
  tone(1175, 0.12, 0.26);
};

let ringTimer: ReturnType<typeof setInterval> | null = null;

export function startRinging() {
  stopRinging();
  const burst = () => {
    tone(523, 0, 0.35, 0.06);
    tone(659, 0.4, 0.35, 0.06);
    navigator.vibrate?.([300, 120, 300]);
  };
  burst();
  ringTimer = setInterval(burst, 2400);
}

export function stopRinging() {
  if (ringTimer) clearInterval(ringTimer);
  ringTimer = null;
  navigator.vibrate?.(0);
}
