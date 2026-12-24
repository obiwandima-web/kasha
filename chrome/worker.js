// A click on the icon starts or stops listening to the tab in front. The sound itself is handled in sound.js: a service worker has no audio.
const say = m => chrome.i18n.getMessage(m);
const page = async () => (await chrome.runtime.getContexts({ contextTypes: ['OFFSCREEN_DOCUMENT'] })).length > 0;

function show(state) {   // on, closed, failed or off
  chrome.action.setBadgeText({ text: { on: '●', closed: '!', failed: '!' }[state] || '' });
  chrome.action.setBadgeBackgroundColor({ color: '#ec6a18' }); chrome.action.setBadgeTextColor({ color: '#ffffff' });
  chrome.action.setTitle({ title: say({ on: 'stop', closed: 'closed', failed: 'failed' }[state] || 'start') });
}
async function stop(state) { if (await page()) await chrome.offscreen.closeDocument().catch(() => {}); show(state); }

async function click(tab) {
  if (await page()) {
    const now = await chrome.runtime.sendMessage({ to: 'sound', ask: 'tab' }).catch(() => null);
    await stop('off'); if (now === tab.id) return;   // same tab: that was "stop"; another tab: move over to it
  }
  try {
    await chrome.offscreen.createDocument({ url: 'sound.html', reasons: ['USER_MEDIA'], justification: 'Reads the sound of the chosen tab' });
    const stream = await chrome.tabCapture.getMediaStreamId({ targetTabId: tab.id });
    const r = await chrome.runtime.sendMessage({ to: 'sound', stream, tab: tab.id, title: tab.title || '' });
    if (r === 'on') show('on'); else await stop(r || 'failed');
  } catch (e) { console.warn('Kasha:', e); await stop('failed'); }
}
chrome.action.onClicked.addListener(click);
chrome.runtime.onMessage.addListener(m => { if (m.to === 'worker' && m.over) stop('off'); });
chrome.runtime.onStartup.addListener(() => show('off')); chrome.runtime.onInstalled.addListener(() => show('off'));
