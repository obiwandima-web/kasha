const $ = id => document.getElementById(id);
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
const native = window.webkit?.messageHandlers?.kasha;
/* WebKit hands every empty list over as one shared array (notes === questions === segments), so take a plain copy. */
const own = r => r && typeof r === 'object' ? JSON.parse(JSON.stringify(r)) : r;
const call = (cmd, args = {}) => native ? native.postMessage({ cmd, ...args }).then(own) : demoCall(cmd, args);

let S = {}, langs = [], ai = 'none', M = null, mode = 'home', tab = 'shelf', paused = false, busy = false, now = 0, pos = 0, playing = false, show = 'both', range = 'last5', task = 'tSummary', follow = true, noteFrom = null, headAt = 0, draft = '';
const live = () => mode === 'live';
const t = (k, v = {}) => (STR[S.ui || 'ru'][k] ?? k).replace(/\{(\w)\w*\}/g, (_, x) => v[x] ?? '');
const pad = n => String(n).padStart(2, '0');
const clock = s => { s = Math.max(0, Math.floor(s)); const h = Math.floor(s / 3600); return (h ? h + ':' : '') + pad(Math.floor(s / 60) % 60) + ':' + pad(s % 60); };

function toast(text, ms = 3500, label, act) { const x = $('toast'); x.textContent = text; if (label) { const b = el('button', '', label); b.onclick = () => { x.classList.remove('on'); act(); }; x.append(b); } x.classList.add('on'); clearTimeout(toast.t); toast.t = setTimeout(() => x.classList.remove('on'), ms); }
function fail(e) { const c = String(e?.message ?? e), k = 'e:' + c; if (c === 'mic-denied' || c === 'system-audio') return alertBar(t(k), t('openPrivacy'), () => call('privacy', { kind: c === 'mic-denied' ? 'mic' : 'system' })); toast(STR[S.ui][k] ? t(k) : t('e:other', { d: c }), 6000); }
function confirmBox(text, yes, cancel = t('cancel')) {
  const d = $('ask'), [no, ok] = d.querySelectorAll('button');
  d.querySelector('p').textContent = text; no.textContent = cancel; ok.textContent = yes;
  return new Promise(r => { no.onclick = () => { d.close(); r(false); }; ok.onclick = () => { d.close(); r(true); }; d.oncancel = () => r(false); d.showModal(); ok.focus(); });
}
function seg(box, items, current, pick) {
  $(box).replaceChildren(...items.map(k => { const b = el('button', '', t(k)); b.type = 'button'; b.setAttribute('aria-pressed', k === current); b.onclick = () => pick(k); return b; }));
}

/* ---------- words and languages ---------- */
function langName(id) { try { const n = new Intl.DisplayNames([S.ui], { type: 'language', languageDisplay: 'standard', style: 'short' }).of(id); return n[0].toUpperCase() + n.slice(1); } catch { return id; } }
function words() {
  document.documentElement.lang = S.ui;
  document.querySelectorAll('[data-t]').forEach(e => e.textContent = t(e.dataset.t));
  document.querySelectorAll('[data-ph]').forEach(e => { e.placeholder = t(e.dataset.ph); e.setAttribute('aria-label', t(e.dataset.ph)); });
  document.querySelectorAll('[data-tip]').forEach(e => { e.title = t(e.dataset.tip); e.setAttribute('aria-label', e.title); });
  $('uiLang').textContent = S.ui === 'ru' ? 'English' : 'Русский';
  fillLangs();
  const base = [...new Set(langs.map(l => l.id.split('-')[0]).filter(x => x !== 'yue'))].map(v => [v, langName(v)]).sort((a, b) => a[1].localeCompare(b[1], S.ui));
  $('target').replaceChildren(new Option(t('noTranslate'), ''), ...base.map(([v, n]) => new Option(n, v))); $('target').value = S.target;
  fillApps(); draw();
}
/* The languages used lately come first: in the middle of a call nobody wants to search a long list. */
const localeOf = b => langs.find(l => l.id === b + '-' + b.toUpperCase()) || langs.find(l => l.id.split('-')[0] === b);
const recent = () => {
  const used = [...new Set([S.lang, ...S.recent.split(',')])].filter(x => langs.some(l => l.id === x)), has = b => used.some(x => x.split('-')[0] === b);
  for (const b of [S.target, S.ui]) if (b && !has(b) && localeOf(b)) used.push(localeOf(b).id);   // the languages the person reads are likely to be spoken too
  return used.slice(0, 4);
};
function fillLangs() {
  const near = recent(), group = (k, ids) => { const g = el('optgroup'); g.label = t(k); g.append(...ids.map(v => new Option(langName(v), v))); return g; };
  $('lang').replaceChildren(group('langNear', near), group('langAll', langs.map(l => l.id).filter(x => !near.includes(x)).sort((a, b) => langName(a).localeCompare(langName(b), S.ui)))); $('lang').value = S.lang;
}
async function set(values) { S = await call('settings', { values }); }
async function packs() {
  const st = await call('status', { lang: S.lang, target: S.showTr ? S.target : '' }), n = [];
  if (!st.speech || st.translation === 'download') n.push(t('packNeeded'));
  if (st.translation === 'unsupported') n.push(t('noPair'));
  if (langs.find(l => l.id === S.lang)?.best === false) n.push(t('dictation'));
  const a = apps.find(a => a.id === S.from); if (a && !a.open) n.unshift(t('notOpen', { a: a.name })); else if (a?.browser) n.unshift(t('allTabs', { a: a.name }) + (TABBED.includes(a.id) ? ' ' + t('orTab') : ''));
  $('packNote').textContent = n.join(' ');
}

