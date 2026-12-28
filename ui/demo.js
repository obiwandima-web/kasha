/* Browser demo: a made-up call, so the page can be tried without the app. Never used inside the app. */
const demo = { s: { ui: (navigator.language || '').startsWith('ru') ? 'ru' : 'en', lang: 'en-US', target: 'ru', mic: true, system: true, keepAudio: true, showTr: true, pin: false, fs: 16, read: false, hideOr: false, consentSeen: true, from: '', recent: '', tourSeen: !location.search.includes('tour') }, all: [], m: null, t: 0, i: 0, on: true };
const LINES = [
  ['them', 'Hi, thanks for making time today.', 'Привет, спасибо, что нашли время сегодня.'],
  ['me', 'Of course, happy to finally talk.', 'Конечно, рад наконец поговорить.'],
  ['them', 'So we are a team of twelve, and we want to relaunch the whole site before spring.', 'Итак, нас двенадцать человек, и мы хотим перезапустить весь сайт до весны.'],
  ['them', 'Have you worked on something of that size before?', 'Вы уже работали над чем-то такого масштаба?'],
  ['me', 'Yes, last year I redesigned a museum site with about two hundred pages.', 'Да, в прошлом году я переделал сайт музея примерно на двести страниц.'],
  ['them', 'Great. Let’s start with the home page, and I will send you the brand files by Thursday.', 'Отлично. Начнём с главной страницы, а файлы бренда я пришлю до четверга.'],
  ['them', 'The budget for the first stage is four thousand euros.', 'Бюджет первого этапа — четыре тысячи евро.'],
  ['them', 'Could you show us two directions at the end of January?', 'Сможете показать нам два направления в конце января?'],
];
async function demoCall(cmd, a) {
  const d = demo, copy = x => JSON.parse(JSON.stringify(x)), ev = (n, p) => kashaEvent(n, p);
  switch (cmd) {
    case 'boot': return { settings: copy(d.s), languages: ['en-US', 'en-GB', 'de-DE', 'fr-FR', 'es-ES'].map(id => ({ id, best: true })).concat(['ru-RU', 'nl-NL'].map(id => ({ id, best: false }))), meetings: [], ai: 'disabled', folder: '~/Kasha' };
    case 'settings': Object.assign(d.s, a.values); return copy(d.s);
    case 'apps': return [['us.zoom.xos', 'Zoom', 1, 1], ['com.microsoft.teams2', 'Microsoft Teams', 0, 0], ['com.google.Chrome', 'Google Chrome', 1, 1, 1], ['com.apple.Safari', 'Safari', 1, 0, 1], ['com.apple.FaceTime', 'FaceTime', 1, 0], ['com.tdesktop.Telegram', 'Telegram', 1, 1]].map(([id, name, installed, open, browser]) => ({ id, name, installed: !!installed, open: !!open, browser: !!browser }));
    case 'tabFolder': case 'tabPage': window.demoTab = cmd; return;
    case 'from': d.s.from = a.id; return copy(d.s);
    case 'status': return { speech: true, translation: 'ready' };
    case 'list': return d.all.filter(m => !a.q || JSON.stringify(m).toLowerCase().includes(a.q.toLowerCase())).map(m => ({ ...m, notes: m.notes.length, first: m.segments[0]?.text, hit: '' }));
    case 'open': return copy(d.all.find(m => m.id === a.id));
    case 'source': d.s[a.who === 'me' ? 'mic' : 'system'] = a.on; return;
    case 'play': clearInterval(d.player); d.at = a.t; d.player = setInterval(() => { d.at += .25; if (d.at > d.all.find(m => m.id === a.id).duration) return demoCall('stopPlay'); ev('playing', { t: d.at }); }, 250); return;
    case 'stopPlay': if (d.player) { clearInterval(d.player); d.player = 0; ev('playing', { t: -1 }); } return;
    case 'start':
      d.m = { id: 'demo' + d.all.length, title: a.title, goal: a.goal, lang: a.lang, target: a.target, started: Date.now() / 1000, duration: 0, status: 'live', notes: [], questions: a.questions.map(text => ({ text, done: false })), segments: [], audio: ['demo'] };
      d.t = 0; d.i = 0; d.on = true; clearInterval(d.timer); let k = 0;
      d.timer = setInterval(() => {
        if (!d.on) return; d.t += .12; const l = LINES[d.i % LINES.length], w = l[1].split(' '), wr = l[2].split(' ');
        ev('tick', { t: d.t, them: l[0] === 'them' ? Math.random() * .5 : 0, me: l[0] === 'me' ? Math.random() * .5 : 0 });
        if (++k % 3) return; const n = k / 3;
        if (n <= w.length) { ev('partial', { who: l[0], text: w.slice(0, n).join(' '), t: d.t }); ev('partialTr', { who: l[0], text: wr.slice(0, Math.ceil(n / w.length * wr.length)).join(' ') }); }
        else { const s = { id: ++d.i, who: l[0], t: d.t - n * .36, d: n * .36, text: l[1] }; d.m.segments.push(s); ev('segment', copy(s)); setTimeout(() => { s.tr = l[2]; ev('translated', { id: s.id, tr: l[2] }); }, 120); k = -3; }
      }, 120); return copy(d.m);
    case 'tune': window.demoTune = a; return new Promise(r => setTimeout(r, 300));
    case 'pause': d.on = !a.on; ev('paused', { on: a.on }); return;
    case 'stop': clearInterval(d.timer); d.m.duration = d.t; d.m.status = 'done'; d.all.unshift(d.m); return copy(d.m);
    case 'save': Object.assign([d.m, ...d.all].find(m => m?.id === a.id), copy(a.edit)); return;
    case 'delete': d.all = d.all.filter(m => m.id !== a.id); return;
    case 'send': window.demoSent = a; return 'file';
    case 'import': throw 'file';
    default: return null;
  }
}
