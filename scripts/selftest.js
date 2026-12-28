// Drives the real window: list, open, search, notes, text size, playback, delete. Run through Kasha --selftest-app with KASHA_HOME set.
const w = ms => new Promise(r => setTimeout(r, ms)), out = [], ok = (n, c, x = '') => out.push((c ? 'PASS ' : 'FAIL ') + n + (x === '' ? '' : ' ' + JSON.stringify(x)));
try {
  for (let i = 0; i < 100; i++) { if (typeof S !== 'undefined' && S?.lang && langs?.length) break; await w(200); }   // the page is ready once boot has answered
  ok('native bridge', !!native);
  if (S.tourSeen) await tour.start(); await w(400); ok('tour opens on first launch', tour.on);
  for (let k = 0; k < 8; k++) { tour.go(1); await w(120); const b = document.querySelector('.memo').getBoundingClientRect(); if (b.top < 0 || b.bottom > innerHeight) ok('tour step ' + k + ' fits', false, [b.top, b.bottom]); }
  ok('tour reaches the end', tour.step === 8 && mode === 'review'); await tour.end(); await w(400); ok('tour closes and is remembered', !tour.on && S.tourSeen && !M);
  ok('nothing saved by the tour', (await call('list', { q: '' })).length === 1);
  ok('apps to listen to', apps.length > 2 && apps.some(a => a.id === 'us.zoom.xos'), apps.map(a => a.name));
  const one = apps.find(a => a.installed); await hear(one.id); await w(200); ok('picks one app', S.from === one.id && $('from').value === one.id, one.name); ok('its button is pressed', document.querySelector('#apps [aria-pressed=true]')?.dataset.app === one.id); await hear('off'); ok('call can be switched off', !S.system && !$('system').checked && !document.querySelector('#apps [aria-pressed=true]') && !!document.querySelector(`[data-app="${one.id}"]`)); document.querySelector('#apps button').click(); await w(300); ok('back to the whole Mac', S.from === '' && S.system && $('from').value === '');
  ok('Zoom has a button', !apps[0].installed || !!document.querySelector('[data-app="us.zoom.xos"]')); ok('Teams has a button', innerWidth < 380 || S.ui !== 'ru' || !!document.querySelector('[data-app="com.microsoft.teams2"]')); await hear('tab'); await w(200); ok('one tab: setup opens, source stays', $('tabHelp').open && S.from !== 'tab'); $('tabClose').click(); ok('buttons fit', $('apps').scrollWidth <= $('apps').clientWidth, [...document.querySelectorAll('#apps button')].map(b => b.textContent)); ok('home', mode === 'home', mode);
  const l = await call('list', { q: '' }); ok('list', l.length === 1, l.length);
  const word = l[0].first.split(/\s+/).find(x => x.length > 4).replace(/\W/g, '');
  ok('search hit', (await call('list', { q: word })).length === 1, word); ok('search miss', (await call('list', { q: 'zzqq' })).length === 0);
  ok('languages: the one in use comes first', $('lang').options[0].value === S.lang && $('lang').options.length === langs.length, [...$('lang').options].slice(0, 3).map(o => o.value));
  enter(await call('open', { id: l[0].id }), false); await w(300);
  ok('open', mode === 'review' && document.querySelectorAll('.say').length > 0, document.querySelectorAll('.say').length);
  addNote('native note', 3); $('title').value = 'Renamed'; $('title').oninput({ target: $('title') }); await w(700);
  const m = await call('open', { id: l[0].id }); ok('note and title saved', m.notes.some(n => n.text === 'native note') && m.title === 'Renamed');
  ok('lists are separate', M.notes !== M.questions && !M.questions.some(q => q.text === 'native note'));
  const size = S.fs; on.menu({ k: 'bigger' }); await w(300); ok('menu makes text larger', S.fs > size && getComputedStyle(document.querySelector('.say p')).fontSize === S.fs + 'px', S.fs);
  on.menu({ k: 'read' }); await w(300); ok('reading mode', S.read && getComputedStyle($('wave')).display === 'none', $('flow').clientHeight);
  on.menu({ k: 'read' }); on.menu({ k: 'normal' }); await w(400); ok('view restored', !S.read && S.fs === 16);
  await play(0); await w(1800); ok('playback moves', pos > .5, Math.round(pos * 10) / 10); await halt(); await w(200);
  on.menu({ k: 2 }); await w(100); ok('tabs from the menu', tab === 'notes'); on.menu({ k: 1 });
  await set({ ui: 'en' }); words(); draw(); await w(200); ok('English', $('k1').innerText.trim() === 'Record', $('k1').innerText.trim());
  ok('no sideways scroll', document.documentElement.scrollWidth <= innerWidth); await set({ ui: 'ru' });
  await call('delete', { id: l[0].id }); ok('delete', (await call('list', { q: '' })).length === 0);
} catch (e) { out.push('FAIL threw ' + (e?.message || e)); }
return out.join('\n');