/* ---------- whose sound to listen to ---------- */
let apps = [];
const appName = id => id === 'tab' ? t('oneTab') : apps.find(a => a.id === id)?.name || id;
const SHORT = { 'Google Chrome': 'Chrome', 'Microsoft Teams': 'Teams', 'Microsoft Edge': 'Edge', 'Yandex Browser': 'Yandex' }, OFF = 'off', TAB = 'tab', CHROME = 'com.google.Chrome', TABBED = [CHROME, 'com.microsoft.edgemac', 'company.thebrowser.Browser', 'com.brave.Browser', 'com.vivaldi.Vivaldi', 'com.operasoftware.Opera', 'ru.yandex.desktop.yandex-browser'];
let tabTitle = null, before = '';   // the connected Chrome tab, and what was listened to before it
const chromium = () => apps.find(a => a.installed && TABBED.includes(a.id));
const heard = () => S.system ? S.from : OFF;
async function fillApps() {
  apps = await call('apps') || [];
  const o = a => { const x = new Option(!a.installed ? t('noApp', { a: a.name }) : a.browser ? t('inBrowser', { a: a.name }) : a.name, a.id); x.disabled = !a.installed; return x; };
  const group = (k, l) => { if (!l.length) return []; const g = el('optgroup'); g.label = t(k); g.append(...l.map(o)); return [g]; };
  for (const id of ['from', 'fromLive']) {
    if (document.activeElement === $(id) && $(id).options.length) continue;   // the list may be open right now
    $(id).replaceChildren(new Option(t('wholeMac'), ''), ...group('openNow', apps.filter(a => a.open)), ...group('onMac', apps.filter(a => !a.open)), ...(chromium() ? [new Option(t('oneTabOf'), TAB)] : []), new Option(t('hearOff'), OFF));
    if (S.from && S.from !== TAB && !apps.some(a => a.id === S.from)) $(id).append(new Option(S.from, S.from));
  }
  chips();
}
/* The whole Mac and the likeliest apps are one press away, the rest sit under "More". What is chosen always has its own button. */
function chips() {
  const box = $('apps'), now = heard(), calls = apps.map(a => !!a.browser).lastIndexOf(true),   // after the browsers come apps that merely make sound
    rank = a => { const i = apps.indexOf(a); return i < 2 ? 0 : i > calls ? 5 : a.open ? a.browser ? 1 : 2 : a.browser ? 4 : 3; }, able = apps.filter(a => a.installed);
  const top = able.map((a, n) => [a, n]).sort((a, b) => rank(a[0]) - rank(b[0]) || a[1] - b[1]).slice(0, 4).map(x => x[0]);
  for (const a of apps.slice(0, 2)) if (!a.installed) top.push(a);   // Zoom and Teams always have a place: a call can be opened in the browser
  if (S.from && S.from !== TAB && !top.some(a => a.id === S.from)) top.push(able.find(a => a.id === S.from) || { id: S.from, name: S.from });
  const chip = (id, name) => { const b = el('button', '', SHORT[name] || name), ear = el('i'); b.type = 'button'; b.dataset.app = id; b.title = name; b.setAttribute('aria-pressed', id === now); b.prepend(ear); b.onclick = () => apps.find(a => a.id === id)?.installed === false ? missing(name) : hear(id); if (apps.find(a => a.id === id)?.installed === false) b.className = 'missing'; return b; };
  $('hearLabel').textContent = t(!live() ? 'hearWho' : S.system ? 'hearNow' : 'hearNone');   // before measuring: it shares the line
  box.replaceChildren(chip('', t('macShort')), ...top.sort((a, b) => apps.indexOf(a) - apps.indexOf(b)).map(a => chip(a.id, a.name)), ...(tabTitle !== null || S.from === TAB ? [chip(TAB, t('oneTab'))] : []));
  const tab = box.querySelector('[data-app=tab]'); if (tab && tabTitle) tab.title = tabTitle;
  const late = a => a.installed === false ? a.id === apps[1]?.id && chromium() ? 1.5 : 9 : rank(a), drop = [...top].sort((a, b) => late(b) - late(a) || apps.indexOf(b) - apps.indexOf(a)).filter(a => a.id !== S.from);
  while (box.scrollWidth > box.clientWidth + 1 && drop.length) box.querySelector(`[data-app="${CSS.escape(drop.shift().id)}"]`)?.remove();
  $('from').value = $('fromLive').value = now;
}
const missing = a => alertBar(t('notHere', { a }), 'Chrome', () => chromium() ? hear(chromium().id) : 0);
async function hear(id) {
  const off = id === OFF, was = heard(); if (id === was) return;
  if (id === TAB && tabTitle === null) { chips(); return tabHelp(); }
  if (id === TAB && S.from !== TAB) before = S.from;
  try {
    if (!off) S = await call('from', { id });
    if (S.system === off) { if (live()) await call('source', { who: 'them', on: !off }); await set({ system: !off }); }
  } catch (e) { if (live()) { await call('source', { who: 'them', on: false }).catch(() => {}); await set({ system: false }); } fail(e); $('system').checked = S.system; return chips(); }
  $('system').checked = S.system; if (!busy) $('alert').hidden = true; chips();
  if (live()) toast(off ? t('hearingOff') : S.from === TAB ? t('hearingTab', { a: tabTitle }) : S.from ? t('hearing', { a: appName(S.from) }) : t('hearingAll')); else packs();
}
$('from').onchange = $('fromLive').onchange = async e => { const v = e.target.value; e.target.blur(); await hear(v); };
function tabHelp() { if (tour.on) return; $('tabHelp').querySelector('#tabOpen').onclick = () => call('tabPage', { id: chromium()?.id }).catch(fail); if (!$('tabHelp').open) $('tabHelp').showModal(); }
$('tabFolder').onclick = () => call('tabFolder').catch(fail); $('tabClose').onclick = () => $('tabHelp').close(); $('tabGo').onclick = () => tabHelp();
/* The extension connects by itself when its icon is pressed on a tab, so Kasha turns to that tab at once. */
async function tabChange(title) {
  const had = tabTitle; tabTitle = title;
  if (title !== null) { $('tabHelp').close(); if (!busy) $('alert').hidden = true; if (heard() !== TAB) await hear(TAB); else chips(); if (!live()) toast(t('hearingTab', { a: title }), 5000); return; }
  if (S.from !== TAB || had === null) return chips();
  if (live() && S.system) { chips(); alertBar(t('tabLost'), 'Chrome', () => hear(chromium()?.id || '')); } else { S = await call('from', { id: before === TAB ? '' : before }); chips(); if (!M) packs(); }
}
window.addEventListener('focus', () => { if (S.ui && !busy) fillApps().then(() => { if (!M) packs(); }); });
window.addEventListener('resize', () => { if (S.ui && mode !== 'review') chips(); });
setInterval(() => { if (live() && !busy && !document.hidden && !$('fromRow').matches(':hover,:focus-within')) fillApps(); }, 15000);   // an app opened during the meeting gets its button

