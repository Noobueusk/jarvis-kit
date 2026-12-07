# Jarvis for Claude

A J.A.R.V.I.S.-style assistant layer for the **Claude desktop app** on macOS:

- **3D holographic orb** in the corner of the screen. It glows while Claude works, changes colour by state, and turns yellow and types out Claude's reply. You can drag it to spin it, ⌥-drag it to move it, scroll to resize it and double-click to reset it.
- **⌘J voice**: speak a command. It is transcribed on-device and sent to Claude without opening the window.
- **⌘T text box**: type to Claude from anywhere.
- **Spoken replies** with the Kokoro neural voice, which runs fully offline, plus an optional "Jarvis" effects layer.
- **/killswitch** stops Claude's running task and shuts the orb, voice and hotkeys down until **/launch**.
- An optional **J.A.R.V.I.S. personality** for Claude.

Requirements: macOS 13 or later, the Claude desktop app, and Apple Command Line Tools (the installer offers them).

## Install

```bash
git clone <this repo URL> jarvis-kit
cd jarvis-kit
./install.sh
```

Options:

- `--no-voice` uses the built-in Mac voice and skips the 480 MB voice download.
- `--no-persona` skips the personality block.
- `--yes` answers yes to every question without asking.

Then grant **Microphone**, **Speech Recognition** and **Accessibility** to *Claude Orb*. The installer tells you where. After that, restart the Claude app once.

### Or let Claude install it

Paste this repository's link into Claude Code (the Code tab of the Claude desktop app) and say **"install this"**. Claude follows [INSTALL_WITH_CLAUDE.md](INSTALL_WITH_CLAUDE.md).

## Use

| Key / command | Does |
|---|---|
| ⌘J | Talk. It sends after 1.2 s of silence. |
| ⌘T | Type a message. Enter sends it. |
| Esc | Cancel listening. |
| `/killswitch` | Stops the current task and shuts Jarvis down. |
| `/launch` | Brings Jarvis back. |

Voice settings are in `~/.claude/orb/voice.conf`:

- `kokoro_voice`: `am_michael`, `bm_george`, `bm_lewis`, `bm_daniel`…
- `speak`: `voice-only` or `always`
- `pitch`, `room`, `kokoro_effects`

Rebuild after editing the Swift sources:

```bash
~/.claude/orb/build.sh
```

## Uninstall

```bash
./uninstall.sh
```

This removes the hooks, the commands, the personality block and `~/.claude/orb`. A backup of your `settings.json` is kept.

## How it works

- `ClaudeOrb.app` is written in Swift with AppKit and SceneKit. It draws the orb, registers the hotkeys, and uses macOS Accessibility to put your message into the Claude app's prompt box and press Send.
- Claude Code **hooks** in `~/.claude/settings.json` write the orb state, speak replies (`speak.py`) and enforce the killswitch (`killhook.py`).
- Kokoro runs as a warm local server (`kokoro/kserver.py`), so speech starts in about 0.3 s.

## Credits

- Voice: [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) (Apache-2.0)
- [kokoro-onnx](https://github.com/thewh1teagle/kokoro-onnx) (MIT)

See NOTICE.
