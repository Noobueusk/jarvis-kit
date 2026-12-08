#!/bin/bash
# Jarvis for Claude — installer (macOS).
#   ./install.sh               full install (asks before adding the Jarvis persona)
#   ./install.sh --yes         answer yes to every question
#   ./install.sh --no-voice    skip the Kokoro neural voice (~480 MB); uses the built-in Mac voice
#   ./install.sh --no-persona  don't add the Jarvis personality to ~/.claude/CLAUDE.md
#   ./install.sh --no-launch   install but don't start the orb
#   ./install.sh --discord     also set up the optional Discord bot (chat, voice messages, voice calls)
#   ./install.sh --whisper     also install Whisper speech recognition (~500 MB, much better with accents and calls)
set -e
KIT="$(cd "$(dirname "$0")" && pwd)"
D="$HOME/.claude/orb"
YES=0; VOICE=1; PERSONA=ask; LAUNCH=1; DISCORD=0; WHISPER=0
for a in "$@"; do case "$a" in
  --yes|-y) YES=1 ;; --no-voice) VOICE=0 ;; --no-persona) PERSONA=0 ;; --no-launch) LAUNCH=0 ;; --discord) DISCORD=1 ;; --whisper) WHISPER=1 ;;
  *) echo "unknown option $a"; exit 1 ;; esac; done
say_step() { printf '\n\033[1;36m▸ %s\033[0m\n' "$1"; }
ask() { [ $YES = 1 ] && return 0; read -r -p "$1 [Y/n] " r; [ -z "$r" ] || [ "$r" = y ] || [ "$r" = Y ]; }

[ "$(uname)" = Darwin ] || { echo "Jarvis needs macOS."; exit 1; }
say_step "Checking tools"
if ! xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 || ! command -v swiftc >/dev/null; then
  echo "Apple's Command Line Tools are needed to build the orb. Starting their installer…"
  xcode-select --install 2>/dev/null || true
  echo "When that finishes, run ./install.sh again."; exit 1
fi
[ -d "/Applications/Claude.app" ] || echo "Note: the Claude desktop app wasn't found in /Applications. ⌘J/⌘T send messages into it, so install it from claude.ai/download."

say_step "Installing files to $D"
pgrep -x ClaudeOrb >/dev/null && pkill -x ClaudeOrb || true
mkdir -p "$D/src" "$D/bin" "$D/kokoro" "$D/hud" "$D/discord" "$HOME/.claude/commands"
cp "$KIT"/orb/src/* "$D/src/"
for f in build.sh orb.sh killswitch.sh killhook.py speak.py summary.py turn.py kokorosay.py fishsay.py textme.sh discordme.sh hud-action.sh hud-status.py make-sfx.py selftest.py; do cp "$KIT/orb/$f" "$D/"; done
cp -R "$KIT"/orb/hud/. "$D/hud/"
cp "$KIT"/orb/discord/*.py "$KIT"/orb/discord/*.sh "$D/discord/"; chmod +x "$D"/discord/*.sh
cp "$KIT"/orb/kokoro/*.py "$D/kokoro/"
mkdir -p "$D/whisper"; cp "$KIT"/orb/whisper/*.py "$KIT"/orb/whisper/*.sh "$D/whisper/"
[ -f "$D/voice.conf" ] && echo "Keeping your existing voice.conf" || cp "$KIT/orb/voice.conf" "$D/"
chmod +x "$D"/*.sh "$D"/*.py
rm -f "$D/killed"; printf idle > "$D/state"
chmod -R go-rwx "$D"     # Jarvis's folder is private to your user (replies, logs, bot token)
cp "$KIT"/commands/*.md "$HOME/.claude/commands/"

if [ $VOICE = 1 ]; then
  say_step "Setting up the Kokoro neural voice (one-time download, ~480 MB)"
  K="$D/kokoro"; base=https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0
  for f in kokoro-v1.0.onnx voices-v1.0.bin; do
    if [ ! -s "$K/$f" ]; then
      curl -fL --progress-bar -o "$K/$f.part" "$base/$f" && mv "$K/$f.part" "$K/$f" || rm -f "$K/$f.part"
    fi
  done
  check() { [ "$(shasum -a 256 "$K/$1" | cut -d' ' -f1)" = "$2" ]; }
  if ! check kokoro-v1.0.onnx 7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5 || \
     ! check voices-v1.0.bin  bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d; then
    echo "Voice model download failed its checksum; removing it. Re-run ./install.sh to retry."; rm -f "$K"/*.onnx "$K"/voices-v1.0.bin; VOICE=0
  fi
fi
get_uv() {
  K="$D/kokoro"; UV=$(command -v uv || true)
  [ -z "$UV" ] && [ -x "$K/uv/uv" ] && UV="$K/uv/uv"
  if [ -z "$UV" ]; then
    echo "Fetching uv (Python manager) into $K/uv — your PATH and shell files are not changed."
    curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="$K/uv" UV_NO_MODIFY_PATH=1 sh >/dev/null
    UV="$K/uv/uv"
  fi
  export UV_PYTHON_INSTALL_DIR="$K/py"
}
if [ $VOICE = 1 ]; then
  get_uv
  [ -x "$K/venv/bin/python" ] || "$UV" venv --python 3.12 "$K/venv"
  "$UV" pip install --python "$K/venv/bin/python" "kokoro-onnx==0.6.1" soundfile
  sed -i '' 's/^engine=.*/engine=kokoro/' "$D/voice.conf"