/* ---------- the machine: what is lit, pressed and shown ---------- */
const SIZES = [14, 16, 18, 21, 24, 28, 32];
const count = s => { deck.count(s); $('clock').textContent = clock(s); };
const TABS = { home: ['shelf', 'prep', 'setup'], live: ['talk', 'notes', 'side'], review: ['talk', 'notes', 'side'] };
function draw() {
  $('deck').className = [mode, paused && 'paused', S.read && 'read', 'on-' + tab].filter(Boolean).join(' ');
  $('fromLine').hidden = !live() || !S.read; show = !S.showTr && M?.id !== 'tour' ? 'orOnly' : S.hideOr ? 'trOnly' : 'both'; document.documentElement.style.setProperty('--fs', S.fs + 'px');
  $('hideOr').checked = S.hideOr; $('read').checked = S.read; $('fs').textContent = S.fs; $('less').disabled = S.fs <= SIZES[0]; $('more').disabled = S.fs >= SIZES.at(-1); $('clock').textContent = clock(now); $('barTask').textContent = t(task) + ' →';
  $('system').checked = S.system; $('mic').checked = S.mic; $('showTr').checked = S.showTr; $('pin').checked = S.pin; $('keepAudio').checked = S.keepAudio;
  const row = live() && S.read ? $('pop') : $('fromRow').parentElement; if ($('langRow').parentElement !== row) row === $('pop') ? row.append($('langRow')) : $('fromRow').after($('langRow'));   // reading mode keeps it under Aa
  if (document.activeElement !== $('title')) $('title').value = M ? M.title : draft;
  $('title').placeholder = t(M ? 'untitled' : 'titlePh');
  $('state').textContent = t(live() ? paused ? 'onPause' : 'stRec' : mode === 'home' ? 'ready' : 'stPlay'); $('state').hidden = mode === 'review';
  const names = { notes: 'tabNotes' };
  $('tabs').replaceChildren(...TABS[mode].map(k => { const b = el('button', '', t(names[k] || k)); b.type = 'button'; b.setAttribute('role', 'tab'); b.setAttribute('aria-selected', k === tab); b.onclick = () => pick(k); return b; }));
  document.querySelectorAll('.pane').forEach(p => p.classList.toggle('on', p.dataset.pane === tab));
  $('aa').hidden = !M; if (!M) popup(false);
  $('lens').hidden = tab !== 'shelf' && tab !== 'talk'; if ($('lens').hidden) $('find').hidden = true;
  $('find').placeholder = t(tab === 'shelf' ? 'searchAll' : 'find');
  $('range').hidden = !live(); $('latest').hidden = true;
  if (mode !== 'review') chips(); keys(); if (M) { drawNotes(); drawFlow(); drawSide(); }
}
function popup(on) { $('pop').hidden = !on; $('aa').setAttribute('aria-expanded', on); }
function pick(k) { if (k !== tab && $('find').value) { $('find').value = ''; if (!M) shelf(); } tab = k; follow = true; draw(); }
const ICON = { rec: '<circle cx="10" cy="10" r="7.5" class="hot"/>', stop: '<rect x="3.5" y="3.5" width="13" height="13" rx="1.5" class="hot"/>', play: '<path d="M4 2.8q0-1.6 1.4-.8l12 7q1.2.9 0 1.8l-12 7q-1.4.8-1.4-.8z"/>', star: '<path d="M10 1.8l2.5 5.3 5.8.7-4.3 4 1.1 5.7L10 14.7l-5.1 2.8 1.1-5.7-4.3-4 5.8-.7z"/>', file: '<path d="M10 2.5l7.5 8.5h-15zM2.5 13.5h15v3.5h-15z"/>' };
function big(id, icon, word, on, down, act) { const b = $(id); if (b.dataset.k !== icon + word) { b.dataset.k = icon + word; b.innerHTML = `<svg viewBox="0 0 20 20" aria-hidden="true">${ICON[icon]}</svg>`; b.append(el('span', '', word)); } b.disabled = !on; b.setAttribute('aria-pressed', !!down); b.onclick = act; }
function keys() {
  const on = playing !== false, has = M && !live() && (M.audio.length || M.importedFrom), k = (id, ok, down) => { $(id).disabled = !ok; $(id).setAttribute('aria-pressed', !!down); };
  if (live()) { big('k1', 'stop', t('kStop'), !busy, false, stop); big('k2', 'star', t('kStar'), true, false, star); $('k2').title = t('starTip'); }
  else { big('k1', 'rec', t('kRec'), !busy, false, record); $('k2').title = ''; if (M) big('k2', on ? 'stop' : 'play', t(on ? 'kStop' : 'kPlay'), has, on, () => on ? halt() : play(pos)); else big('k2', 'file', t('kFile'), !busy, false, load); }
  k('kPrev', has); k('kNext', has); k('kPause', live() || on, live() && paused); $('kPause').title = t(live() && paused ? 'resume' : 'pause');
  const turn = live() && !paused || on; $('deck').classList.toggle('turning', turn); deck.spin(turn ? 1 : 0);
}
function working(text) { busy = !!text; const a = $('alert'); a.hidden = !text; if (text) a.replaceChildren(el('span', '', text)); keys(); }

