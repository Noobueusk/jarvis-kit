# Instructions for Claude: installing Jarvis

You are installing the Jarvis kit from this repository on the user's Mac. Follow these steps in order. Tell the user what you're doing as you go.

1. **Check the machine.**
   - Confirm it is macOS: `uname` should print Darwin.
   - Confirm the Claude desktop app is at `/Applications/Claude.app`.
   - If `xcrun --show-sdk-path` fails, run `xcode-select --install`. Ask the user to finish Apple's installer dialog, then continue.
2. **Clone the repo** if it isn't local yet, into a folder the user chooses (default `~/jarvis-kit`).
3. **Ask the user three questions** before installing:
   - Do they want the Kokoro neural voice? It is a ~480 MB download; otherwise the Mac voice is used.
   - Do they want the J.A.R.V.I.S. personality added to `~/.claude/CLAUDE.md`?
   - Do they want the optional Discord bot, to chat with Jarvis from their phone? If yes, add `--discord`. After installing, walk them through `docs/DISCORD.md`. They create the bot and paste its token into `~/.claude/orb/discord/save-token.sh` themselves. Never read, type or print the token.
4. **Run the installer** from the repo folder with the matching flags, in the background because the download can take a few minutes. Always pass `--yes`, because the installer cannot read answers from your shell:
   ```bash
   ./install.sh --yes [--no-voice] [--no-persona] [--discord]
   ```
   The installer backs up `~/.claude/settings.json` before adding hooks. It never removes the user's own hooks.
5. **Permissions.** Walk the user through granting **Claude Orb** these, in System Settings → Privacy & Security:
   - **Accessibility**: add `~/.claude/orb/ClaudeOrb.app`.
   - **Microphone** and **Speech Recognition**: asked on the first ⌘J.

   Do not click Allow or change these settings for the user; they must do it themselves.
6. **Restart.** Ask the user to quit and reopen the Claude app once so the new hooks load.
7. **Verify.** Run `pgrep -x ClaudeOrb`. Ask the user to press ⌘T, type "hello", and press Enter. The orb should glow and the reply should appear on it.

To uninstall, run `./uninstall.sh`.
