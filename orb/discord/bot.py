#!/usr/bin/env python3
"""Jarvis Discord bot: lets the owner chat with Claude (through the orb) from Discord.

- Only the owner of the Discord application is listened to; everyone else is ignored.
- Owner's DMs, and server messages that say "jarvis" (or @mention him), go to ~/.claude/orb/discord-inbox/
  and the orb types them into Claude.
- Claude's reply (discord-outbox/reply-*.txt) goes back where the owner asked: the DM or the server channel.
- Notes (discord-outbox/note-*.txt, from discordme.sh) are DMed to the owner.
Config: ~/.claude/orb/discord/config.json  {"token": "..."}   (chmod 600, never printed)
Commands in DM:  !ping  (is Jarvis online)
"""
import array, asyncio, sys, collections, json, os, re, threading, time, wave
import av, davey, discord
from discord.ext import voice_recv
import voice
sys.path.insert(0, os.path.expanduser("~/.claude/orb"))
from summary import spoken
import quick, headless

D = os.path.expanduser("~/.claude/orb")
INBOX, OUTBOX = os.path.join(D, "discord-inbox"), os.path.join(D, "discord-outbox")
VOICE_IN = os.path.join(D, "discord-voice-in")
LOG = os.path.join(D, "discord", "bot.log")
for _d in (INBOX, OUTBOX, VOICE_IN): os.makedirs(_d, exist_ok=True)

def log(m):
    with open(LOG, "a") as f: f.write(time.strftime("%Y-%m-%dT%H:%M:%S ") + m + "\n")

cfg = json.load(open(os.path.join(D, "discord", "config.json")))
intents = discord.Intents.default()
intents.dm_messages = True
intents.message_content = True          # needed to hear "jarvis" in server channels
client = discord.Client(intents=intents)
owner: discord.User | None = None
waiting: "collections.deque[discord.Message]" = collections.deque()   # owner messages awaiting a reply, in order
NAME = re.compile(r"\bjarvis\b", re.I)
JOIN = re.compile(r"\b(join|come|hop)\b.*\b(voice|vc|call|channel)\b|\bjoin\b\s*$", re.I)
LEAVE = re.compile(r"\b(leave|disconnect|get out|bye)\b.*\b(voice|vc|call|channel)?", re.I)
vc: "discord.VoiceClient | None" = None
speak_lock = asyncio.Lock()
CALL = "CALL"                          # marker in `waiting`: the owner spoke in the voice call
call_buf: "list[bytes]" = []           # owner's opus packets for the current utterance
call_last = 0.0
call_lock = threading.Lock()

def trusted(g):
    """Only servers the owner owns. If the bot is ever added anywhere else, it ignores (and leaves) it."""
    return g is not None and owner is not None and g.owner_id == owner.id

def owner_voice_channel():
    for g in client.guilds:
        if not trusted(g): continue
        for ch in g.voice_channels:
            if owner and owner.id in ch.voice_states: return ch
    return None

def call_chunks(text):
    """Short first chunk so speech starts fast; then ~sentence-sized chunks."""
    parts = [p.strip() for p in re.split(r"(?<=[.!?])\s+|\n+", voice.speakable(text)) if p.strip()]
    out, buf = [], ""
    for p in parts:
        buf = (buf + " " + p).strip()
        if len(buf) >= (1 if not out else 60): out.append(buf); buf = ""
    if buf: out.append(buf)
    return out

async def speak_in_call(text):
    """Say text in the voice channel, sentence by sentence: the next one renders while this one plays."""
    if not vc or not vc.is_connected(): return
    async with speak_lock:
        try:
            for _ in range(100):
                if vc._connection.can_encrypt: break
                await asyncio.sleep(0.1)
            chunks_ = call_chunks(text)
            nxt = asyncio.ensure_future(voice.render(chunks_[0])) if chunks_ else None
            for i in range(len(chunks_)):
                ogg, secs, _ = await nxt
                nxt = asyncio.ensure_future(voice.render(chunks_[i + 1])) if i + 1 < len(chunks_) else None
                if not vc or not vc.is_connected(): break
                done = asyncio.Event()
                vc.play(discord.FFmpegOpusAudio(ogg, executable=voice.FFMPEG, codec="copy"),
                        after=lambda e: client.loop.call_soon_threadsafe(done.set))
                await asyncio.wait_for(done.wait(), secs + 15)
            if nxt: nxt.cancel()
        except Exception as e:
            log("call speech failed: %r" % e)