/* ---------- shelf ---------- */
async function shelf() { list(await call('list', { q: $('find').value })); }
async function home() {
  call('stopPlay'); playing = false; const items = await call('list'); if (S.from === TAB && tabTitle === null) S = await call('from', { id: before === TAB ? '' : before }); packs();
  M = null; mode = 'home'; tab = 'shelf'; paused = false; pos = now = 0; draft = ''; $('title').blur(); $('find').value = ''; $('find').hidden = true; draw(); deck.idle(); list(items);
}
function dayName(d) {
  const a = new Date(); a.setHours(0, 0, 0, 0); const b = new Date(d); b.setHours(0, 0, 0, 0); const n = Math.round((a - b) / 864e5);
  return n === 0 ? t('today') : n === 1 ? t('yesterday') : d.toLocaleDateString(S.ui, { day: 'numeric', month: 'short', ...(d.getFullYear() !== a.getFullYear() && { year: 'numeric' }) });
}
function list(items) {
  const out = items.map(m => {
    const d = new Date(m.started * 1000), b = el('button', 'spine' + (m.hit ? ' hit' : '')), info = el('span', '', dayName(d) + ', ' + d.toLocaleTimeString(S.ui, { hour: '2-digit', minute: '2-digit' }));
    info.append(el('br'), clock(m.duration) + (m.status === 'interrupted' ? ', ' + t('interrupted') : ''));
    b.type = 'button'; b.append(el('b', m.title ? '' : 'none', m.title || m.first || t('untitled')), info); if (m.hit) b.append(el('em', '', m.hit));
    b.onclick = () => open(m.id); return b;
  });
  if (!out.length) out.push(el('p', 'empty', t($('find').value ? 'nothing' : 'empty')));
  $('list').replaceChildren(...out);
}
async function open(id) { try { enter(await call('open', { id }), false); } catch (e) { fail(e); } }

async function record() {
  if (busy || live()) return;
  if (!S.mic && !S.system) return fail('no-source');
  if (!S.consentSeen) { if (!await confirmBox(t('consent'), t('understood'))) return; await set({ consentSeen: true }); }
  if (M) await home();
  const target = S.showTr ? S.target : '';
  working(t('preparing'));
  try {
    try { await call('prepare', { lang: S.lang, target }); } catch (x) { if (String(x?.message ?? x) === 'translation-pack') fail(x); else throw x; }
    working(t('starting'));
    const m = await call('start', { title: $('title').value, goal: $('goal').value.trim(), lang: S.lang, target, questions: $('questions').value.split('\n').map(x => x.trim()).filter(Boolean) });
    $('goal').value = $('questions').value = ''; working(''); enter(m, true);
  } catch (x) { working(''); fail(x); }
}
async function load() {
  try {
    working(t('preparing')); try { await call('prepare', { lang: S.lang, target: S.showTr ? S.target : '' }); } catch (x) { fail(x); }
    working(''); const m = await call('import'); if (m) enter(m, false);
  } catch (x) { fail(x); }
  working('');
}
/* Languages can be changed before a recording and in the middle of it. Until the new one is ready, Kasha goes on in the old one. */
let tuning = false;
async function tune(v) {
  const was = { lang: S.lang, target: S.target, showTr: S.showTr, recent: S.recent }, lock = on => { tuning = on; $('lang').disabled = $('target').disabled = on; };
  if (tuning) return;
  await set({ ...v, ...(v.lang && { recent: [...new Set([v.lang, S.lang, ...S.recent.split(',').filter(Boolean)])].slice(0, 3).join(',') }) });
  const show = () => { fillLangs(); $('target').value = S.target; draw(); };
  if (!live()) { show(); return packs(); }
  const target = S.showTr ? S.target : ''; lock(true); toast(t('tuning'), 60000);
  try {
    try { await call('prepare', { lang: S.lang, target }); } catch (x) { if (String(x?.message ?? x) !== 'translation-pack') throw x; fail(x); }
    if (live()) { await call('tune', { lang: S.lang, target }); if (M) Object.assign(M, { spoken: S.lang, into: target }); if (live()) toast(v.lang ? t('tuned', { l: langName(S.lang) }) : target && target !== S.lang.split('-')[0] ? t('tunedTo', { l: langName(target) }) : t('tunedOff')); }
  } catch (x) { await set(was); fail(x); }
  lock(false); show();
}
$('lang').onchange = e => { const lang = e.target.value; e.target.blur(); tune({ lang }); };
$('target').onchange = e => { const target = e.target.value; e.target.blur(); tune({ target, showTr: !!target }); };
$('keepAudio').onchange = e => set({ keepAudio: e.target.checked });
$('uiLang').onclick = async () => { await set({ ui: S.ui === 'ru' ? 'en' : 'ru' }); words(); shelf(); packs(); };
async function view(v) { await set(v); draw(); if (live() && follow) $('flow').scrollTop = 1e9; }
const resize = d => view({ fs: d ? SIZES[Math.max(0, Math.min(SIZES.length - 1, SIZES.findIndex(x => x >= S.fs) + d))] : 16 });
$('aa').onclick = () => popup($('pop').hidden);
$('less').onclick = () => resize(-1); $('more').onclick = () => resize(1);
$('hideOr').onchange = e => view({ hideOr: e.target.checked }); $('read').onchange = e => view({ read: e.target.checked });
$('barTask').onclick = () => { pick('side'); $('tasks').scrollIntoView({ block: 'center' }); };
$('lens').onclick = () => { const f = $('find'); f.hidden = !f.hidden; if (f.hidden) { f.value = ''; f.oninput(); } else f.focus(); };
let st; $('find').oninput = () => { if (M) return drawFlow(); clearTimeout(st); st = setTimeout(shelf, 180); };

