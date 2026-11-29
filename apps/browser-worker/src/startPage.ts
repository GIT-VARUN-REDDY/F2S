const TILES = [
  { name: 'YouTube', url: 'https://www.youtube.com', hue: 0 },
  { name: 'Wikipedia', url: 'https://www.wikipedia.org', hue: 210 },
  { name: 'Lichess', url: 'https://lichess.org', hue: 150 },
  { name: 'skribbl.io', url: 'https://skribbl.io', hue: 280 },
  { name: 'Poki', url: 'https://poki.com', hue: 190 },
  { name: 'Pinterest', url: 'https://www.pinterest.com', hue: 345 },
];

/** Rendered with `page.setContent` when a session opens, so there is something to look at immediately. */
export function startPageHtml(): string {
  const tiles = TILES.map(
    (t) =>
      `<a class="tile" style="--h:${t.hue}" href="${t.url}"><span class="dot">${t.name[0]}</span><span>${t.name}</span></a>`,
  ).join('');
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><title>F2S (Find2Some) shared browser</title>
<style>
  *{box-sizing:border-box;margin:0}
  body{min-height:100vh;display:grid;place-items:center;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;color:#f4f3ff;
    background:radial-gradient(900px 500px at 15% 10%,#1f6f78 0%,transparent 60%),radial-gradient(800px 500px at 90% 90%,#8a3556 0%,transparent 60%),#0b0a1e}
  main{width:min(720px,90vw);text-align:center}
  h1{font-size:44px;letter-spacing:-.02em;font-weight:700}
  p{opacity:.72;margin:8px 0 28px}
  form{display:flex;gap:8px;background:rgba(255,255,255,.08);border:1px solid rgba(255,255,255,.18);border-radius:18px;padding:8px;backdrop-filter:blur(20px)}
  input{flex:1;background:transparent;border:0;outline:0;color:inherit;font:inherit;padding:10px 14px}
  button{border:0;border-radius:12px;padding:10px 20px;font:inherit;font-weight:600;color:#06222a;background:linear-gradient(120deg,#5eead4,#fda4af);cursor:pointer}
  .grid{display:grid;grid-template-columns:repeat(3,1fr);gap:12px;margin-top:28px}
  .tile{display:flex;align-items:center;gap:12px;padding:14px 16px;border-radius:16px;color:inherit;text-decoration:none;
    background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.14)}
  .tile:hover{background:rgba(255,255,255,.14)}
  .dot{display:grid;place-items:center;width:34px;height:34px;border-radius:10px;font-weight:700;background:hsl(var(--h) 70% 55%);color:#fff}
  small{display:block;margin-top:26px;opacity:.55}
</style></head><body><main>
<h1>Browse together</h1>
<p>Search or open a site. One of you drives, both of you see it live.</p>
<form action="https://www.google.com/search" method="get"><input name="q" placeholder="Search the web or type an address" autocomplete="off"><button>Search</button></form>
<div class="grid">${tiles}</div>
<small>This browser has no sound. For videos with audio, use Watch together.</small>
</main></body></html>`;
}
