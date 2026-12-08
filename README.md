<div align="center">

<img src="docs/hero.png" alt="Jarvis orb" width="720">

# Jarvis for Claude

**A holographic voice assistant for the Claude desktop app on macOS.**

Talk to Claude with ⌘J, type to it with ⌘T, and hear it answer. A 3D orb in the corner of your screen shows what Claude is doing.

![macOS](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SceneKit-orange?logo=swift)
![Voice](https://img.shields.io/badge/voice-offline%20Kokoro-00bcd4)
![Claude](https://img.shields.io/badge/works%20with-Claude%20desktop-d97757)

[Features](#-features) · [Install](#-install) · [Permissions](#-permissions) · [Usage](#-usage) · [Customize](#-customize) · [Troubleshooting](#-troubleshooting) · [Uninstall](#-uninstall)

</div>

---

## ✨ Features

| | |
|---|---|
| 🔵 **3D holographic orb** | A SceneKit energy sphere with orbit rings and plasma veins. Its colour changes with Claude's state: working, using tools, waiting for you, or replying. |
| 🖐️ **Grab it** | Drag to spin it in 3D. ⌥-drag to move it anywhere. Scroll or pinch to resize it. ⌥-double-click to reset it. |
| 🖥️ **Full-screen 3D HUD** | Double-click the orb for a cinematic J.A.R.V.I.S. display: a 3D orb in gyroscope rings over a glowing holographic floor, with a camera that tilts as you move the mouse. It has a live status line, a replies panel, a text box and a mic button. |
| 🎛️ **HUD control deck** | Every feature in one place. **Systems**: live CPU, memory, battery, and the state of the voice, Discord bot and orb. **Voice**: mute, pick a voice, switch the AI effect, test it. **Orb**: show or hide it, choose when the reply panel opens, switch to a dark filming wallpaper. **Discord**: leave the call, restart the bot. **Tools**: talk, type, text a reply to your phone, plus a shortcut cheat sheet. A hold-to-engage killswitch sits at the bottom. |
| 🎨 **Themes** | Jarvis blue, Iron Man red and gold, Stealth white, and Ultron purple. Ultron renames everything to U.L.T.R.O.N. Switch from the HUD or by voice ("ultron theme"). |
| 👂 **"Hey Jarvis" wake word** | Optional. Say "Jarvis" and then your command, no keys needed. Recognition runs on your Mac. |
| 🌊 **Voice-reactive orb** | The orb and HUD pulse with your real voice while you talk and with Jarvis's voice while he answers. |
| 🗣️ **Voice commands** | Handled instantly on your Mac: "filming mode", "work mode", "back to normal", "… protocol" (party, lockdown, stealth, override, clean slate, or any name), "what's on my screen", "briefing", "iron man theme". |
| ☀️ **Morning briefing** | Weather, today's calendar and battery, shown on the HUD and spoken at a time you choose. |
| 🚀 **Startup sequence** | Optional. At login the HUD boots with a systems check and Jarvis greets you with your briefing. |
| 🕐 **HUD widgets** | Clock, weather, your next event, and now playing (Music or Spotify) with controls. |
| ✋ **Hand gestures** | Optional, camera. While the HUD is open: swipe to change tabs, move your hand to steer the 3D view, pinch to talk. |
| 👋 **Welcome-back greeting** | Optional, camera. When you've been away for 5+ minutes and sit back down, Jarvis welcomes you back. |
| 📊 **System vitals** | Six animated 3D gauges in the HUD: CPU, memory, thermal state, battery, network speed and storage. Warns you when storage runs low, clears app caches in one click (or by saying *"clean up storage"*), and can do it automatically once a month. Ask *"system status"* for a spoken report. |
| 🗣️ **Spoken summaries** | When Jarvis talks, on your Mac, in Discord calls or in voice notes, he says a short summary: the headline, what it covers and any question for you. The full reply stays on screen, and in a call it's sent to your DMs. Switch to full replies in the HUD's VOICE tab. |
| 🎧 **Whisper voice recognition** | Optional. Local Whisper (free, open source) transcribes your Discord voice notes and call speech. It's far better than Apple's recogniser with accents and poor call audio. Install with `sh ~/.claude/orb/whisper/install-whisper.sh` (~500 MB). It runs only on your Mac, and Apple's recogniser is the fallback. |
| 🔘 **Menu bar icon** | A small orb in your menu bar. Use it to hide or show the orb, or to open the HUD. |
| 🎙️ **⌘J voice commands** | Press ⌘J and speak. Speech is transcribed on your Mac and sent to Claude automatically. You don't need to open the window. |
| ⌨️ **⌘T quick text** | A floating text box that sends straight to Claude from any app. |
| 💬 **Reply panel** | When you message Claude with ⌘T, the orb turns yellow and types out its answer. Type `/remove reply` to close it. |
| 🗣️ **Natural voice** | [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M) neural text-to-speech, 100% offline. Speech starts in about 0.3 s, with an optional "AI" voice effect. |
| 🛑 **Killswitch** | `/killswitch` stops Claude's running task and shuts everything down. `/launch` brings it back. |
| 📱 **Discord (optional)** | Chat with Jarvis from your phone: text, voice messages, or a live voice conversation in a voice channel. See **[docs/DISCORD.md](docs/DISCORD.md)**. |
| 🎩 **J.A.R.V.I.S. persona** | Optional. Claude answers calmly, concisely, with dry wit, and calls you "sir". |


### 🔒 Privacy of the optional features

- **Wake word:** while it's on, the microphone is open (macOS shows the orange mic dot). Speech is recognised on your Mac and nothing is recorded or saved.
- **Discord voice clips:** your last 10 voice clips and their transcripts are kept in `~/.claude/orb/discord-voice-recent/` (the last 5 unclear ones in `discord-voice-failed/`), and Whisper logs what it heard to `~/.claude/orb/whisper/server.log`. These are only for checking misheard words. They stay on your Mac, and you can delete them any time.
- **Cache cleanup:** only empties `~/Library/Caches` and `~/Library/Logs`, which apps rebuild on their own. It never touches your documents, downloads, photos or the Trash. Monthly auto-cleanup is off until you switch it on, and it waits until you've stepped away from the Mac.
- **Camera (gestures, welcome-back):** the camera runs only while the HUD is open with gestures on, or while you're away with the greeting on. Frames are analysed on your Mac and never saved. It only detects *a* face, it doesn't identify anyone.
- **Weather** comes from wttr.in, which estimates your city from your IP address.
- **"What's on my screen"** saves a screenshot in `~/.claude/orb/screens` (the last 5 are kept) and gives Claude its path.
- Everything is **off by default** except the voice-reactive orb, themes and widgets. Turn things on in the HUD's **AUTO** and **TODAY** tabs.

You can also script any voice command: `echo "filming mode" > ~/.claude/orb/jarvis-cmd`.

---

## 📋 Requirements

- A Mac running **macOS 13 Ventura or newer**. Apple Silicon or Intel.
- The **Claude desktop app** ([claude.ai/download](https://claude.ai/download)), signed in.
- **Apple Command Line Tools.** The installer offers to install them if they're missing.
- About **600 MB** free for the neural voice. This is optional: use `--no-voice` to skip it.

---

## 🚀 Install

### Option A: let Claude install it (easiest)

1. Open the **Claude desktop app** and go to the **Code** tab.
2. Paste this repository's link and say:
   > **install this**
3. Claude checks your Mac and asks you two quick questions. It then installs everything and walks you through the permissions.

   Or copy the ready-made prompt in **[PROMPT.md](PROMPT.md)**. It spells out every step for Claude.

### Option B: download and double-click

1. Download **[Jarvis-Kit-macOS.zip](https://github.com/Noobueusk/jarvis-kit/releases/latest/download/Jarvis-Kit-macOS.zip)** from the [latest release](https://github.com/Noobueusk/jarvis-kit/releases/latest) and unzip it.
2. Double-click **Install Jarvis.command**.
3. macOS will probably say it can't verify the file, because it isn't from the App Store. Click **Done**, then open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to "Install Jarvis.command". Double-click it again.
4. A Terminal window opens and walks you through the install.

### Option C: Terminal

```bash
git clone https://github.com/Noobueusk/jarvis-kit.git jarvis-kit
cd jarvis-kit
./install.sh
```

The installer then:
1. checks for Apple's build tools,
2. copies Jarvis to `~/.claude/orb`,
3. downloads the Kokoro voice and checks it against a known checksum,
4. adds Jarvis's hooks to `~/.claude/settings.json` (your settings are **backed up first** and your own hooks are kept),
5. asks whether you want the J.A.R.V.I.S. personality,
6. builds and starts the orb.

**Installer options**

| Flag | What it does |
|---|---|
| `--no-voice` | Skip the 480 MB neural voice and use the built-in Mac voice |
| `--no-persona` | Don't add the J.A.R.V.I.S. personality |
| `--no-launch` | Install without starting the orb |
| `--yes` | Answer yes to every question |
| `--discord` | Also install the optional Discord bot ([setup guide](docs/DISCORD.md)) |

---

## 🔐 Permissions

macOS asks for these once. Everything stays on your Mac.

1. **Accessibility** lets Jarvis type into Claude and press Send for you.
   1. Open **System Settings → Privacy & Security → Accessibility**.
   2. Click **+**, then press **⌘⇧G** and enter `~/.claude/orb/ClaudeOrb.app`.
   3. Switch **Claude Orb** on.
2. **Microphone** and **Speech Recognition** pop up the first time you press **⌘J**. Click **Allow** on both.
3. **Restart the Claude app** once, so it loads the new hooks.

> ✅ **Test it:** press **⌘T**, type `hello`, and press **Enter**. The orb should glow, and then Claude's reply appears on it.

---

## 🎮 Usage

| Shortcut | Action |
|---|---|
| **⌘J** | Start talking. It sends after 1.2 s of silence. |
| **⌘T** | Open the text box. **Enter** sends, **Esc** closes. |
| **Esc** | Cancel listening |
| `/killswitch` | Stop Claude's current task and shut Jarvis down |
| `/launch` | Bring Jarvis back online |
| `/remove reply` | Close the yellow reply box |
| **Double-click the orb** | Open the full-screen HUD. Double-click the background or press **Esc** to close it. |
| **Menu bar orb** | **Hide Orb** / **Show Orb** / **Open Full-Screen HUD** |

You can also say **"kill switch"** after ⌘J.

**Orb colours**

| Colour | Meaning |
|---|---|
| 🔵 Cyan | Working |
| 🟢 Green | Listening to you (⌘J) |
| 🟠 Amber | Controlling the computer |
| 🟣 Purple | Waiting for you (a permission or a question) |
| 🟡 Yellow | Showing a reply |

**Orb controls:** drag to spin · ⌥-drag or drag the label to move · scroll or pinch to resize · double-click for the HUD · ⌥-double-click to reset.

**Full-screen HUD:** type in the box at the bottom and press **Enter**, or click 🎙 to talk. Your messages and Claude's replies appear in the panel on the right, and the control deck on the left runs every other feature. Scripts can toggle it too: `touch ~/.claude/orb/open-hud`, which is handy for screen recordings.

---

## 🎛️ Customize

Edit `~/.claude/orb/voice.conf`. Changes apply on the next reply.

```ini
speak=voice-only        # voice-only = speak only after ⌘J · always = speak every reply
engine=kokoro           # kokoro (neural) or local (Mac voice)
kokoro_voice=am_michael # also: am_fenrir, am_puck, bm_george, bm_lewis, bm_daniel, bm_fable
kokoro_speed=1.05
kokoro_effects=on       # the "AI" edge on the voice
pitch=-320              # lower = deeper (in cents)
room=4                  # echo amount, 0-100
show=orb-only           # orb-only = yellow reply box only after ⌘T · always = after every reply
imessage_to=            # optional: your number, so Claude can text you with ~/.claude/orb/textme.sh
```

**Keep the orb on screen:** by default the orb hides while Claude is idle. Click the menu bar orb and choose **Show Orb** to keep it up; **Hide Orb** hides it completely.

To turn speech off without uninstalling, run `touch ~/.claude/orb/voice-off`. Delete that file to turn speech back on.

If you change the Swift source in `~/.claude/orb/src`, rebuild with:

```bash
~/.claude/orb/build.sh
```

---

## 🧰 Troubleshooting

<details>
<summary><b>⌘J / ⌘T messages don't send</b></summary>

- Check that **Claude Orb** is switched on under **Accessibility**. If it is already on, remove it and add it again; rebuilding re-signs the app.
- The Claude app must be running. It can be in the background or on another desktop.
- If Claude is busy, the orb shows **CLAUDE BUSY – WILL SEND NEXT** and sends once Claude finishes.
- If sending fails, your message is kept on the clipboard so you can paste it yourself.

</details>

<details>
<summary><b>The orb never appears</b></summary>

- Run `pgrep -x ClaudeOrb`. If nothing prints, run `open ~/.claude/orb/ClaudeOrb.app`.
- Check that the killswitch isn't on: send `/launch`.
- Restart the Claude app so the hooks load.

</details>

<details>
<summary><b>No voice</b></summary>

- Voice replies only follow ⌘J commands by default. Set `speak=always` to hear every reply.
- Make sure `~/.claude/orb/voice-off` doesn't exist.
- If Kokoro failed to install, set `engine=local` to use the Mac voice, or re-run `./install.sh`.

</details>

<details>
<summary><b>Build error: "SDK is not supported by the compiler"</b></summary>

`build.sh` picks a compatible SDK automatically. If it still fails, update the tools by running:

```bash
softwareupdate --list
```

and install **Command Line Tools**.

</details>

---

## 🗑️ Uninstall

```bash
./uninstall.sh
```

This removes the orb, the hooks, the slash commands and the persona block. Your `settings.json` backups are kept.

---

## ⚙️ How it works

```
 ⌘J / ⌘T / HUD ──► ClaudeOrb.app ──(Accessibility)──► Claude desktop app
                  ▲                                     │
                  │ state file                          │ Claude Code hooks
                  └──── orb.sh ◄── settings.json ◄──────┘
                                       │
                                       └─► speak.py ──► Kokoro server ──► 🔊
```

- **`ClaudeOrb.app`** (Swift, AppKit and SceneKit) draws the orb, handles the hotkeys and on-device speech recognition, and puts your message into Claude's prompt box.
- **Hooks** tell the orb what Claude is doing, read replies aloud, and enforce the killswitch.
- **`kokoro/kserver.py`** keeps the voice model warm and streams speech one sentence at a time.
- **`hud/index.html`** is the full-screen HUD, shown in a WebKit window that the orb feeds live state into.
- **`discord/bot.py`** (optional) bridges Discord to the orb: messages go into Claude, and replies come back as text, voice messages or speech in a call.

---

## 📄 Credits

- Voice model: [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) by hexgrad (Apache-2.0)
- [kokoro-onnx](https://github.com/thewh1teagle/kokoro-onnx) by thewh1teagle (MIT)

See [NOTICE](NOTICE). This is an independent project, not affiliated with Anthropic or Marvel.

## 📄 License

MIT, see [LICENSE](LICENSE). Third-party parts that the installer downloads keep their own licences; see [NOTICE](NOTICE).