/* ---------- switches work before and during a recording ---------- */
for (const [id, who] of [['system', 'them'], ['mic', 'me']]) $(id).onchange = async e => {
  const on = e.target.checked;
  if (live()) try { await call('source', { who, on }); } catch (x) { e.target.checked = !on; return fail(x); }
  await set({ [id]: on }); if (id === 'system') chips();
};
$('showTr').onchange = async e => {
  const on = e.target.checked; await set({ showTr: on, ...(on && !S.target && { target: S.ui }) }); $('target').value = S.target;
  if (on && live() && (M.into ?? M.target) !== S.target) return tune({ target: S.target }); draw(); if (!M) packs();
};
$('pin').onchange = async e => { await set({ pin: e.target.checked }); call('pin', { on: S.pin }); };

/* ---------- meeting ---------- */
function enter(m, isLive) {
  M = m; mode = isLive ? 'live' : 'review'; paused = false; playing = false; now = m.duration; pos = 0; tab = 'talk'; follow = true; range = isLive ? 'last5' : 'whole'; task = 'tSummary'; $('find').value = ''; $('find').hidden = true;
  $('alert').hidden = true; delete $('ai').dataset.done; $('ai').textContent = ''; $('title').blur();
  draw(); if (isLive) deck.live(); else deck.map(m.segments, now); count(now); $('flow').scrollTop = 0; if (isLive) jot.focus();
}
function save() { clearTimeout(save.t); if (M.id === 'tour') return; const id = M.id, m = M; save.t = setTimeout(() => call('save', { id, edit: { title: m.title, goal: m.goal, notes: m.notes, questions: m.questions } }).catch(fail), 350); }
$('title').oninput = e => { if (M) { M.title = e.target.value; save(); } else draft = e.target.value; };
$('title').onkeydown = e => { if (e.key === 'Enter') e.target.blur(); };

function drawNotes() {
  $('mgoal').hidden = !M.goal; $('mgoal').textContent = M.goal;
  $('checks').replaceChildren(...M.questions.map(q => {
    const l = el('label', 'check' + (q.done ? ' done' : '')), c = el('input'); c.type = 'checkbox'; c.checked = q.done;
    c.onchange = () => { q.done = c.checked; l.classList.toggle('done', q.done); save(); }; l.append(c, el('span', '', q.text)); return l;
  }));
  $('noteList').replaceChildren(...(M.notes.length ? M.notes.map(n => {
    const r = el('div', 'jot' + (n.star ? ' starred' : '')), a = el('button', 'at', (n.star ? '★ ' : '') + (n.t != null ? clock(n.t) : '')), x = el('div', 'txt', n.text);
    a.onclick = () => jump(n.t); x.contentEditable = 'plaintext-only'; x.spellcheck = false;
    x.oninput = () => { n.text = x.textContent; save(); };
    x.onblur = () => { if (!n.text.trim()) { M.notes = M.notes.filter(o => o !== n); save(); drawNotes(); drawFlow(); } };
    const d = el('button', 'del', '✕'); d.type = 'button'; d.title = t('delNote'); d.setAttribute('aria-label', d.title); d.onclick = () => { const all = M.notes, m = M; M.notes = all.filter(o => o !== n); save(); drawNotes(); drawFlow(); toast(t('noteGone'), 6000, t('undo'), () => { if (M !== m) return; M.notes = [...M.notes, n].sort((a, b) => (a.t ?? 0) - (b.t ?? 0)); save(); drawNotes(); drawFlow(); }); };
    r.append(a, x, d); return r;
  }) : [el('p', 'note', t(live() ? 'noNotes' : 'noNotesDone'))]));
}
function addNote(text, at, star) {
  M.notes.push({ id: Math.random().toString(36).slice(2), t: at, text, ...(star && { star: true }) });
  M.notes.sort((a, b) => (a.t ?? 0) - (b.t ?? 0)); save(); drawNotes(); drawFlow(); $('notes').scrollTop = 1e9;
}
const jot = $('jotText');
jot.oninput = () => { if (noteFrom == null && jot.value) noteFrom = now; if (!jot.value) noteFrom = null; jot.style.height = 'auto'; jot.style.height = jot.scrollHeight + 2 + 'px'; };
jot.onkeydown = e => { if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); const v = jot.value.trim(); if (v) addNote(v, live() ? noteFrom ?? now : pos || null); jot.value = ''; jot.oninput(); } };
$('jot').onsubmit = e => e.preventDefault();
let starred = null;   // a star pressed mid-phrase takes the whole phrase once it is finished
function star() { if (!live()) return; const s = M.segments.at(-1); addNote(partial.them?.tr || partial.them?.text || s?.tr || s?.text || t('digest'), now, true); starred = partial.them ? M.notes.findLast(n => n.star) : null; $('k2').firstChild.animate([{ scale: 1 }, { scale: 1.3 }, { scale: 1 }], 220); }

