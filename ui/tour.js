/* First steps, drawn in chalk over the real recorder. Later steps show a made-up meeting, which is never saved. */
const tour = (() => {
  const NS = 'http://www.w3.org/2000/svg', CHALK = '#f6f1df', WARM = '#ffb45e';
  const STEPS = [
    { on: 'home' }, { on: 'home', at: ['#fromRow'] }, { on: 'home', at: ['#langRow'] }, { on: 'home', at: ['.lip'] }, { on: 'home', at: ['#k1', '#k2'] },
    { on: 'live', at: ['.say.question'] }, { on: 'live', at: ['#jot', '#k2'] }, { on: 'live', at: ['#tabs button:nth-child(3)'], tab: 'side' }, { on: 'review', at: ['#bar'] },
  ];
  let i = 0, box = null, pose = '', beat = 0, seed = 1;
  const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; }, wob = a => (rnd() - .5) * 2 * a;
  const svg = (tag, a) => { const e = document.createElementNS(NS, tag); for (const k in a) e.setAttribute(k, a[k]); return e; };

  /* ---- a hand that is not quite steady ---- */
  const curve = (p, closed) => { const n = p.length, at = k => closed ? p[(k + n) % n] : p[Math.max(0, Math.min(n - 1, k))]; let d = `M${p[0].map(v => v.toFixed(1))}`;
    for (let k = 0; k < (closed ? n : n - 1); k++) { const [a, b, c, e] = [at(k - 1), at(k), at(k + 1), at(k + 2)]; d += `C${[b[0] + (c[0] - a[0]) / 6, b[1] + (c[1] - a[1]) / 6, c[0] - (e[0] - b[0]) / 6, c[1] - (e[1] - b[1]) / 6, c[0], c[1]].map(v => v.toFixed(1))}`; } return d; };
  function ring(r, rad, shake, from = 0) {   // points around a rounded box
    const { x, y, w, h } = r, q = Math.min(rad, w / 2, h / 2), P = [], line = (x1, y1, x2, y2) => { const n = Math.max(1, Math.round(Math.hypot(x2 - x1, y2 - y1) / 46)); for (let k = 0; k < n; k++) P.push([x1 + (x2 - x1) * k / n, y1 + (y2 - y1) * k / n]); }, arc = (cx, cy, a) => { for (let k = 0; k < 3; k++) P.push([cx + q * Math.cos(a + k * Math.PI / 6), cy + q * Math.sin(a + k * Math.PI / 6)]); };
    line(x + q, y, x + w - q, y); arc(x + w - q, y + q, -Math.PI / 2); line(x + w, y + q, x + w, y + h - q); arc(x + w - q, y + h - q, 0); line(x + w - q, y + h, x + q, y + h); arc(x + q, y + h - q, Math.PI / 2); line(x, y + h - q, x, y + q); arc(x + q, y + q, Math.PI);
    const s = Math.floor(from * P.length); return [...P.slice(s), ...P.slice(0, s)].map(([a, b]) => [a + wob(shake), b + wob(shake)]);
  }
  function stroke(g, d, color, width, wait = 0, time = .55) {
    const p = svg('path', { d, class: 'chalk draw', stroke: color, 'stroke-width': width }); g.append(p);
    const l = Math.ceil(p.getTotalLength()) + 2; p.setAttribute('stroke-dasharray', l); p.style.setProperty('--l', l); p.style.setProperty('--d', time + 's'); p.style.setProperty('--w', wait + 's'); return p;
  }
  const loop = (g, r, color, width, wait) => { const P = ring(r, 16, 1.7, .08 + rnd() * .1), Q = ring({ x: r.x - 1.5, y: r.y - 1, w: r.w + 3, h: r.h + 2.5 }, 18, 2.2, .1); stroke(g, curve([...P, ...P.slice(0, 3).map(([a, b]) => [a + 2, b - 3])]), color, width, wait); stroke(g, curve(Q.slice(0, Math.ceil(Q.length * .7))), color, width * .55, wait + .3, .45); };

  function doodle(g, x, y) {   // a bowl of kasha
    const p = (d, c = CHALK, w = 2.6, t = 0) => stroke(g, d, c, w, t, .5), T = a => a.map(([u, v]) => [x + u + wob(.8), y + v + wob(.8)]);
    p(curve(T([[-58, 0], [-54, 22], [-38, 42], [-14, 51], [14, 51], [38, 42], [54, 22], [58, 0]])), CHALK, 3);
    p(curve(T([[-60, 0], [-30, -7], [0, -9], [30, -7], [60, 0], [30, 7], [0, 9], [-30, 7], [-61, 1]])), CHALK, 2.6, .25); p(curve(T([[-20, 55], [0, 58], [20, 55]])), CHALK, 2.6, .5);
    for (const [u, v] of [[-30, -1], [-14, 3], [-6, -4], [8, 2], [20, -3], [34, 1]]) p(curve(T([[u, v], [u + 4, v - 2], [u + 6, v + 1]])), WARM, 3, .55);
    p(curve(T([[30, -4], [48, -28], [66, -50], [74, -57], [80, -52], [74, -43], [66, -46]])), WARM, 2.8, .6);
    for (const [u, w] of [[-26, .75], [-4, .85], [18, .95]]) p(curve(T([[u, -20], [u + 6, -30], [u - 3, -40], [u + 4, -52]])), '#a9c2a6', 2.2, w);
  }

  /* ---- the made-up meeting behind the later steps ---- */
  function show(kind) {
    if (pose === kind) return; pose = kind; clearInterval(beat);
    if (kind === 'home') { M = null; mode = 'home'; tab = 'shelf'; paused = playing = false; draw(); deck.idle(); return; }
    const flip = S.ui === 'en', segments = LINES.slice(0, kind === 'live' ? 4 : 6).map((l, k) => ({ id: k + 1, who: l[0], t: k * 6, d: 5, text: l[flip ? 2 : 1], tr: l[flip ? 1 : 2] }));
    enter({ id: 'tour', title: t('tourTitle'), goal: '', lang: flip ? 'ru-RU' : 'en-US', target: S.ui, started: Date.now() / 1000, duration: kind === 'live' ? 24 : 36, status: kind, notes: [], questions: [], segments, audio: ['x'] }, kind === 'live');
    if (kind === 'live') beat = setInterval(() => deck.levels(Math.random() * .5, 0), 120);
  }

  function rect(sel) { const e = document.querySelector(sel); if (!e) return null; const b = e.getBoundingClientRect(), W = innerWidth, x = Math.max(6, b.left - 7), y = Math.max(6, b.top - 6); return { x, y, w: Math.min(W - 6, b.right + 7) - x, h: Math.min(innerHeight - 6, b.bottom + 6) - y }; }

  function paint(focus = true) {
    if (!box) return; const step = STEPS[i], W = innerWidth, H = innerHeight; seed = 77 + i * 131;
    show(step.on); if (step.tab && tab !== step.tab) pick(step.tab); else if (!step.tab && M && tab !== 'talk') pick('talk');
    if (step.at?.[0].startsWith('.say')) document.querySelector(step.at[0])?.scrollIntoView({ block: 'center' });
    const holes = (step.at || []).map(rect).filter(Boolean), s = svg('svg', { viewBox: `0 0 ${W} ${H}`, 'aria-hidden': 'true' });
    s.innerHTML = `<defs><filter id="chalk" x="-5%" y="-5%" width="110%" height="110%"><feTurbulence type="fractalNoise" baseFrequency=".85" numOctaves="2" seed="4" result="n"/><feDisplacementMap in="SourceGraphic" in2="n" scale="2.6" result="d"/><feColorMatrix in="n" values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 -5 3.5" result="m"/><feComposite in="d" in2="m" operator="in"/></filter>
      <filter id="dust" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency=".006 .011" numOctaves="5" seed="12"/><feColorMatrix values="0 0 0 0 .85  0 0 0 0 .95  0 0 0 0 .85  0 0 0 .5 -.17"/></filter></defs>`;
    const cut = holes.map(r => curve(ring(r, 16, .6), true) + 'Z').join(''), sheet = `M0 0H${W}V${H}H0Z${cut}`;
    s.append(svg('path', { d: sheet, fill: '#1b2f22', 'fill-opacity': step.at ? .92 : 1, 'fill-rule': 'evenodd' }));
    const clip = svg('clipPath', { id: 'sheet' }); clip.append(svg('path', { d: sheet, 'clip-rule': 'evenodd' })); s.append(clip);
    const dust = svg('g', { 'clip-path': 'url(#sheet)' }); dust.append(svg('rect', { width: W, height: H, filter: 'url(#dust)', opacity: .42 })); s.append(dust);
    const g = svg('g', { filter: 'url(#chalk)' }); s.append(g);

    const memo = el('div', 'memo'), [head, body] = STR[S.ui]['tour' + i], nav = el('div'), last = i === STEPS.length - 1;
    const button = (k, cls, act) => { const b = el('button', cls, t(k)); b.type = 'button'; b.onclick = act; return b; };
    nav.append(i ? button('tBack', '', () => go(-1)) : button('tSkip', '', end), el('span', 'n', i ? t('tOf', { n: i, m: STEPS.length - 1 }) : ''));
    if (i && !last) nav.append(button('tSkip', '', end)); const next = button(last ? 'tDone' : i ? 'tNext' : 'tShow', 'next', () => last ? end() : go(1)); nav.append(next);
    const h = el('h2', '', head); h.id = 'tourHead'; memo.append(h, el('p', '', body), nav); box.replaceChildren(s, memo);

    // The note goes to the roomier side of what it explains.
    const mh = memo.offsetHeight, top = Math.min(...holes.map(r => r.y)), bottom = Math.max(...holes.map(r => r.y + r.h)), GAP = 46; let y;
    if (!holes.length) y = Math.min(H - mh - 20, H * .47);
    else { const up = top - GAP - mh, down = bottom + GAP; y = H - bottom > top ? Math.min(down, H - mh - 12) : Math.max(12, up); if (holes.length > 1 && holes[1].y - holes[0].y > 40) y = Math.max(12, top - GAP - mh); }
    memo.style.top = y + 'px';
    const b = { x: 20, y, w: W - 40, h: mh };
    holes.forEach((r, k) => loop(g, r, WARM, 3.2, k * .2));
    if (holes.length) s.insertBefore(svg('path', { d: curve(ring({ x: b.x + 1, y: b.y + 1, w: b.w - 2, h: b.h - 2 }, 16, .5), true) + 'Z', fill: '#1f3527' }), g);   // nothing shines through under the words
    loop(g, b, CHALK, 2.6, .25);
    holes.forEach((r, k) => {   // an arrow from the note to each circled part
      const below = r.y > b.y, x2 = Math.max(30, Math.min(W - 30, r.x + r.w * (r.w > W * .6 ? .62 : .5))), y2 = below ? r.y - 5 : r.y + r.h + 5, y1 = below ? b.y + b.h + 3 : b.y - 3, x1 = Math.max(48, Math.min(W - 48, x2 + (x2 > W / 2 ? -46 : 46))), my = (y1 + y2) / 2;
      if (Math.abs(y2 - y1) < 14 || holes.some((q, n) => n < k && x2 > q.x && x2 < q.x + q.w && (q.y - y1) * (q.y - y2) < 0)) return;   // no room, or it would cross another circled part
      const c = [[x1, y1], [x1 + (x2 - x1) * .25 + wob(2), my - (y2 - y1) * .08], [x2 - (x2 - x1) * .12, my + (y2 - y1) * .2], [x2, y2]], a = Math.atan2(y2 - c[2][1], x2 - c[2][0]);
      stroke(g, curve(c), CHALK, 2.8, .5 + k * .2, .3); for (const o of [2.55, -2.6]) stroke(g, curve([[x2, y2], [x2 + 11 * Math.cos(a + o), y2 + 11 * Math.sin(a + o)]]), CHALK, 2.8, .78 + k * .2, .14);
    });
    if (!holes.length) doodle(g, W / 2 - 6, y - 92);
    const n = next.offsetLeft + memo.offsetLeft, u = memo.offsetTop + next.offsetTop + next.offsetHeight - 3; stroke(g, curve([[n + 8, u], [n + next.offsetWidth * .5, u + 2.5], [n + next.offsetWidth - 6, u - .5]]), WARM, 2.6, .7, .25);
    if (focus) next.focus({ preventScroll: true });
  }
  function go(d) { i = Math.max(0, Math.min(STEPS.length - 1, i + d)); paint(); }
  const key = e => { if (e.key === 'Escape') end(); else if (e.key === 'ArrowRight') i < STEPS.length - 1 && go(1); else if (e.key === 'ArrowLeft') go(-1); else return; e.preventDefault(); };
  const size = () => { clearTimeout(size.t); size.t = setTimeout(() => paint(false), 60); };

  async function start() {
    if (box || live() || busy) return; if (M) await home();
    box = el('div'); box.id = 'tour'; box.setAttribute('role', 'dialog'); box.setAttribute('aria-modal', 'true'); box.setAttribute('aria-labelledby', 'tourHead');
    $('deck').inert = true; document.body.append(box); i = 0; pose = ''; document.addEventListener('keydown', key); addEventListener('resize', size); paint(); requestAnimationFrame(() => box?.classList.add('on'));
  }
  async function end() {
    if (!box) return; const b = box; box = null; clearInterval(beat); document.removeEventListener('keydown', key); removeEventListener('resize', size);
    b.classList.remove('on'); setTimeout(() => b.remove(), 260); $('deck').inert = false; if (!S.tourSeen) await set({ tourSeen: true }); await home();
  }
  return { start, end, go, get on() { return !!box; }, get step() { return i; } };
})();
