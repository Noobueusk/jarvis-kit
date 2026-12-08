# 💬 Talk to Jarvis from Discord

This guide is optional. It lets you chat with Jarvis from your phone through a private Discord bot:
- send text or **voice messages** in DMs;
- say **"jarvis …"** in your server;
- or have a **live voice conversation** in a voice channel.

The bot runs on your Mac. It only listens to **you**, the owner of the bot, and ignores everyone else.

---

## 1. Install the bot's parts

```bash
./install.sh --discord
```

If Jarvis is already installed, you can run this again; it keeps your settings.

## 2. Create your bot (about 5 minutes)

1. Open **[discord.com/developers/applications](https://discord.com/developers/applications)** and click **New Application**. Name it, for example "Jarvis".
2. Under **Installation**, set **Install Link** to **None**.
3. Under **Bot**:
   1. Turn **Public Bot** off, so only you can add it.
   2. Turn **Message Content Intent** on, so it can read "jarvis …" in your server.
   3. Click **Reset Token** and copy the token. Treat it like a password.
4. In Terminal, run:

   ```bash
   ~/.claude/orb/discord/save-token.sh
   ```

   Paste the token and press **Enter**. Nothing shows while you paste; that's normal. The token is saved to `~/.claude/orb/discord/config.json`, which only your user can read.

## 3. Add the bot to your server

Make a server just for you and Jarvis (**+** → **Create My Own**). Then:

1. In the developer portal, open **OAuth2 → URL Generator**.
2. Tick the **bot** scope.
3. Tick these permissions: **Send Messages**, **Read Message History**, **Add Reactions**, **Attach Files**, **Connect**, **Speak** and **Use Voice Activity**.
4. Open the generated link and add the bot to your server.

Jarvis comes online within a minute, because the orb starts the bot automatically. DM him `!ping` to check: he should answer "Online, sir."

---

## 🎮 Using it

| Where | What to do |
|---|---|
| **DM** | Type anything, or send a **voice message**. Jarvis answers with text, plus a voice message when you spoke. |
| **Your server** | Include the word **"jarvis"** in your message, or @mention him. |
| **Voice channel** | Join a voice channel and type **"jarvis join vc"**. Then just talk. When you pause for about a second, he answers out loud in the call. |
| **Leave the call** | Type **"jarvis leave the call"**, say **"Jarvis, leave the voice chat"** in the call, or leave the channel yourself; he follows you out. |
| **Send files** | Attach videos, photos or documents (up to 5, 100 MB each) in a DM or with "jarvis …". They're saved on your Mac in `~/.claude/orb/discord-files` so Claude can look at them. |

While Jarvis is thinking, your message shows ⏳. Messages wait in a queue while Claude is busy with something else.

## 🔒 Security

- **Only you:** the bot obeys only its owner, meaning you, and ignores everyone else. It also leaves any server you don't own.
- **Turn on two-factor authentication for Discord** (User Settings → My Account → Enable Authenticator App). Anyone who gets into your Discord account can give Claude orders on your Mac.
- **Remote killswitch:** type **!killswitch** in Discord to shut Jarvis down and block every tool Claude uses. Send `/launch` on the Mac to bring him back.
- **Keep the token secret.** If it ever leaks, click **Reset Token** in the developer portal and run `save-token.sh` again.
- **With the persona installed,** Claude never sends passwords or tokens to Discord, and asks you to confirm risky actions requested from your phone.

## ⚠️ Good to know

- **Your Mac has to be awake.** While you're on power, Jarvis keeps it awake automatically; the screen can still turn off. A closed MacBook still sleeps unless an external display is connected. To keep it awake with the lid closed, run `sudo pmset -a disablesleep 1`. Undo it with `sudo pmset -a disablesleep 0` before putting the Mac in a bag. With the lid closed, the Claude app can't be typed into, so Jarvis answers with a hidden background Claude session instead (see **Lid-closed mode** in the README); it doesn't see your desktop chat's history.
- **Speech is recognised on your Mac, in English (US).** Voice messages and call audio never leave your computer for transcription.
- **Voice calls use Discord's end-to-end encryption (DAVE).** The kit pins `davey==0.1.7`, because newer versions currently fail to finish the encryption handshake.
- **Replies take a few seconds:** transcription plus Claude's thinking time. Turning on fast mode with `/fast` in Claude helps.
- **Killswitch:** `/killswitch` stops the bot too, and `/launch` brings it back.
- **Recording a call on iPhone:** screen recordings stay silent during calls, because iOS leaves call audio out for privacy. To capture both voices, put the call on speaker and film it with a second device.

## 🧰 Troubleshooting

- **The bot is offline:** check that `~/.claude/orb/discord/config.json` exists, then look at `~/.claude/orb/discord/bot.log`.
- **He joins the call but never answers:** make sure you're speaking English and you aren't muted. Speak a full sentence, then pause.
- **He can't be heard in the call:** check the channel permissions for **Connect** and **Speak**.
