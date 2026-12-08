#!/usr/bin/env python3
"""Turn a full written reply into a short spoken summary (used for everything Jarvis says out loud).

Replies lead with the status, so the summary is:
  - the first one or two sentences,
  - the headings of any bullet list ("It covers: X, Y and Z"),
  - the closing question, if the reply ends with one,
  - then a pointer to the full text ("The details are on screen.").
Settings in voice.conf: spoken=summary|full   summary_chars=320
"""
import re

def _sentences(t):
    return [s.strip() for s in re.split(r"(?<=[.!?])\s+(?=[A-Z0-9\"'(])", t) if s.strip()]

def _plain(t):
    t = re.sub(r"`([^`]*)`", r"\1", t)
    t = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", t)
    t = re.sub(r"https?://\S+", "the link", t)
    return re.sub(r"[*_~]", "", t).strip()

def summarize(text, limit=320, where="on screen"):
    if not text or not text.strip(): return ""
    body = re.sub(r"```.*?```", "\n\n", text, flags=re.S)                 # no code read aloud
    blocks = [b.strip() for b in re.split(r"\n\s*\n", body) if b.strip()]
    flat = _plain(re.sub(r"\s+", " ", body))
    if len(flat) <= limit and not re.search(r"^\s*(?:[-*•|]|\d+[.)])", body, re.M): return flat   # short already
    prose, bullets, question, pb = [], [], "", -1
    lastq = blocks[-1].rstrip().endswith("?") if blocks else False
    for bi, b in enumerate(blocks):
        if lastq and bi == len(blocks) - 1 and bi > 0: continue           # the closing question, added below
        lines = [l for l in b.splitlines() if l.strip()]
        if all(re.match(r"\s*\|", l) for l in lines): continue           # tables
        for l in lines:
            if re.match(r"\s*#+\s", l): continue                            # headings
            m = re.match(r"\s*(?:[-*•]|\d+[.)])\s+(.*)", l)
            if m:
                item = m.group(1)
                head = re.match(r"\*\*(.+?)\*\*", item)                     # "**Label:** detail" -> Label
                label = _plain(head.group(1) if head else re.split(r"[:.—–(]| - ", item)[0]).rstrip(":. ")
                if label and len(label) <= 48 and not re.match(r"\s", l): bullets.append(label)
            elif not prose or (len(" ".join(prose)) < 40 and pb == bi):
                prose.append(_plain(l)); pb = bi
    last = _plain(blocks[-1].splitlines()[-1]) if blocks else ""
    if last.endswith("?") and not re.match(r"\s*(?:[-*•]|\d+[.)])\s", blocks[-1].splitlines()[-1]):
        question = (_sentences(last) or [last])[-1]

    sents = _sentences(" ".join(prose))
    out = ""
    for s in sents[:2]:
        if out and len(out) + len(s) > limit * 0.6: break
        out = (out + " " + s).strip()
    if bullets:
        b = bullets[:4]
        lst = b[0] if len(b) == 1 else ", ".join(b[:-1]) + " and " + b[-1]
        extra = ("It covers " if out else "") + lst + "."
        if len(out) + len(extra) <= limit: out = (out + " " + extra).strip()
    if question and question not in out and len(out) + len(question) <= limit + 120:
        out = (out + " " + question).strip()
    if not out: out = (sents[0] if sents else _plain(text))[:limit]
    full = _plain(re.sub(r"\s+", " ", body))
    if len(full) > len(out) + 80 and where:
        out += " The details are %s." % where
    return out

def conf_get(key, default):
    import os
    try:
        for l in open(os.path.expanduser("~/.claude/orb/voice.conf")):
            if l.startswith(key + "="): return l.split("=", 1)[1].strip() or default
    except OSError: pass
    return default

def spoken(text, where="on screen"):
    """What Jarvis should say for this reply, following voice.conf (spoken=summary by default)."""
    if conf_get("spoken", "summary") == "full": return text
    try: limit = int(conf_get("summary_chars", "320"))
    except ValueError: limit = 320
    return summarize(text, limit, where)

if __name__ == "__main__":
    import sys
    print(summarize(sys.stdin.read()))
