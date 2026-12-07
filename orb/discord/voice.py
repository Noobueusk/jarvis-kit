"""Voice helpers for the Jarvis Discord bot: convert incoming voice messages for transcription,
render replies with the Kokoro voice (same voice + pitch as the orb), and send real Discord voice messages."""
import asyncio, base64, json, os, re, struct, subprocess, tempfile
import aiohttp
import imageio_ffmpeg

D = os.path.expanduser("~/.claude/orb")
FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
KPY = os.path.join(D, "kokoro", "venv", "bin", "python")
API = "https://discord.com/api/v10"

def conf():
    c = {}
    try:
        for line in open(os.path.join(D, "voice.conf")):
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1); c[k.strip()] = v.strip()
    except OSError: pass
    return c

async def run(*args):
    p = await asyncio.create_subprocess_exec(*args, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
    out, _ = await p.communicate()
    if p.returncode != 0: raise RuntimeError("%s failed (%s)" % (os.path.basename(args[0]), p.returncode))
    return out

async def to_wav(src, dst):
    """Any audio -> 16 kHz mono WAV (what speech recognition wants)."""
    await run(FFMPEG, "-y", "-loglevel", "error", "-i", src, "-ar", "16000", "-ac", "1", "-f", "wav", dst)

def speakable(text, limit=900):
    t = re.sub(r"```.*?```", " (code shown in the text) ", text, flags=re.S)
    t = re.sub(r"`([^`]*)`", r"\1", t)
    t = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", t)
    t = re.sub(r"https?://\S+", "the link", t)
    t = re.sub(r"^\s*\|?[-:| ]+\|[-:| ]*$", "", t, flags=re.M).replace("|", ", ")
    t = re.sub(r"^\s*#+\s*|^\s*[-*•]\s+", "", t, flags=re.M)
    t = re.sub(r"[*_~>#]", "", t).replace("→", " to ").replace("&", " and ")
    t = re.sub(r"[\U0001F300-\U0001FAFF☀-➿]", "", t)
    t = re.sub(r"\s+", " ", re.sub(r"\n{2,}", ". ", t)).strip()
    if len(t) > limit:
        cut = t[:limit]
        t = (cut[: max(cut.rfind(". "), cut.rfind("? "), cut.rfind("! ")) + 1] or cut) + " The rest is in the text."
    return t

SOCK = os.path.join(D, "kokoro.sock")

async def warm_render(text, voice_name, speed, out):
    """Ask the warm Kokoro server (model already loaded) to write the WAV; start it if it's not running."""
    try:
        r, w = await asyncio.wait_for(asyncio.open_unix_connection(SOCK), 2)
        w.write(json.dumps({"render_to": out, "text": text, "voice": voice_name, "speed": speed}).encode())
        await w.drain()
        ok = await asyncio.wait_for(r.read(16), 60)
        w.close()
        return ok == b"done" and os.path.exists(out)
    except Exception:
        try:
            subprocess.Popen([KPY, os.path.join(D, "kokoro", "kserver.py")], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
        except Exception: pass
        return False

async def render(text):
    """Text -> (ogg path, seconds, waveform base64) in Jarvis's voice."""
    c = conf()
    tmp = tempfile.mkdtemp(prefix="jarvis-voice-")
    raw, ogg = os.path.join(tmp, "raw.wav"), os.path.join(tmp, "voice-message.ogg")
    if not await warm_render(speakable(text), c.get("kokoro_voice", "am_michael"), c.get("kokoro_speed", "1.0"), raw):
        await run(KPY, os.path.join(D, "kokoro", "ksay.py"), speakable(text),
                  c.get("kokoro_voice", "am_michael"), c.get("kokoro_speed", "1.0"), raw)
    filt = "aresample=48000"
    if c.get("kokoro_effects", "off") == "on":                     # same deeper pitch as the orb
        f = 2 ** (float(c.get("pitch", "0") or 0) / 1200)
        if abs(f - 1) > 0.01:
            filt = "asetrate=24000*%.4f,aresample=48000,atempo=%.4f" % (f, 1 / f)
    await run(FFMPEG, "-y", "-loglevel", "error", "-i", raw, "-af", filt, "-ac", "1",
              "-c:a", "libopus", "-b:a", "48k", ogg)
    pcm = await run(FFMPEG, "-loglevel", "error", "-i", ogg, "-f", "s16le", "-ac", "1", "-ar", "8000", "-")
    n = len(pcm) // 2
    secs = max(n / 8000, 0.1)
    vals = struct.unpack("<%dh" % n, pcm[: n * 2]) if n else (0,)
    step = max(1, len(vals) // 256)
    peaks = [min(255, max(abs(v) for v in vals[i:i + step]) // 128) for i in range(0, len(vals), step)][:256]
    return ogg, secs, base64.b64encode(bytes(peaks)).decode()

async def send_voice_message(token, channel_id, ogg, secs, waveform, reply_to=None):
    """Upload and post a real Discord voice message (flag 8192)."""
    h = {"Authorization": "Bot " + token}
    size = os.path.getsize(ogg)
    async with aiohttp.ClientSession() as s:
        async with s.post("%s/channels/%s/attachments" % (API, channel_id), headers=h,
                          json={"files": [{"filename": "voice-message.ogg", "file_size": size, "id": "0"}]}) as r:
            r.raise_for_status(); up = (await r.json())["attachments"][0]
        with open(ogg, "rb") as f:
            async with s.put(up["upload_url"], data=f.read(), headers={"Content-Type": "audio/ogg"}) as r:
                r.raise_for_status()
        body = {"flags": 8192, "attachments": [{"id": "0", "filename": "voice-message.ogg",
                "uploaded_filename": up["upload_filename"], "duration_secs": round(secs, 2), "waveform": waveform}]}
        if reply_to:
            body["message_reference"] = {"message_id": str(reply_to), "fail_if_not_exists": False}
        async with s.post("%s/channels/%s/messages" % (API, channel_id), headers=h, json=body) as r:
            r.raise_for_status()
