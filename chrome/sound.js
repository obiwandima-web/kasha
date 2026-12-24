// Plays the tab on as usual and sends a copy to Kasha, which listens on this Mac only.
const KASHA = 'ws://127.0.0.1:47831';
let tab = null, media, audio, socket;

const connect = () => new Promise((yes, no) => {
  const s = new WebSocket(KASHA), t = setTimeout(() => { s.close(); no(); }, 3000);
  s.binaryType = 'arraybuffer'; s.onopen = () => { clearTimeout(t); yes(s); }; s.onerror = () => { clearTimeout(t); no(); };
});
async function begin(m) {
  try { socket = await connect(); } catch { return 'closed'; }
  try {
    media = await navigator.mediaDevices.getUserMedia({ audio: { mandatory: { chromeMediaSource: 'tab', chromeMediaSourceId: m.stream } }, video: false });
    audio = new AudioContext(); const from = audio.createMediaStreamSource(media);
    from.connect(audio.destination);   // a captured tab goes quiet unless it is played on
    await audio.audioWorklet.addModule('copy.js');
    const copy = new AudioWorkletNode(audio, 'copy', { numberOfOutputs: 0 }); from.connect(copy);
    socket.send(JSON.stringify({ title: m.title, rate: audio.sampleRate }));
    copy.port.onmessage = e => { if (socket.readyState === 1 && socket.bufferedAmount < 2e6) socket.send(e.data); };
    socket.onclose = over; media.getAudioTracks()[0].onended = over; tab = m.tab;
    return 'on';
  } catch (e) { console.warn('Kasha:', e); media?.getTracks().forEach(t => t.stop()); socket.close(); return 'failed'; }
}
// Kasha was closed or the tab is gone. The worker closes this page, and the tab plays normally again.
function over() { media.getTracks().forEach(t => t.stop()); socket.onclose = null; socket.close(); chrome.runtime.sendMessage({ to: 'worker', over: true }).catch(() => {}); }

chrome.runtime.onMessage.addListener((m, _, reply) => {
  if (m.to !== 'sound') return;
  if (m.ask) return reply(tab);
  begin(m).then(reply); return true;
});
