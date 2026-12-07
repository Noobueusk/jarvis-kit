#!/bin/zsh
# Ask for the Jarvis bot token (hidden while pasting) and save it for the bot.
print -n "Paste the Jarvis bot token, then press Enter: "
read -rs t; print
[ -n "$t" ] || { print "Nothing pasted - run it again."; exit 1; }
umask 077
printf '{"token":"%s"}' "$t" > ~/.claude/orb/discord/config.json
unset t
print "Saved. Tell Claude 'done'."
