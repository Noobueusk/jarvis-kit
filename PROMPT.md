# Copy-paste prompt for Claude

Open the **Claude desktop app** and go to the **Code** tab. Start a new session and paste everything in the box below.

```text
Install "Jarvis for Claude" on my Mac from this GitHub repo: https://github.com/Noobueusk/jarvis-kit

Please:
1. Check that I'm on macOS 13 or newer and that the Claude desktop app is in /Applications.
   If Apple's Command Line Tools are missing, start their installer and wait for me to finish it.
2. Clone the repo into ~/jarvis-kit and read INSTALL_WITH_CLAUDE.md and README.md before running anything.
3. Ask me three questions first:
   - Do I want the Kokoro neural voice (a ~480 MB offline download), or the built-in Mac voice?
   - Do I want the J.A.R.V.I.S. personality added to my ~/.claude/CLAUDE.md?
   - Do I want the optional Discord bot, so I can chat with Jarvis from my phone? (If yes, add --discord
     and then walk me through docs/DISCORD.md. I'll paste the bot token myself; never ask me for it.)
4. Run ./install.sh --yes with the matching flags (--no-voice / --no-persona / --discord). Run it in the background,
   because the download can take a few minutes. Tell me when it's done.
5. Walk me step by step through the macOS permissions for "Claude Orb": Accessibility, then Microphone and
   Speech Recognition on my first ⌘J. I'll click the buttons myself.
6. Remind me to quit and reopen the Claude app, then help me test it: press ⌘T, type "hello",
   press Enter, and check that the orb glows and shows the reply.
7. Finish with a short cheat sheet: ⌘J talk, ⌘T type, Esc cancel, /killswitch and /launch, plus
   where the voice settings are.

If anything fails, show me the error and fix it before moving on. Don't change any of my other settings.
```

> **Tip:** to remove Jarvis later, tell Claude: *"Uninstall Jarvis using ~/jarvis-kit/uninstall.sh"*.
