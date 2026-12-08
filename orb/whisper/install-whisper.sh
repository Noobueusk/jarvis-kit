#!/bin/sh
# Optional: local Whisper speech recognition for Discord voice (free, open source, runs only on this Mac).
# Much better than Apple's recogniser with accents and phone-call audio. Downloads ~500 MB.
# Usage: sh ~/.claude/orb/whisper/install-whisper.sh [small.en|base.en]
set -e
D="$HOME/.claude/orb"; W="$D/whisper"; M="${1:-small.en}"
UV=$(command -v uv || true)
for u in "$D/kokoro/uv/uv" "$D/kokoro/boot/bin/uv"; do [ -z "$UV" ] && [ -x "$u" ] && UV="$u"; done
if [ -z "$UV" ]; then     # no uv yet (voice was skipped): fetch it into Jarvis's own folder; PATH and shell files untouched
  echo "Fetching uv (Python manager) into $D/kokoro/uv"
  mkdir -p "$D/kokoro"
  curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="$D/kokoro/uv" UV_NO_MODIFY_PATH=1 sh >/dev/null
  UV="$D/kokoro/uv/uv"
fi
export UV_PYTHON_INSTALL_DIR="$D/kokoro/py"
"$UV" venv -q --python 3.12 "$W/venv"
"$UV" pip install -q --python "$W/venv/bin/python" "faster-whisper==1.1.1" requests
HF_HUB_DISABLE_TELEMETRY=1 "$W/venv/bin/python" -c "from faster_whisper.utils import download_model; download_model('$M', output_dir='$W/model-$M')"
echo "Whisper ($M) installed. Jarvis will use it for Discord voice from now on."
