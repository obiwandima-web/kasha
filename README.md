<img src="docs/hero.webp" alt="Kasha: hears your call, writes it down, translates it live. A meeting notebook for Mac, shown as a pocket recorder with a live transcript.">

# Kasha

Kasha listens to your call, writes down both sides, translates while people are still talking, and ties your own notes to the minute you wrote them. Speech recognition and translation run on your Mac, so there is no account, no API key and no subscription.

[Install](#install) · [Listen to one Chrome tab](#one-chrome-tab) · [Your data](#your-data) · [Limits](#limits)

<table>
<tr>
<td width="340"><img src="docs/live.gif" width="320" alt="Animation: a German call is written down and translated into English word by word, one phrase is marked with a star"></td>
<td>

### During the call

**Read along in your language.** The translation appears in large type while the sentence is still being said, with the original below it.

**Switch languages mid-call.** Change what is spoken or what you read without stopping the recording. ⌘L jumps back to the previous language.

**See who is talking.** Your microphone and the call are recorded separately, so every phrase is marked "Me" or "Others". No bot joins the call.

**Listen only where you point it.** Choose Zoom, Teams, Chrome or another app, and nothing else your Mac plays gets recorded. One press switches to a different app, even in the middle of a recording.

**Keep what matters.** Type a note and it remembers its minute. The star, or ⌘D, marks the phrase you have just heard. An orange line shows a question meant for you.

</td>
</tr>
</table>

## Before, during and after

<table>
<tr><th width="33%">Prepare</th><th width="33%">Catch up</th><th width="33%">Hand over</th></tr>
<tr>
<td align="center"><img src="docs/before.webp" width="260" alt="Preparing a meeting: title, goal and questions"></td>
<td align="center"><img src="docs/helper.webp" width="260" alt="Helper: questions for you, agreements, dates and numbers from the last five minutes"></td>
<td align="center"><img src="docs/after.webp" width="260" alt="A finished meeting with its transcript and the Claude, ChatGPT and .md buttons"></td>
</tr>
<tr>
<td valign="top">Write down your goal and the questions you must not forget. They stay next to your notes during the call.</td>
<td valign="top">Got distracted? Helper lists the questions, agreements and dates from the last five minutes.</td>
<td valign="top">One button opens a new chat in Claude or ChatGPT with your request typed in and the meeting attached as a file.</td>
</tr>
</table>

Helper picks phrases by keywords, not with AI, so it is instant and works offline. For a real summary, use Claude or ChatGPT with the subscription you already have. This needs their Mac apps; in Claude the file opens as a new Cowork task. Without the apps Kasha opens the website and copies the text for you to paste with ⌘V.

## Made for reading

<table>
<tr><th width="33%">Reading mode</th><th width="33%">Notes</th><th width="33%">First launch</th></tr>
<tr>
<td align="center"><img src="docs/reading.webp" width="260" alt="Reading mode: only the translation, in large type"></td>
<td align="center"><img src="docs/notes.webp" width="260" alt="Notes with times and a checklist of questions"></td>
<td align="center"><img src="docs/tour.webp" width="260" alt="A hand-drawn chalk tour points at the app buttons"></td>
</tr>
<tr>
<td valign="top">⌘E gives almost the whole window to the conversation. ⌘+ and ⌘− change the text size.</td>
<td valign="top">Click the time of a note to jump to that moment.</td>
<td valign="top">A short chalk tour shows what is where. You can replay it from Settings.</td>
</tr>
</table>

Kasha can also:

- **transcribe files**: m4a, mp3, wav, ogg and mp4, including voice messages saved with the wrong extension;
- **search** through all your meetings;
- **play a meeting back** while the text follows along;
- **stay on top** of other windows;
- **save a meeting as Markdown.**

The interface is in English and Russian.

## Install

You need:

- a Mac with Apple silicon (M1 or later);
- **macOS 26 or later**;
- Apple's free Command Line Tools: `xcode-select --install`.

```bash
git clone https://github.com/obiwandima-web/kasha.git kasha-app
```
```bash
./kasha-app/scripts/install.sh
```

The script builds the app in about two minutes, puts it into Applications, adds a shortcut to the Desktop and opens it. On the first recording macOS asks for access to the microphone and to system audio, and downloads the languages you picked. After that Kasha works offline.

To update, quit Kasha and run:

```bash
cd ~/kasha-app && git pull && ./scripts/install.sh
```

The folder is called `kasha-app` on purpose: Kasha keeps your recordings in `~/Kasha`, and to a Mac `kasha` and `Kasha` are the same folder. If you installed an earlier version into `~/kasha`, your recordings are in there too, so do not delete it.

<details>
<summary>Why the build creates a certificate</summary>

macOS ties permissions to an app's signature. Without a permanent signature every update would lose access to the microphone and system audio. The first build therefore creates a signing certificate that stays on your Mac, in `~/Library/Application Support/Kasha/signing`. If you delete that folder, macOS will ask for the permissions again.

</details>

## One Chrome tab

<table>
<tr>
<td>

macOS only gives out a browser's sound as a whole, with all its tabs. To record a single tab, Kasha comes with a small extension. You set it up once:

1. In Kasha choose **More → One Chrome tab** and open the extensions page.
2. Turn on **Developer mode** there.
3. Drag the folder **Kasha for Chrome**, which Kasha shows you, onto that page.

Then press the Kasha icon on the tab with the call. Kasha switches to that tab at once, and a second press lets it go.

The extension should also work in Edge, Brave, Arc and other Chrome-based browsers. Safari is not supported. The sound goes straight from the extension to the app and never leaves your Mac.

</td>
<td width="320"><img src="docs/tab.webp" width="300" alt="The setup steps for one Chrome tab inside Kasha"></td>
</tr>
</table>

## Languages

- **Best quality:** English, German, French, Spanish, Italian, Portuguese, Japanese, Korean, Chinese.
- **Simpler, without punctuation:** Russian, Dutch, Polish, Ukrainian and about twenty more.

Translation covers the pairs that macOS supports.

## Your data

Every meeting is a plain folder in `~/Kasha` with `meeting.md`, `meeting.json` and the audio. Kasha has no server. Your text leaves the Mac only when you press Claude or ChatGPT yourself.

**Tell people you are recording.** In many countries the law requires it.

## Claude Code skill

Copy `skill/kasha-meetings` into `~/.claude/skills/`, then ask Claude Code things like "what did we agree on in my last meeting?".

## Limits

- This is an early version, tested on one Mac (M1, macOS 26.5). It has not been tried in every app it lists.
- "Others" is one voice: Kasha does not tell several people on their side apart.
- Without headphones the microphone also hears the call. Kasha removes the repeats, but headphones are more reliable.
- With "Mac" selected, everything the Mac plays gets recorded, so pause your music.
- One spoken language at a time. Kasha does not detect a change by itself: pick the new language or press ⌘L. A word said at that very moment can get lost.
- Summaries inside the app need Apple Intelligence turned on.

If something does not work, please [open an issue](https://github.com/obiwandima-web/kasha/issues) and name your macOS version and the call app.

## Under the hood

- `Sources/`: Swift for system audio, the microphone, speech recognition, translation and storage. It only uses Apple frameworks.
- `ui/`: the interface in plain HTML, CSS and JavaScript. Serve this folder from any local web server to try it with a made-up call.
- `chrome/`: the extension. It sends sound to `127.0.0.1` only, and Kasha accepts connections from this extension alone.
- `scripts/`: build, signing, install, icon and self-test.

<details>
<summary>Run the tests</summary>

The whole pipeline from two audio files, without a microphone:

```bash
./scripts/build.sh && ./build/Kasha.app/Contents/MacOS/Kasha --selftest them.wav me.wav en-US ru 30
```

`scripts/selftest.js` checks the real window: list, search, notes, playback, delete. Run it with `--selftest-app scripts/selftest.js`, and point `KASHA_HOME` to a scratch folder that holds one meeting.

</details>

Built with [Claude Code](https://claude.com/claude-code). [MIT license](LICENSE).
