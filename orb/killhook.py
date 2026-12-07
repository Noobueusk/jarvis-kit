#!/usr/bin/env python3
"""Killswitch hook.
UserPromptSubmit: /killswitch and /launch run instantly and are not sent to Claude.
PreToolUse: while the killswitch is engaged, every tool call is refused, so running tasks stop."""
import json, os, subprocess, sys
D = os.path.expanduser("~/.claude/orb")
try: data = json.load(sys.stdin)
except Exception: data = {}
if data.get("hook_event_name") == "PreToolUse":
    if os.path.exists(os.path.join(D, "killed")):
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": "KILLSWITCH ENGAGED by the user. Stop all work now, take no further actions, and wait for /launch."}}))
    sys.exit(0)
prompt = (data.get("prompt") or "").strip().lower()
cmd = {"/killswitch": "kill", "/launch": "launch"}.get(prompt)
if cmd:
    out = subprocess.run([os.path.join(D, "killswitch.sh"), cmd], capture_output=True, text=True).stdout.strip()
    print(json.dumps({"decision": "block", "reason": out}))
