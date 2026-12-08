#!/bin/bash
# Remove Jarvis: stops the orb, removes the hooks, slash commands and persona block, deletes ~/.claude/orb.
KIT="$(cd "$(dirname "$0")" && pwd)"
read -r -p "Remove Jarvis and everything in ~/.claude/orb? [y/N] " r; [ "$r" = y ] || [ "$r" = Y ] || exit 0
pkill -x ClaudeOrb; pkill -x jvoice; pkill -f orb/kokoro/; pkill -f orb/discord/bot.py; pkill -f "caffeinate -s -w"
python3 "$KIT/hooks.py" remove
rm -f "$HOME/.claude/commands/killswitch.md" "$HOME/.claude/commands/launch.md"
M="$HOME/.claude/CLAUDE.md"
[ -f "$M" ] && python3 -c "
import re,sys; s=open(sys.argv[1]).read()
open(sys.argv[1],'w').write(re.sub(r'\n*<!-- jarvis-persona:start -->.*?<!-- jarvis-persona:end -->\n*','\n',s,flags=re.S).strip()+'\n')" "$M"
rm -f "$HOME/Library/LaunchAgents/local.claude.orb.login.plist"   # startup sequence
rm -rf "$HOME/.claude/orb"
echo "Jarvis removed. (Remove 'Claude Orb' from Privacy & Security → Accessibility yourself if you like.)"
