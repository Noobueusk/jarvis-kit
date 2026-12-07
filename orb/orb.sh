#!/bin/sh
# Called by Claude Code hooks. Usage: orb.sh working|idle|waiting|tool
d="$HOME/.claude/orb"
s="$1"
if [ "$s" = tool ]; then
  if grep -qE '"tool_name" *: *"mcp__(computer-use|remote-devices__computer)' 2>/dev/null; then s=computer; else s=working; fi
else
  cat >/dev/null 2>&1
fi
printf '%s' "$s" > "$d/state"
if [ "$s" != idle ] && [ ! -f "$d/killed" ]; then pgrep -qx ClaudeOrb || open -g "$d/ClaudeOrb.app"; fi
exit 0