/* ---------- conversation ---------- */
const partial = {};
const asksMe = s => s.who === 'them' && !M.importedFrom && /\?\s*$/.test(s.text) && s.text.split(/\s+/).length > 3;
function mark(p, text) {
  const q = $('find').value.trim().toLowerCase(), i = q ? text.toLowerCase().indexOf(q) : -1;
  if (i < 0) p.textContent = text; else p.replaceChildren(text.slice(0, i), el('mark', '', text.slice(i, i + q.length)), text.slice(i + q.length));
}
function fill(box, s) {
  const out = [], tr = s.tr && show !== 'orOnly';
  if (tr) { const p = el('p', 'tr'); mark(p, s.tr); out.push(p); }
  if (!tr || show === 'both') { const p = el('p', 'or'); mark(p, s.text); p.lang = s.lang || M.lang; out.push(p); }
  box.replaceChildren(...out);
}
const heads = (s, prev) => !prev || prev.who !== s.who || s.t - headAt > 45;
function row(s, head) {
  const r = el('div', `say ${s.who}${asksMe(s) && live() ? ' question' : ''}`), b = el('div'); r.dataset.id = s.id ?? ''; r.dataset.t = s.t; fill(b, s);
  if (head) { const h = el('div', 'who'); if (!M.importedFrom) h.append(t(s.who === 'me' ? 'srcMe' : 'srcThem')); h.append(el('time', '', clock(s.t))); r.append(h); }
  r.append(b); if (!live()) r.onclick = () => { if (!String(getSelection())) play(s.t); }; return r;
}
function drawFlow() {
  const f = $('flow'), top = f.scrollTop, q = $('find').value.trim().toLowerCase(), out = [], notes = [...M.notes]; let prev = null; headAt = 0;
  const put = n => out.push(el('div', 'flownote' + (n.star ? ' starred' : ''), (n.star ? '★ ' : '') + n.text));
  for (const s of M.segments) {
    if (q && !(s.text + ' ' + (s.tr || '')).toLowerCase().includes(q)) continue;
    while (!q && notes.length && (notes[0].t ?? 0) < s.t) { put(notes.shift()); prev = null; }
    const h = heads(s, prev); if (h) headAt = s.t; out.push(row(s, h)); prev = s;
  }
  if (!q) notes.forEach(put);
  if (!live() && !q) out.unshift(el('p', 'note', new Date(M.started * 1000).toLocaleString(S.ui, { day: 'numeric', month: 'long', year: 'numeric', hour: '2-digit', minute: '2-digit' }) + ', ' + clock(now) + ', ' + [...new Set([M.lang, ...M.segments.map(s => s.lang).filter(Boolean)])].map(langName).join(', ')));
  if (!M.segments.length || q && !out.length) out.push(el('p', 'note', t(q ? 'nothing' : live() ? 'listening' : 'noText')));
  f.replaceChildren(...out); drawPartial(); f.scrollTop = follow && live() ? f.scrollHeight : top;
}
function drawPartial() {
  if (!M) return;
  const f = $('flow'); f.querySelectorAll('.partial').forEach(x => x.remove());
  for (const w of ['me', 'them']) if (live() && partial[w]?.text) { f.querySelector(':scope > .note')?.remove(); const s = { who: w, t: partial[w].t ?? now, text: partial[w].text, tr: partial[w].tr }, r = row(s, heads(s, f.lastElementChild?.classList.contains('flownote') ? null : M.segments.at(-1))); r.classList.add('partial'); r.classList.remove('question'); f.append(r); }
  if (follow && live()) f.scrollTop = f.scrollHeight;
}
$('flow').onscroll = () => { const f = $('flow'), end = f.scrollHeight - f.scrollTop - f.clientHeight < 60; if (live()) { follow = end; $('latest').hidden = end; } };
$('latest').onclick = () => { follow = true; $('latest').hidden = true; $('flow').scrollTop = 1e9; };
function jump(at) {
  if (at == null) return; if (tab !== 'talk') { tab = 'talk'; draw(); } const rows = [...document.querySelectorAll('.say[data-id]')].filter(r => +r.dataset.t <= at + 1), r = rows.at(-1); if (!r) return;
  follow = false; r.scrollIntoView({ block: 'center', behavior: 'smooth' }); lit(r); setTimeout(() => r.classList.remove('lit'), 1800);
}
function lit(r) { document.querySelectorAll('.lit').forEach(x => x.classList.remove('lit')); r?.classList.add('lit'); }
async function play(at) { try { await call('play', { id: M.id, t: at }); playing = pos = at; keys(); } catch (e) { fail(e); } }

