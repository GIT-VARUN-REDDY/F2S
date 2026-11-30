/* Applies the saved theme before first paint so there is no flash. Kept as a file so the CSP needs no inline scripts. */
try {
  var t = localStorage.getItem('pairzee-theme');
  if (t !== 'light' && t !== 'dark') t = matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark';
  document.documentElement.dataset.theme = t;
  document.querySelector('meta[name="theme-color"]').setAttribute('content', t === 'light' ? '#eef0ff' : '#090818');
} catch (e) {}
