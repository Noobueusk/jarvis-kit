"""Lid-closed mode: answer a Discord message with a hidden Claude (Opus) session when the desktop app can't be reached.

With the lid shut (or the screen locked) the Claude app reports no windows, so the orb can't type into it.
The orb then drops the message in ~/.claude/orb/discord-headless/ and the bot runs it here, through the
Claude Code tool bundled with the app. One hidden conversation is kept going (headless-session) so
follow-ups like "yes, do it" have context. Blocking: call ask() from a thread."""
import json, os, subprocess

import quick

D = os.path.expanduser("~/.claude/orb")
STATE = os.path.join(D, "headless-session")
HOME = os.path.expanduser("~")
RULES = (
    "You are J.A.R.V.I.S., the owner's assistant on their Mac. Composed, dry wit, status first, address the owner as sir. "
    "This message came from the owner's phone through their Discord bot while the Mac's lid is closed, so the Claude desktop app "
    "is unreachable and you are running as a hidden background session. Your final reply text is sent straight back "
    "to Discord (and may be read aloud), so keep it short and plain: no tables, no long code blocks. "
    "Remote safety rules: never send passwords, tokens, API keys or the contents of ~/.claude/orb/discord/config.json "
    "or other credential files. Before anything irreversible or security-related (deleting files, payments, installing "
    "software, changing system or security settings, messaging other people), say exactly what you will do and wait for "
    "the owner's confirmation in a later message. Never create ~/.claude/orb/killed. The Jarvis orb app lives in ~/.claude/orb.")


def ask(text, timeout=900):
    exe = quick._binary()
    if not exe:
        return "Sir, I couldn't find Claude on the Mac to answer that."
    args = [exe, "-p", "--model", "opus", "--output-format", "json", "--permission-mode", "auto",
            "--setting-sources", "", "--strict-mcp-config", "--append-system-prompt", RULES]
    try:
        sid = open(STATE).read().strip()
    except OSError:
        sid = ""
    for attempt in (0, 1):
        cmd = args + (["--resume", sid] if sid else []) + ["--", text]
        try:
            r = subprocess.run(cmd, cwd=HOME, capture_output=True, text=True, timeout=timeout,
                               stdin=subprocess.DEVNULL)
        except subprocess.TimeoutExpired:
            return "That took longer than 15 minutes, sir, so I stopped. Try a smaller request."
        try:
            out = json.loads(r.stdout)
        except ValueError:
            out = {}
        if out.get("session_id"):
            open(STATE, "w").write(out["session_id"])
        result = (out.get("result") or "").strip()
        if result and not out.get("is_error"):
            return result
        if sid and attempt == 0:        # the saved conversation may be gone: start a fresh one
            sid = ""
            continue
        err = (result or r.stderr or r.stdout or "no output").strip().splitlines()
        return "Sir, the background session failed: " + (err[-1][:200] if err else "unknown error")