/* ---------- helper ---------- */
const RX = {
  task: /\b(i'?ll|we'?ll|i will|we will|you will|let'?s|next steps?|follow[- ]?up|get back to you|could you|can you (send|share|prepare|make|check)|please (send|share|prepare|check)|send (you|me|us)|deadline|agreed)\b|договорил|давай(те)?(?![а-яё])|нужно|надо |пришл|отправ|сделаю|сделаем|подготов|дедлайн|следующий шаг|\b(ich schicke|wir müssen|bitte|nächste schritt\w*|ik stuur|laten we|volgende stap)\b/i,
  num: /\d|\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|next (week|month)|montag|dienstag|mittwoch|donnerstag|freitag|morgen|maandag|dinsdag|woensdag|donderdag|vrijdag)\b|понедельник|вторник|сред[уаы](?![а-яё])|четверг|пятниц|суббот|воскресень|завтра|на следующей неделе/i,
};
const since = () => range === 'last5' ? Math.max(0, now - 300) : 0;
function drawSide() {
  if (tab !== 'side') return;
  $('sideTitle').textContent = t(live() ? 'missed' : 'digest');
  seg('range', ['last5', 'whole'], range, k => { range = k; $('ai').textContent = ''; drawSide(); });
  const from = since(), g = { kQuestions: [], kTasks: [], kNumbers: [] };
  for (const s of M.segments) { if (s.t + s.d < from) continue; if (asksMe(s)) g.kQuestions.push(s); else if (RX.task.test(s.text)) g.kTasks.push(s); else if (RX.num.test(s.text)) g.kNumbers.push(s); }
  const out = [];
  for (const k in g) if (g[k].length) { const d = el('div'); d.append(el('h2', '', t(k)), ...g[k].slice(-6).map(s => { const b = el('button', 'key'); b.append(el('time', '', clock(s.t)), show !== 'orOnly' && s.tr || s.text); b.onclick = () => jump(s.t); return b; })); out.push(d); }
  out.push(el('p', 'note', t(out.length ? 'kHow' : 'kNone'))); $('keys').replaceChildren(...out);
  if (!$('ai').dataset.busy && !$('ai').dataset.done) {
    if (ai === 'ready') { const b = el('button', '', t('aiBtn')); b.onclick = summarise; $('ai').replaceChildren(b); } else $('ai').replaceChildren(...(ai === 'disabled' ? [el('p', 'note', t('aiOff'))] : []));
  }
  const list = live() ? ['tReply', 'tSummary', 'tTasks', 'tOwn'] : ['tSummary', 'tTasks', 'tMail', 'tCoach', 'tOwn'];
  if (!$('tasks').contains(document.activeElement)) $('tasks').replaceChildren(...list.map(k => { const l = el('label'), r = el('input'); r.type = 'radio'; r.name = 'task'; r.checked = k === task; r.onchange = () => { task = k; $('barTask').textContent = t(k) + ' →'; $('own').hidden = k !== 'tOwn'; if (k === 'tOwn') $('own').focus(); }; l.append(r, t(k)); return l; }));
  $('own').hidden = task !== 'tOwn';
}
async function summarise() {
  const a = $('ai'); a.dataset.busy = 1; a.textContent = t('aiWait');
  try { a.textContent = await call('summary', { id: M.id, since: since() }); } catch (e) { a.textContent = ''; fail(e); }
  delete a.dataset.busy; a.dataset.done = 1; setTimeout(() => delete a.dataset.done, live() ? 60000 : 1e9);
}
document.querySelectorAll('[data-to]').forEach(b => b.onclick = async () => {
  const ask = task === 'tOwn' ? $('own').value.trim() : t('p' + task.slice(1)), prompt = ask + ' ' + t('inFile');
  if (!ask) { if (tab !== 'side') pick('side'); return $('own').focus(); }
  const a = b.dataset.to === 'claude' ? 'Claude' : 'ChatGPT'; toast(t('opening', { a }), 7000);
  try { const how = await call('send', { id: M.id, to: b.dataset.to, prompt, since: live() && range === 'last5' ? since() : 0 }); toast(t(how === 'file' ? 'sentFile' : 'copied', { a, app: a }), 9000); } catch (e) { fail(e); }
});
$('export').onclick = async () => { try { if (await call('export', { id: M.id, translation: show !== 'orOnly' })) toast(t('exported')); } catch (e) { fail(e); } };
$('reveal').onclick = () => call('reveal', { id: M.id });
$('delete').onclick = async () => { if (await confirmBox(t('confirmDelete'), t('yesDelete'))) try { clearTimeout(save.t); await call('delete', { id: M.id }); home(); } catch (e) { fail(e); } };

/* ---------- keys ---------- */
async function halt() { await call('stopPlay'); pos = 0; deck.head(0); count(now); }
function skip(d) { const at = M.segments.map(s => s.t), i = at.findLastIndex(x => x <= pos + .3), to = at[Math.max(0, Math.min(at.length - 1, d < 0 && pos - (at[i] ?? 0) > 2 ? i : i + d))]; if (to != null) play(to); }
$('kPrev').onclick = () => skip(-1);
$('kNext').onclick = () => skip(1);
$('kPause').onclick = () => live() ? call('pause', { on: !paused }) : call('stopPlay');
$('back').onclick = home;
deck.seek = f => { if (M && !live() && !$('kNext').disabled) play(f * now); };
async function stop() {
  if (busy || !live()) return;
  if (now > 30 && !await confirmBox(t('askStop', { d: clock(now) }), t('kStop'), t('keepOn'))) return;
  if (!live()) return;
  if (jot.value.trim()) { addNote(jot.value.trim(), noteFrom ?? now); jot.value = ''; jot.oninput(); }
  working(t('finishing')); clearTimeout(save.t);
  try { await call('save', { id: M.id, edit: { title: M.title, goal: M.goal, notes: M.notes, questions: M.questions } }); const m = await call('stop'); partial.me = partial.them = starred = null; working(''); if (m) enter(m, false); else home(); } catch (e) { working(''); fail(e); }
}
function alertBar(text, label, act) { popup(false); const a = $('alert'), b = el('button', '', label), x = el('button', '', '✕'); b.onclick = () => { a.hidden = true; act?.(); }; x.onclick = () => a.hidden = true; x.title = t('close'); a.replaceChildren(el('span', '', text), el('span', 'grow'), b, x); a.hidden = false; }

