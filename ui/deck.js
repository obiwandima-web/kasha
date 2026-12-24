/* The moving parts: waveform, reels and the dot display in the speaker grille. Knows nothing about meetings; app.js tells it what to do. */
const deck = (() => {
  const $ = id => document.getElementById(id), calm = matchMedia('(prefers-reduced-motion:reduce)');
  const THEM = '#b4d3ae', ME = '#b2e68a', OFF = '#4d7353', HEAD = '#ff7a1a';
  function fit(c) { const d = devicePixelRatio || 1, w = c.clientWidth, h = c.clientHeight; if (c.width !== Math.round(w * d) || c.height !== Math.round(h * d)) { c.width = Math.round(w * d); c.height = Math.round(h * d); } const g = c.getContext('2d'); g.setTransform(d, 0, 0, d, 0, 0); g.clearRect(0, 0, w, h); return [g, w, h]; }

  /* ---- waveform ---- */
  const wave = $('wave'), PITCH = 5, BAR = 2;
  let mode = 'idle', tape = [], pushed = 0, map = [], head = 0, born = 0, levels = { them: 0, me: 0 };
  /* At rest the bars draw a buckwheat grain, with a little noise on both sides. */
  const noise = i => { const x = Math.sin(i * 127.1) * 43758.5; return x - Math.floor(x); };
  function grain(i, n) {
    const x = (i - (n - 1) / 2) / 13;
    if (Math.abs(x) < 1) return [Math.pow(1 - Math.abs(x), .8) * .98 + .02, .5 * Math.pow(1 - Math.pow(Math.abs(x), 5), .6) + .04];
    const v = noise(i) > .8 ? .2 + noise(i + 9) * .45 : .05 + noise(i + 3) * .12; return [v, v];
  }
  function drawWave(ms) {
    const [g, w, h] = fit(wave); if (!w) return; const n = Math.floor(w / PITCH); let mid = h / 2;
    const bar = (x, up, down, c) => { g.fillStyle = c; g.fillRect(x, mid - Math.max(1.5, up * mid), BAR, Math.max(1.5, up * mid) + Math.max(1.5, down * mid)); };
    if (mode === 'idle') { mid = h * .62; const k = calm.matches ? 9 : (ms - born) / 420; for (let i = 0; i < n; i++) { const [u, d] = grain(i, n), e = Math.max(0, Math.min(1, k - i / n * .8)), s = 1 - Math.pow(1 - e, 3); bar(i * PITCH + 1, u * s * .98, d * s, THEM); } return k < 1.9; }
    if (mode === 'live') {   // the tape runs right to left and glides between two measurements
      const slide = calm.matches || want === 0 ? 0 : Math.min(1, (ms - pushed) / 120) * PITCH;
      for (let i = 0; i <= n; i++) { const b = tape[tape.length - 1 - i], x = w - BAR - i * PITCH - slide + PITCH; b ? bar(x, b[0], b[0], b[1]) : bar(x, 0, 0, OFF); } return false;
    }
    for (let i = 0; i < n; i++) { const b = map[i] || [0, 0]; const c = i / n < head ? (b[1] ? ME : THEM) : b[1] ? '#7aa866' : '#7b9f79'; bar(i * PITCH + 1, b[0], b[0], c); }
    if (head > 0) { g.fillStyle = HEAD; g.fillRect(Math.round(head * w), 0, 2, h); }
  }

  /* ---- speaker grille: 54 x 7 holes, some of them filled ---- */
  const F = { 0: '0E11131519110E', 1: '040C040404040E', 2: '0E11010204081F', 3: '1F02040201110E', 4: '02060A121F0202', 5: '1F101E0101110E', 6: '0608101E11110E', 7: '1F010204080808', 8: '0E11110E11110E', 9: '0E11110F01020C', K: '11121418141211', A: '0E11111F111111', S: '0F10100E01011E', H: '1111111F111111' };
  const COLS = 54, ROWS = 7, grille = $('grille'); let text = 'KASHA', shown = '';
  function drawGrille() {
    const lit = v => v ? Math.round(Math.min(1, Math.sqrt(v) * 1.1) * 15) : 0, a = lit(levels.them), b = lit(levels.me), key = text + a + '|' + b + '|' + grille.clientWidth;
    if (key === shown) return; shown = key;
    const on = new Set(), put = (x, y) => on.add(y * COLS + x), home = text === 'KASHA';
    let x = home ? 12 : 0;
    for (const c of text) { if (c === ':') { put(x, 2); put(x, 4); x += 2; continue; } const f = F[c]; for (let r = 0; r < 7; r++) { const v = parseInt(f.substr(r * 2, 2), 16); for (let k = 0; k < 5; k++) if (v >> 4 - k & 1) put(x + k, r); } x += 6; }
    if (home) for (const o of [0, 43]) for (let r = 0; r < 7; r++) for (let k = 0; k < 11; k++) { if ((k + r) % 2 === 0 && Math.abs(k - 5) <= r * .84) put(o + k, r); }
    else { for (let k = 0; k < a; k++) for (const r of [0, 1, 2]) put(COLS - 15 + k, r); for (let k = 0; k < b; k++) for (const r of [4, 5, 6]) put(COLS - 15 + k, r); }
    const [g, w, h] = fit(grille), p = w / COLS, q = h / ROWS;
    for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) { const f = on.has(r * COLS + c); g.fillStyle = f ? '#1d4225' : '#b98d5266'; g.beginPath(); g.arc((c + .5) * p, (r + .5) * q, f ? 1.95 : 1.3, 0, 7); g.fill(); }
  }
  function count(sec) {
    sec = Math.max(0, Math.floor(sec)); const h = Math.floor(sec / 3600), m = Math.floor(sec / 60) % 60, s = sec % 60, z = v => String(v).padStart(2, '0');
    text = (h ? h % 10 + ':' : '') + z(m) + ':' + z(s); grille.setAttribute('aria-label', text); drawGrille();
  }

  /* ---- reels; the loop sleeps as soon as everything is still ---- */
  let want = 0, speed = 0, angle = 0, last = 0, raf = 0;
  function frame(ms) {
    const dt = Math.min(.05, (ms - last) / 1000 || .016); last = ms;
    speed += (want - speed) * Math.min(1, dt * 5); if (Math.abs(want - speed) < .01) speed = want;
    if (!calm.matches && speed) { angle = (angle - speed * 170 * dt) % 360; $('reelL').setAttribute('transform', `rotate(${angle.toFixed(1)})`); $('reelR').setAttribute('transform', `rotate(${(angle * 1).toFixed(1)})`); }
    const growing = drawWave(ms); raf = speed || want || growing ? requestAnimationFrame(frame) : 0;
  }
  const wake = () => { if (!raf) { last = performance.now(); raf = requestAnimationFrame(frame); } };
  new ResizeObserver(() => { shown = ''; drawGrille(); wake(); }).observe($('deck'));
  wave.onclick = e => { if (mode === 'map') deck.seek?.(e.offsetX / wave.clientWidth); };

  return {
    count, seek: null,
    spin(v) { want = v; wake(); },
    levels(them, me) {
      levels = { them: them || 0, me: me || 0 }; drawGrille(); if (mode !== 'live') return;
      const v = Math.max(levels.them, levels.me); tape.push([Math.min(1, Math.sqrt(v) * 1.15), levels.me > levels.them ? ME : THEM]); if (tape.length > 200) tape.shift(); pushed = performance.now(); wake();
    },
    idle() { mode = 'idle'; tape = []; born = performance.now(); text = 'KASHA'; levels = {}; grille.setAttribute('aria-label', 'Kasha'); drawGrille(); wake(); },
    live() { mode = 'live'; tape = []; wake(); },
    /* The whole meeting: who spoke when, and how densely. */
    map(segments, total) {
      mode = 'map'; head = 0; levels = {}; const n = Math.max(1, Math.floor(wave.clientWidth / PITCH)), bin = Math.max(total, 1) / n; map = [];
      for (let i = 0; i < n; i++) { let me = 0, them = 0; for (const s of segments) { const o = Math.min(s.t + s.d, (i + 1) * bin) - Math.max(s.t, i * bin); if (o > 0) { const v = o * Math.min(1.4, s.text.length / Math.max(.5, s.d) / 14); s.who === 'me' ? me += v : them += v; } } const v = Math.max(me, them) / bin; map.push([v ? Math.min(1, .12 + v * .6 * (.7 + noise(i) * .6)) : 0, me > them]); }
      wake();
    },
    head(f) { head = f; wake(); },
  };
})();
