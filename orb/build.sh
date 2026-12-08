#!/bin/sh
# Build the Jarvis orb app (ClaudeOrb.app) and the jvoice effects player, sign them, and (re)launch.
#   build.sh            build + relaunch
#   build.sh --no-launch
# Signing: uses a "Claude Orb Signing" certificate if you made one (keeps macOS permissions across
# rebuilds); otherwise signs ad-hoc, and macOS may ask for Microphone/Accessibility again after a rebuild.
set -e
D="$HOME/.claude/orb"
cd "$D"
# pick an SDK this Swift compiler can actually use (Command Line Tools sometimes ship a newer SDK than compiler)
SDK=""
for c in "$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)" $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk \
         /Applications/Xcode*.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -rV); do
  [ -d "$c" ] && echo 'import Cocoa; import SceneKit' | swiftc -sdk "$c" -typecheck - >/dev/null 2>&1 && { SDK="$c"; break; }
done
[ -n "$SDK" ] || { echo "No macOS SDK works with this Swift compiler. Update Command Line Tools: softwareupdate --list"; exit 1; }
echo "Using SDK: $SDK"
mkdir -p ClaudeOrb.app/Contents/MacOS bin
cp src/Info.plist ClaudeOrb.app/Contents/Info.plist
swiftc -O -sdk "$SDK" src/main.swift src/listen.swift src/axdump.swift src/axwindows.swift src/textbox.swift \
  src/reply.swift src/hud.swift src/fullhud.swift src/menubar.swift src/orb3d.swift src/extras.swift -o ClaudeOrb.app/Contents/MacOS/ClaudeOrb \
  -framework Cocoa -framework QuartzCore -framework Carbon -framework Speech -framework AVFoundation \
  -framework SceneKit -framework Metal -framework WebKit -framework Vision -framework EventKit
swiftc -O -sdk "$SDK" src/jvoice.swift -o bin/jvoice
swiftc -O -sdk "$SDK" src/setwp.swift -o bin/setwp
swiftc -O -sdk "$SDK" src/appicon.swift -o bin/appicon
if security find-identity -v -p codesigning 2>/dev/null | grep -q "Claude Orb Signing"; then
  codesign --force --deep -s "Claude Orb Signing" ClaudeOrb.app
else
  codesign --force --deep -s - ClaudeOrb.app
fi
[ "$1" = "--no-launch" ] && { echo "Built."; exit 0; }
pkill -x ClaudeOrb || true
sleep 0.5
open -g ClaudeOrb.app
echo "Jarvis orb built and launched."