const on = {
  tab(p) { tabChange(p.title); },
  tick(p) { if (!live()) return; now = p.t; count(now); if (!paused) deck.levels(p.them, p.me); $('apps').style.setProperty('--ear', paused ? 0 : Math.min(1, Math.sqrt(p.them || 0) * 1.3).toFixed(2)); },
  partial(p) { if (!live()) return; const o = partial[p.who]; partial[p.who] = p.text ? { text: p.text, t: p.t, tr: o?.tr } : null; drawPartial(); },
  partialTr(p) { if (partial[p.who]) { partial[p.who].tr = p.text; drawPartial(); } },
  segment(p) {
    if (!live()) return; p.tr = partial[p.who]?.tr; partial[p.who] = null;
    if (starred && p.who === 'them') { starred.text = p.tr || p.text; starred.seg = p.id; save(); drawNotes(); }
    const i = M.segments.findLastIndex(s => s.t <= p.t) + 1; M.segments.splice(i, 0, p); $('flow').querySelector(':scope > .note')?.remove();
    if (i === M.segments.length - 1 && !$('find').value && !M.notes.some(n => n.t > p.t)) { document.querySelectorAll('.partial').forEach(x => x.remove()); const f = $('flow'), h = heads(p, f.lastElementChild?.classList.contains('flownote') ? null : M.segments.at(-2)); if (h) headAt = p.t; f.append(row(p, h)); drawPartial(); } else drawFlow();
    clearTimeout(on.side); on.side = setTimeout(drawSide, 600);
  },
  translated(p) { const s = M?.segments.find(s => s.id === p.id); if (!s) return; s.tr = p.tr;
    if (starred?.seg === p.id) { if (!$('noteList').contains(document.activeElement)) { starred.text = p.tr; save(); drawNotes(); drawFlow(); } starred = null; }
    const b = document.querySelector(`.say[data-id="${p.id}"] > div:last-child`); if (b) fill(b, s); if (follow && live()) $('flow').scrollTop = 1e9; },
  removed(p) { M.segments = M.segments.filter(s => !p.ids.includes(s.id)); drawFlow(); },
  paused(p) { paused = p.on; if (M) { deck.levels(0, 0); draw(); } },
  silent() { if (S.from === TAB) alertBar(t('silentTab'), 'Chrome', () => hear(chromium()?.id || '')); else if (S.from) alertBar(t('silentApp', { a: appName(S.from) }), t('wholeMac'), () => hear('')); else alertBar(t('silent'), t('openPrivacy'), () => call('privacy', { kind: 'system' })); },
  idle(p) { alertBar(t('idle', { m: p.minutes }), t('kStop'), stop); },
  async autostopped() { const id = M?.id; partial.me = partial.them = starred = null; if (id) enter(await call('open', { id }), false); toast(t('autostopped'), 15000); },
  installing(p) { if (live()) return toast(t('installing', { p: Math.round(p.p * 100) }), 60000); working(t('installing', { p: Math.round(p.p * 100) })); },
  importing(p) { working(t('importing', { p: Math.round(p.p * 100) })); $('deck').classList.add('turning'); deck.spin(3); },
  playing(p) {
    if (!M || live()) return;
    if (p.t < 0) { playing = false; if (pos > now - 1) pos = 0; keys(); return lit(null); }
    playing = pos = p.t; count(pos); deck.head(pos / Math.max(1, now)); if (!$('deck').classList.contains('turning')) keys();
    const r = [...document.querySelectorAll('.say[data-id]')].filter(x => +x.dataset.t <= p.t + .2).at(-1); if (r && !r.classList.contains('lit')) { lit(r); r.scrollIntoView({ block: 'nearest' }); }
  },
  error(p) { fail(p.code); },
};
window.kashaEvent = (name, p) => on[name]?.(p);

/* One list of shortcuts: the app sends them from its menu, the browser demo from the keyboard. */
function shortcut(k) {
  if ($('ask').open || tour.on) return;
  if (k === 'tour') { if (!live() && !busy) tour.start(); return; }
  if (k === 'star') star(); else if (k === 'lang') { const x = recent().find(l => l !== S.lang); if (x && !busy && mode !== 'review') tune({ lang: x }); } else if (k === 'record') live() ? stop() : record(); else if (k === 'pause') { if (!$('kPause').disabled) $('kPause').click(); }
  else if (k === 'find') { if (!$('lens').hidden) { $('find').hidden = false; $('find').focus(); } } else if (k === 'bigger') resize(1); else if (k === 'smaller') resize(-1); else if (k === 'normal') resize(0);
  else if (k === 'read') view({ read: !S.read }); else if (k === 'pin') $('pin').click(); else pick(TABS[mode][k - 1]);
}
on.menu = p => shortcut(p.k);
$('tourGo').onclick = () => tour.start();
document.addEventListener('keydown', e => {
  if (tour.on) return;
  if (e.key === 'Escape') { popup(false); if (!$('find').hidden && !$('ask').open) $('lens').click(); return; }
  if (e.key === ' ' && mode === 'review' && !e.target.closest('input,textarea,button,select,[contenteditable]')) { e.preventDefault(); if (playing !== false) call('stopPlay'); else if (!$('k2').disabled) play(pos); return; }
  const k = !native && e.metaKey && { d: 'star', в: 'star', l: 'lang', д: 'lang', f: 'find', а: 'find', '=': 'bigger', '+': 'bigger', '-': 'smaller', 0: 'normal', e: 'read', у: 'read', 1: 1, 2: 2, 3: 3 }[e.key]; if (k) { e.preventDefault(); shortcut(k); }
});

(async () => {
  const b = await call('boot'); S = b.settings; langs = b.languages; ai = b.ai; tabTitle = b.tab ?? null;
  if (S.from === TAB && tabTitle === null) S = await call('from', { id: '' });   // the tab was let go when Kasha closed
  $('folder').textContent = b.folder.replace(/^\/Users\/[^/]+/, '~'); if (S.pin) call('pin', { on: true });
  words(); deck.idle(); list(b.meetings); await fillApps(); packs();
  if (!S.tourSeen) tour.start();
})();