def on_call_packet(user, data):
    """Runs on the voice thread: collect the owner's (DAVE-decrypted) opus packets."""
    global call_last
    if not owner or not user or user.id != owner.id: return
    pkt = data.packet
    if not pkt or not pkt.decrypted_data: return
    raw = bytes(pkt.decrypted_data)
    if len(raw) <= 3 or speak_lock.locked(): return     # opus silence, or Jarvis is talking
    ds = getattr(getattr(vc, "_connection", None), "dave_session", None) if vc else None
    if ds is not None:
        try: raw = bytes(ds.decrypt(owner.id, davey.MediaType.audio, raw))   # decrypt now: keys rotate
        except Exception: return
    with call_lock:
        call_buf.append(raw); call_last = time.monotonic()

def decode_opus(packets):
    dec = av.CodecContext.create("libopus", "r")
    rs = av.AudioResampler(format="s16", layout="mono", rate=48000)
    pcm = bytearray()
    for p in packets:
        try:
            for fr in dec.decode(av.Packet(p)):
                for o in rs.resample(fr): pcm += bytes(o.planes[0])[: o.samples * 2]
        except Exception: pass
    return bytes(pcm)

voice_msgs = {}                        # voice-message stamp -> Discord message, for the quick acknowledgment
RECENT = os.path.join(D, "discord-voice-recent")

async def quick_ack(target, text):
    """Say something within a few seconds (Claude Haiku), while the main session works on the real answer."""
    line = await asyncio.to_thread(quick.ack, text)
    if target not in waiting: return                   # the full answer already arrived
    log("quick ack: %s" % line)
    if target is CALL or (vc and vc.is_connected()):
        if vc and vc.is_connected(): client.loop.create_task(speak_in_call(line))
        if target is CALL: return
    try: await target.reply(line, mention_author=False)
    except discord.HTTPException: pass

HEADLESS = os.path.join(D, "discord-headless")

async def headless_loop():
    """Lid closed: the orb can't reach the Claude app, so answer with a hidden Opus session, one message at a time."""
    await client.wait_until_ready()
    os.makedirs(HEADLESS, exist_ok=True)
    while not client.is_closed():
        try:
            for name in sorted(f for f in os.listdir(HEADLESS) if f.endswith(".txt")):
                path = os.path.join(HEADLESS, name)
                text = open(path, encoding="utf-8").read().strip()
                os.remove(path)
                if not text or os.path.exists(os.path.join(D, "killed")): continue
                tag = "[via Discord voice message] " if name.endswith(".voice.txt") else "[via Discord] "
                log("background session: answering %s" % name)
                reply = await asyncio.to_thread(headless.ask, tag + text)
                out = os.path.join(OUTBOX, "reply-hl-" + name)
                open(out + ".tmp", "w", encoding="utf-8").write(reply)
                os.replace(out + ".tmp", out)
                log("background session: replied (%d chars)" % len(reply))
        except Exception as e:
            log("background session error: %r" % e)
        await asyncio.sleep(0.5)

async def transcript_loop():
    """Voice notes and call speech are transcribed on the Mac; acknowledge each one as soon as its text exists."""
    await client.wait_until_ready()
    os.makedirs(RECENT, exist_ok=True)
    seen = set(os.listdir(RECENT))
    while not client.is_closed():
        try:
            for name in sorted(os.listdir(RECENT)):
                if name in seen or not name.endswith(".txt"): continue
                seen.add(name)
                stamp = name[:-4]
                text = open(os.path.join(RECENT, name), encoding="utf-8").read().strip()
                if stamp.startswith("call-"):
                    if CALL in waiting: client.loop.create_task(quick_ack(CALL, text))
                elif stamp in voice_msgs:
                    client.loop.create_task(quick_ack(voice_msgs.pop(stamp), text))
        except Exception as e:
            log("transcript watch error: %r" % e)
        await asyncio.sleep(0.25)

