#!/bin/sh
# DM the owner on Discord through the Jarvis bot.  Usage: discordme.sh "message"
[ -n "$1" ] || { echo 'usage: discordme.sh "message"'; exit 1; }
o="$HOME/.claude/orb/discord-outbox"; mkdir -p "$o"
f="$o/note-$(date +%s)$$.txt"; printf '%s' "$1" > "$f.tmp" && mv "$f.tmp" "$f"
