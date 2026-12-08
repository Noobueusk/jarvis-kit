"""Instant acknowledgment from Claude Haiku while the main session (Opus) does the real work.

Uses the Claude Code tool bundled with the Claude desktop app, so no API key is needed.
Stripped down for speed: no settings, hooks, MCP servers, tools or saved session (~3 s).
If anything goes wrong it returns a stock line instead, so the owner always hears back."""
import glob, os, random, subprocess

D = os.path.expanduser("~/.claude/orb")
WORK = os.path.join(D, "haiku")
PROMPT = ("You are J.A.R.V.I.S., a composed British AI butler with dry wit. The owner just sent you the "
          "message below. Reply with ONE short sentence (at most 14 words) that acknowledges it and says "
          "what you're about to do, addressing them as sir. Do NOT answer it, give facts, numbers or results, "
          "or claim anything is done; the main system will reply shortly. If it is only a greeting or your "
          "name, reply like 'Yes, sir?' or 'At your service, sir.'. Plain text only, no quotes or emoji.")
STOCK = ["On it, sir.", "Right away, sir.", "Working on it now, sir.", "One moment, sir."]


def _binary():
    found = glob.glob(os.path.expanduser(
        "~/Library/Application Support/Claude/claude-code/*/*/claude.app/Contents/MacOS/claude"))
    found += [p for p in ("/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                          os.path.expanduser("~/.local/bin/claude")) if os.path.exists(p)]
    return max(found, key=os.path.getmtime) if found else None


def ack(text, timeout=12):
    """One quick spoken sentence for `text`. Blocking: call it from a thread."""
    if not text or os.path.exists(os.path.join(D, "quick-off")):
        return random.choice(STOCK)
    exe = _binary()
    if not exe:
        return random.choice(STOCK)
    os.makedirs(WORK, exist_ok=True)
    try:
        r = subprocess.run([exe, "-p", "--model", "haiku", "--setting-sources", "", "--strict-mcp-config",
                            "--no-session-persistence", "--system-prompt", PROMPT, "--tools", "", "--",
                            text[:1500]],
                           cwd=WORK, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        line = " ".join(r.stdout.split()).strip().strip('"')
        if r.returncode == 0 and line and len(line) < 200 and "logged in" not in line.lower():
            return line
    except Exception:
        pass
    return random.choice(STOCK)