def boost_quiet(pcm):
    """Far from the mic, call audio can be so quiet that the silence trimmer below removes all of it.
    Raise quiet recordings so the loudest moment sits near full scale (at most +32 dB)."""
    a = array.array("h"); a.frombytes(pcm[: len(pcm) // 2 * 2])
    if not a: return pcm
    peak = max(max(a), -min(a))
    if peak <= 0: return pcm
    gain = min(40.0, 29000.0 / peak)
    if gain <= 1.15: return pcm
    a = array.array("h", (max(-32768, min(32767, int(x * gain))) for x in a))
    log("boosted quiet call audio x%.1f" % gain)
    return a.tobytes()

async def save_utterance(packets):
    """Owner finished a sentence in the call -> WAV for the orb to transcribe and send to Claude."""
    if os.path.exists(os.path.join(D, "killed")): return
    pcm = await asyncio.to_thread(decode_opus, packets)
    pcm = await asyncio.to_thread(boost_quiet, pcm)
    stamp = "call-%d" % (time.time() * 1000)
    tmp = os.path.join(VOICE_IN, stamp + ".raw.tmp")
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000); w.writeframes(pcm)
    part = os.path.join(VOICE_IN, stamp + ".part")
    try:   # trimming gaps + levelling is what makes the Mac recogniser understand call audio
        await voice.run(voice.FFMPEG, "-y", "-loglevel", "error", "-f", "wav", "-i", tmp, "-af",
                        "silenceremove=start_periods=1:start_threshold=-45dB:stop_periods=-1:stop_duration=0.4:stop_threshold=-45dB,loudnorm",
                        "-ar", "16000", "-ac", "1", "-f", "wav", part)
        waiting.append(CALL)
        os.replace(part, os.path.join(VOICE_IN, stamp + ".wav"))
        log("queued %.1fs of call speech" % (len(pcm) / 96000))
    finally:
        try: os.remove(tmp)
        except OSError: pass

async def call_loop():
    """An utterance ends after 0.9 s without the owner's voice."""
    await client.wait_until_ready()
    while not client.is_closed():
        await asyncio.sleep(0.2)
        with call_lock:
            if not call_buf or time.monotonic() - call_last < 0.9: continue
            packets = call_buf[:]; call_buf.clear()
        if len(packets) < 25: continue                  # under half a second: a cough or a click
        try: await save_utterance(packets)
        except Exception as e: log("call listen failed: %r" % e)

def drop_call_marker():
    try: waiting.remove(CALL)
    except ValueError: pass

LEAVE_REQ = os.path.join(D, "discord", "leave-call")  # Claude touches this to hang up after its goodbye
IN_CALL = os.path.join(D, "discord", "in-call")      # exists while Jarvis should be in the call (survives restarts)

async def connect_to(ch):
    global vc
    if vc and vc.is_connected():
        await vc.move_to(ch)
    else:
        vc = await ch.connect(cls=voice_recv.VoiceRecvClient)
        vc.listen(voice_recv.BasicSink(on_call_packet, decode=False))
    open(IN_CALL, "w").close()

async def join_call(msg):
    ch = owner_voice_channel()
    if not ch:
        await msg.reply("Join a voice channel in the server first, sir, then ask me again.", mention_author=False); return
    await connect_to(ch)
    await msg.add_reaction("🎧")
    await speak_in_call("I'm here, sir. Just talk, I'm listening.")

async def leave_call(msg=None):
    global vc
    if vc and vc.is_connected():
        await vc.disconnect(force=True)
    vc = None
    try: os.remove(IN_CALL)
    except OSError: pass
    with call_lock: call_buf.clear()
    while CALL in waiting: drop_call_marker()
    if msg: await msg.add_reaction("👋")

def chunks(text, n=1900):
    while text:
        if len(text) <= n: yield text; return
        cut = text.rfind("\n", 0, n)
        if cut < n // 2: cut = n
        yield text[:cut]; text = text[cut:].lstrip("\n")

async def outbox_loop():
    await client.wait_until_ready()
    while not client.is_closed():
        try:
            for name in sorted(f for f in os.listdir(OUTBOX) if f.endswith(".txt")):
                path = os.path.join(OUTBOX, name)
                text = open(path, encoding="utf-8").read().strip()
                os.remove(path)
                if not text or not owner: continue
                if name.startswith("reply-call-"):          # couldn't make out a call sentence
                    drop_call_marker()
                    # a real sentence (not a cough or a click): say so, so you're not left waiting
                    clip = os.path.join(D, "discord-voice-failed", name[len("reply-"):-len(".txt")] + ".wav")
                    try:
                        with wave.open(clip) as w: secs = w.getnframes() / float(w.getframerate())
                    except Exception: secs = 0
                    if secs >= 1.2 and vc and vc.is_connected():
                        log("couldn't make out %.1fs of call speech, asked to repeat" % secs)
                        client.loop.create_task(speak_in_call("Sorry sir, I didn't catch that. Could you say it again?"))
                    continue
                if name.startswith("reply") and waiting:
                    msg = waiting.popleft()
                    if msg is CALL:                            # answer the call out loud
                        if vc and vc.is_connected():
                            say = spoken(text, "in your messages")
                            if say != text:                    # summarised: the full reply goes to your DMs
                                for part in chunks(text): await owner.send(part)
                            client.loop.create_task(speak_in_call(say))
                        else:
                            for part in chunks(text): await owner.send(part)
                        continue
                    for i, part in enumerate(chunks(text)):
                        if i == 0: await msg.reply(part, mention_author=False)
                        else: await msg.channel.send(part)
                    if vc and vc.is_connected():               # in a call: say the reply there
                        client.loop.create_task(speak_in_call(spoken(text, "in the chat")))
                    elif name.endswith(".voice.txt"):          # they spoke: answer out loud too
                        try:
                            async with msg.channel.typing():
                                ogg, secs, wf = await voice.render(spoken(text, "in my message"))
                            await voice.send_voice_message(cfg["token"], msg.channel.id, ogg, secs, wf, msg.id)
                        except Exception as e:
                            log("voice reply failed: %r" % e)
                    try: await msg.remove_reaction("⏳", client.user)
                    except discord.HTTPException: pass
                else:
                    for part in chunks(text): await owner.send(part)
            if os.path.exists(LEAVE_REQ):                  # hang up once the goodbye has been said
                age = time.time() - os.path.getmtime(LEAVE_REQ)
                pending = any(f.endswith(".txt") for f in os.listdir(OUTBOX))
                if (age > 6 and not pending and not speak_lock.locked()) or age > 45:
                    os.remove(LEAVE_REQ); log("leaving the call on request"); await leave_call()
        except Exception as e:
            log("outbox error: %r" % e)
        await asyncio.sleep(0.3)

@client.event
async def on_ready():
    global owner
    app = await client.application_info()
    owner = app.team.owner if app.team else app.owner
    log("online as %s, owner %s" % (client.user, owner))
    for g in list(client.guilds):                     # leave any server the owner doesn't own
        if not trusted(g):
            log("leaving untrusted server"); await g.leave()
    client.loop.create_task(outbox_loop())
    client.loop.create_task(transcript_loop())
    client.loop.create_task(headless_loop())
    client.loop.create_task(call_loop())
    if os.path.exists(IN_CALL) and (ch := owner_voice_channel()):   # was in a call before a restart: go back
        try:
            await connect_to(ch); log("rejoined the call after restart")
            await speak_in_call("I'm back, sir.")
        except Exception as e: log("rejoin failed: %r" % e)

@client.event
async def on_guild_join(guild):
    if not trusted(guild):
        log("added to a server the owner doesn't own; leaving it")
        await guild.leave()

@client.event
async def on_voice_state_update(member, before, after):
    if owner and member.id == owner.id and vc and vc.is_connected() and (after.channel is None or after.channel != vc.channel):
        if after.channel is None: await leave_call()
        else: await vc.move_to(after.channel)          # follow the owner to another channel

@client.event
async def on_message(msg: discord.Message):
    if msg.author.bot or not owner or msg.author.id != owner.id:
        return                                        # only the owner, never other users or bots
    is_dm = isinstance(msg.channel, discord.DMChannel)
    if not is_dm and not trusted(msg.guild): return   # never act on messages in someone else's server
    if msg.content.strip().lower() in ("!killswitch", "jarvis killswitch", "jarvis kill switch"):
        await msg.reply("Killswitch engaged, sir. Send /launch on the Mac to bring me back.", mention_author=False)
        log("killswitch from Discord")
        import subprocess; subprocess.Popen(["/bin/sh", os.path.join(D, "killswitch.sh"), "kill"], start_new_session=True)
        return
    audio = next((a for a in msg.attachments if (a.content_type or "").startswith("audio")), None)
    if audio is not None and (msg.flags.voice or is_dm or client.user in msg.mentions):
        if os.path.exists(os.path.join(D, "killed")):
            await msg.reply("Killswitch is engaged, sir.", mention_author=False); return
        stamp = "%d" % (time.time() * 1000)
        src = os.path.join(VOICE_IN, stamp + ".src")
        try:
            await audio.save(src)
            await voice.to_wav(src, os.path.join(VOICE_IN, stamp + ".part"))
            os.replace(os.path.join(VOICE_IN, stamp + ".part"), os.path.join(VOICE_IN, stamp + ".wav"))
        except Exception as e:
            log("voice in failed: %r" % e)
            await msg.reply("I couldn't open that voice message, sir.", mention_author=False); return
        finally:
            try: os.remove(src)
            except OSError: pass
        waiting.append(msg); voice_msgs[stamp] = msg
        try: await msg.add_reaction("⏳")
        except discord.HTTPException: pass
        log("queued a voice message from owner (%s)" % ("DM" if is_dm else "server"))
        return
    if not is_dm and client.user not in msg.mentions and not NAME.search(msg.content):
        return                                        # in servers: only when he hears "jarvis"
    text = msg.content.replace(client.user.mention, "").strip()
    if not text and not msg.attachments: return
    if not text: text = "(sent an attachment)"
    if text.lower().lstrip("jarvis ,").strip() == "!ping" or text.lower() == "!ping":
        await msg.reply("Online, sir.", mention_author=False); return
    if os.path.exists(os.path.join(D, "killed")):
        await msg.reply("Killswitch is engaged, sir. Send /launch on the Mac to bring me back.", mention_author=False); return
    short = len(text.split()) <= 6                     # "jarvis join voice" / "jarvis leave the call"
    if short and JOIN.search(text):
        await join_call(msg); return
    if short and vc and LEAVE.search(text):
        await leave_call(msg); return
    files = [a for a in msg.attachments if a is not audio]          # videos, photos, documents: save for Claude
    if files:
        fdir = os.path.join(D, "discord-files"); os.makedirs(fdir, mode=0o700, exist_ok=True)
        saved = []
        for a in files[:5]:
            if a.size > 100 * 1024 * 1024: saved.append("(skipped %s: over 100 MB)" % a.filename); continue
            name = "%d-%s" % (time.time() * 1000, re.sub(r"[^\w.\-]", "_", a.filename)[-80:])
            try: await a.save(os.path.join(fdir, name)); saved.append(os.path.join(fdir, name))
            except Exception as e: log("attachment save failed: %r" % e)
        if saved: text += "\n[attached files saved on the Mac: " + ", ".join(saved) + "]"
    path = os.path.join(INBOX, "%d.txt" % (time.time() * 1000))
    open(path + ".tmp", "w", encoding="utf-8").write(text)
    os.replace(path + ".tmp", path)
    waiting.append(msg)
    try: await msg.add_reaction("⏳")
    except discord.HTTPException: pass
    log("queued a message from owner (%s, %d chars)" % ("DM" if is_dm else "server", len(text)))
    client.loop.create_task(quick_ack(msg, text))

client.run(cfg["token"], log_handler=None)