else
  sed -i '' 's/^engine=.*/engine=local/' "$D/voice.conf"
  echo "Using the built-in Mac voice (set engine=kokoro in $D/voice.conf after installing the voice)."
fi

if [ $DISCORD = 1 ]; then
  say_step "Setting up the Discord bot (optional)"
  get_uv
  [ -x "$D/discord/venv/bin/python" ] || "$UV" venv --python 3.12 "$D/discord/venv"
  "$UV" pip install --python "$D/discord/venv/bin/python" "discord.py[voice]==2.7.1" "davey==0.1.7" \
    "discord-ext-voice-recv==0.5.2a179" "av>=14" "imageio-ffmpeg>=0.5" aiohttp
  echo "Bot installed. Next: follow docs/DISCORD.md to create your bot and save its token with $D/discord/save-token.sh"
fi

if [ $WHISPER = 0 ] && [ $DISCORD = 1 ] && [ ! -d "$D/whisper/venv" ]; then
  ask "Install Whisper speech recognition for Discord voice (~500 MB, free, runs only on this Mac)?" && WHISPER=1
fi
if [ $WHISPER = 1 ]; then
  say_step "Installing Whisper speech recognition (one-time download, ~500 MB)"
  sh "$D/whisper/install-whisper.sh" || echo "Whisper install failed; Apple's recogniser will be used. Retry: sh $D/whisper/install-whisper.sh"
fi

say_step "Connecting Jarvis to Claude Code (hooks in ~/.claude/settings.json; a backup is made)"
python3 "$KIT/hooks.py" add

if [ "$PERSONA" = ask ]; then ask "Give Claude the J.A.R.V.I.S. personality (adds a short block to ~/.claude/CLAUDE.md)?" && PERSONA=1 || PERSONA=0; fi
if [ "$PERSONA" = 1 ]; then
  M="$HOME/.claude/CLAUDE.md"; touch "$M"
  python3 - "$M" "$KIT/persona.md" <<'PY'
import re, sys
m, p = sys.argv[1], open(sys.argv[2]).read().strip()
s = open(m).read()
s = re.sub(r"\n*<!-- jarvis-persona:start -->.*?<!-- jarvis-persona:end -->\n*", "\n", s, flags=re.S).rstrip()
open(m, "w").write((s + "\n\n" if s else "") + "<!-- jarvis-persona:start -->\n" + p + "\n<!-- jarvis-persona:end -->\n")
PY
  echo "Persona added."
fi

say_step "Building the orb"
if [ $LAUNCH = 1 ]; then "$D/build.sh"; else "$D/build.sh" --no-launch; fi

cat <<'TXT'

✅ Jarvis is installed.

Three one-time macOS permissions (System Settings → Privacy & Security):
  1. Microphone        → Claude Orb   (asked the first time you press ⌘J)
  2. Speech Recognition → Claude Orb  (asked the first time you press ⌘J)
  3. Accessibility     → add ~/.claude/orb/ClaudeOrb.app and switch it on
     (lets ⌘J/⌘T type into the Claude app and press Send for you)

Then restart the Claude desktop app once so it picks up the hooks.

Use it:  ⌘J talk · ⌘T type · Esc cancel · /killswitch shut down · /launch bring back
Voice settings: ~/.claude/orb/voice.conf     Remove everything: ./uninstall.sh
TXT
