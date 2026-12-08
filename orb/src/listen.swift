import Cocoa
import Carbon
import Speech
import AVFoundation

// Cmd+J anywhere: listen with on-device speech recognition, show the words on
// the orb, then type them into the Claude app and press Return.
// Cmd+J again sends early; Esc cancels. Stops by itself after ~1.8 s of silence.

let claudeBundle = "com.anthropic.claudefordesktop"

final class Listener {
    static var shared: Listener?
    static var askedAX = false
    weak var app: App?
    var hotKey: EventHotKeyRef?, escKey: EventHotKeyRef?, textKey: EventHotKeyRef?
    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    var engine = AVAudioEngine()
    var request: SFSpeechAudioBufferRecognitionRequest?
    var task: SFSpeechRecognitionTask?
    var transcript = ""
    var silenceTimer: Timer?, maxTimer: Timer?
    var listening = false

    init(app: App) { self.app = app; Listener.shared = self }

    func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
            var hk = EventHotKeyID()
            GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { Listener.shared?.pressed(id) }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4A525653), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_J), UInt32(cmdKey), id, GetApplicationEventTarget(), 0, &hotKey)
        // Claude's app (Chromium) can switch its accessibility tree off when idle, which made
        // some sends fail ("typed=false"). Poke it every 15 s so the message box is always findable.
        let poke = {
            guard AXIsProcessTrusted(),
                  let c = NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundle).first else { return }
            let root = AXUIElementCreateApplication(c.processIdentifier)
            AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            var v: AnyObject?
            AXUIElementCopyAttributeValue(root, "AXFocusedWindow" as CFString, &v)
        }
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in poke() }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.checkDiscordInbox(); self?.checkDiscordVoice() }
        // right after the Mac wakes (lid opened), wake Claude's accessibility too
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            poke()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { poke() }
        }
        let tid = EventHotKeyID(signature: OSType(0x4A525653), id: 3)
        RegisterEventHotKey(UInt32(kVK_ANSI_T), UInt32(cmdKey), tid, GetApplicationEventTarget(), 0, &textKey)
    }

    func pressed(_ id: UInt32) {
        if id == 2 { cancel(); return }
        if id == 3 { if listening { cancel() }; app?.textBox.toggle(); return }
        app?.textBox.close(); app?.replyBox.close()
        listening ? finish() : start()
    }

    func start() {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else { self.app?.flash("ALLOW SPEECH IN SETTINGS"); return }
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    DispatchQueue.main.async {
                        guard ok else { self.app?.flash("ALLOW MIC IN SETTINGS"); return }
                        self.begin()
                    }
                }
            }
        }
    }

    func begin() {
        guard !listening else { return }
        guard let rec = recognizer, rec.isAvailable else { app?.flash("SPEECH UNAVAILABLE"); return }
        transcript = ""
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req
        // fresh engine each time, so it picks up whatever mic is active now
        // (headphones / AirPods plugged in or removed since last time)
        engine = AVAudioEngine()
        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { app?.flash("NO MICROPHONE FOUND"); return }
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in req.append(buf); Levels.mic = rmsLevel(buf) }
        engine.prepare()
        do { try engine.start() } catch { app?.flash("MIC ERROR"); return }
        listening = true
        let escId = EventHotKeyID(signature: OSType(0x4A525653), id: 2)
        RegisterEventHotKey(UInt32(kVK_Escape), 0, escId, GetApplicationEventTarget(), 0, &escKey)
        NSSound(named: "Tink")?.play()
        app?.setListening("LISTENING…")
        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, self.listening else { return }
                if let r = result {
                    self.transcript = r.bestTranscription.formattedString
                    self.app?.setListening(self.transcript)
                    self.armSilence(1.2)
                    if r.isFinal { self.finish() }
                } else if error != nil { self.finish() }
            }
        }
        maxTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in self?.finish() }
        armSilence(8)   // give up if nothing is said
    }

    func armSilence(_ s: TimeInterval) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in self?.finish() }
    }

    func stopAudio() {
        silenceTimer?.invalidate(); maxTimer?.invalidate()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio(); task?.cancel(); task = nil; request = nil
        if let k = escKey { UnregisterEventHotKey(k); escKey = nil }
        listening = false
        Levels.mic = 0
    }

    func cancel() { stopAudio(); app?.endListening() }

    func finish() {
        guard listening else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopAudio(); app?.endListening()
        let said = text.lowercased().filter { $0.isLetter }
        if said == "killswitch" || said == "jarviskillswitch" || said == "ultronkillswitch" { engageKillswitch(); return }
        if let a = app, Commands.handle(text, app: a) { return }      // routines, protocols, screen, briefing, themes
        if !text.isEmpty { send(text) }
    }

    /// Discord bridge: the Jarvis bot drops messages from the owner into ~/.claude/orb/discord-inbox/.
    /// One at a time: the next one goes only after the previous message reached Claude.
    var inboxRetries: [String: Int] = [:]
    func checkDiscordInbox() {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser
        let dir = home.appendingPathComponent(".claude/orb/discord-inbox")
        guard !fm.fileExists(atPath: home.appendingPathComponent(".claude/orb/killed").path),
              let first = (try? fm.contentsOfDirectory(atPath: dir.path))?.filter({ $0.hasSuffix(".txt") }).sorted().first
        else { return }
        let pending = home.appendingPathComponent(".claude/orb/voice-pending")
        if let m = (try? fm.attributesOfItem(atPath: pending.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(m) < 320 { return }          // previous message still on its way
        let url = dir.appendingPathComponent(first)
        let text = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        try? fm.removeItem(at: url)
        guard !text.isEmpty else { return }
        let voice = first.hasSuffix(".voice.txt")
        // lid closed / screen locked: Claude's window can't be reached, so a hidden Opus session answers instead
        func headless(_ why: String) {
            let hd = home.appendingPathComponent(".claude/orb/discord-headless")
            try? fm.createDirectory(at: hd, withIntermediateDirectories: true)
            try? text.write(to: hd.appendingPathComponent(first), atomically: true, encoding: .utf8)
            log("discord inbox -> background session (\(why)): \(first)")
        }
        if let claude = NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundle).first,
           AXIsProcessTrusted(), axWindowsAllSpaces(pid: claude.processIdentifier).isEmpty {
            headless("no Claude window"); return
        }
        if NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundle).isEmpty {
            headless("Claude not open"); return
        }
        log("discord inbox -> Claude: \(first)")
        send((voice ? "[via Discord voice message] " : "[via Discord] ") + text, spoken: false,
             marker: voice ? "\u{1}discord-voice" : "\u{1}discord", onFail: { [weak self] in
            // delivery failed: put it back at the front of the queue and try again shortly (up to 3 times)
            let n = (self?.inboxRetries[first] ?? 0) + 1
            self?.inboxRetries[first] = n
            try? fm.removeItem(at: pending)
            if n <= 3 { try? text.write(to: url, atomically: true, encoding: .utf8); self?.log("requeued \(first) (try \(n + 1))") }
            else { self?.log("gave up on \(first) after 4 tries"); headless("delivery failed") }
        })
    }

    /// Discord voice messages: the bot converts them to WAV in ~/.claude/orb/discord-voice-in/;
    /// the orb (which has Speech Recognition permission) transcribes them into the Discord inbox.
    var transcribing = false
    func checkDiscordVoice() {
        guard !transcribing else { return }
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser
        let dir = home.appendingPathComponent(".claude/orb/discord-voice-in")
        guard let first = (try? fm.contentsOfDirectory(atPath: dir.path))?.filter({ $0.hasSuffix(".wav") }).sorted().first,
              let rec = recognizer, rec.isAvailable else { return }
        let url = dir.appendingPathComponent(first)
        transcribing = true
        var finished = false
        func finish(_ text: String?) {
            if finished { return }; finished = true
            let stamp = (first as NSString).deletingPathExtension
            self.log("transcribed \(first): \(text?.count ?? -1) chars")
            if let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                // keep the last 10 clips for a while, to check what was misheard
                let recent = home.appendingPathComponent(".claude/orb/discord-voice-recent")
                try? fm.createDirectory(at: recent, withIntermediateDirectories: true)
                try? fm.removeItem(at: recent.appendingPathComponent(first))
                try? fm.moveItem(at: url, to: recent.appendingPathComponent(first))
                try? t.write(to: recent.appendingPathComponent(stamp + ".txt"), atomically: true, encoding: .utf8)
                let old = ((try? fm.contentsOfDirectory(atPath: recent.path)) ?? []).filter { $0.hasSuffix(".wav") }.sorted()
                for f in old.dropLast(10) {
                    try? fm.removeItem(at: recent.appendingPathComponent(f))
                    try? fm.removeItem(at: recent.appendingPathComponent((f as NSString).deletingPathExtension + ".txt"))
                }
                try? fm.removeItem(at: url)
                let out = home.appendingPathComponent(".claude/orb/discord-inbox/\(stamp).voice.txt")
                try? t.write(to: out, atomically: true, encoding: .utf8)
            } else {
                // keep the last few clips that failed, so a bad call can be diagnosed later
                let failed = home.appendingPathComponent(".claude/orb/discord-voice-failed")
                try? fm.createDirectory(at: failed, withIntermediateDirectories: true)
                try? fm.moveItem(at: url, to: failed.appendingPathComponent(first))
                let old = ((try? fm.contentsOfDirectory(atPath: failed.path)) ?? []).sorted()
                for f in old.dropLast(5) { try? fm.removeItem(at: failed.appendingPathComponent(f)) }
                let out = home.appendingPathComponent(".claude/orb/discord-outbox/reply-\(stamp).txt")
                try? "I couldn't make out that, sir. The audio came through too faint or broken up. Could you say it again, or type it?".write(to: out, atomically: true, encoding: .utf8)
            }
            transcribing = false
        }
        // 1st pass on-device (private); if that hears nothing, 2nd pass with Apple's online recogniser,
        // which copes much better with quiet, distant or choppy call audio.
        func pass(onDevice: Bool) {
            let req = SFSpeechURLRecognitionRequest(url: url)
            req.shouldReportPartialResults = false
            req.requiresOnDeviceRecognition = onDevice
            req.taskHint = .dictation
            // words you say to Jarvis a lot: biases the recogniser toward them instead of sound-alikes
            req.contextualStrings = ["Jarvis", "Ultron", "GitHub", "push it", "update", "update GitHub", "Discord", "HUD", "Claude",
                                     "killswitch", "protocol", "theme", "briefing", "storage", "clean up", "system status",
                                     "keep awake", "wallpaper", "TikTok", "Kokoro", "summary", "release", "commit"]
            var done = false
            let next: (String?) -> Void = { text in
                if done { return }; done = true
                let empty = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if empty && onDevice { self.log("on-device heard nothing in \(first), retrying online"); pass(onDevice: false) }
                else { finish(text) }
            }
            rec.recognitionTask(with: req) { result, error in
                DispatchQueue.main.async {
                    if let r = result, r.isFinal { next(r.bestTranscription.formattedString) }
                    else if let e = error { self.log("recognition error: \(e.localizedDescription)"); next(result?.bestTranscription.formattedString) }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 45) { next(nil) }   // never get stuck
        }
        // Whisper first, if installed (local, far better with accents and call audio); Apple's recogniser as fallback
        let wclient = home.appendingPathComponent(".claude/orb/whisper/wclient.py")
        guard fm.fileExists(atPath: home.appendingPathComponent(".claude/orb/whisper/venv/bin/python").path),
              fm.fileExists(atPath: wclient.path) else { pass(onDevice: rec.supportsOnDeviceRecognition); return }
        DispatchQueue.global().async {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.arguments = [wclient.path, url.path]; p.standardOutput = out; p.standardError = FileHandle.nullDevice
            var text = ""
            if (try? p.run()) != nil {
                let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 50, execute: killer)
                let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); killer.cancel()
                if p.terminationStatus == 0 { text = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            DispatchQueue.main.async {
                if !text.isEmpty { self.log("whisper heard \(first)"); finish(text) }
                else { self.log("whisper heard nothing in \(first), trying Apple"); pass(onDevice: rec.supportsOnDeviceRecognition) }
            }
        }
    }

    func send(_ text: String, spoken: Bool = true, marker: String = "\u{1}typed", onFail: (() -> Void)? = nil) {
        // tag this message as spoken so Claude answers it out loud;
        // the UserPromptSubmit hook deletes the tag when the message arrives
        let tag = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/voice-pending")
        // typed messages get a marker so turn.py won't treat them as a voice turn
        try? (spoken ? text : marker).write(to: tag, atomically: true, encoding: .utf8)
        let pb = NSPasteboard.general
        let old = pb.string(forType: .string)
        pb.clearContents(); pb.setString(text, forType: .string)
        guard let claude = NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundle).first else {
            app?.flash("OPEN CLAUDE FIRST"); return
        }
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: !Listener.askedAX] as CFDictionary
        Listener.askedAX = true
        guard AXIsProcessTrustedWithOptions(opts) else {
            claude.activate(); app?.flash("COPIED: PRESS ⌘V + RETURN"); return
        }
        let restoreClipboard = { if let o = old { pb.clearContents(); pb.setString(o, forType: .string) } }
        let arrived = { !FileManager.default.fileExists(atPath: tag.path) }

        // background only: fill Claude's message box and press Send through accessibility.
        // Never switches apps or Spaces.
        let pid = claude.processIdentifier
        attempt(pid: pid, text: text, tries: 3, arrived: arrived, done: restoreClipboard, failed: onFail)
    }

    func log(_ line: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/send.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let entry = "\(stamp) \(line)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(entry.data(using: .utf8)!); h.closeFile() }
        else { try? entry.write(to: url, atomically: true, encoding: .utf8) }
    }

    /// One delivery loop, polling every 0.08 s:
    ///  - keeps re-trying to fill the message box (Claude's accessibility tree can take a moment to wake),
    ///  - refreshes the window list every ~2 s,
    ///  - presses Send the moment it exists,
    ///  - while Claude is busy (Send shows as Stop) it waits up to 5 minutes and sends when Claude is free,
    ///  - on failure leaves the message on the clipboard so it can be pasted by hand.
    /// `tries` is kept for call compatibility; it is no longer used.
    func attempt(pid: pid_t, text: String, tries: Int, arrived: @escaping () -> Bool, done: @escaping () -> Void, failed: (() -> Void)? = nil) {
        let t0 = Date()
        var wins = axWindowsAllSpaces(pid: pid)
        var typed = axFill(wins, text: text)
        var pressed = false, sawBusy = false, sawWaiting = false, ticks = 0
        func buttonLabels() -> String {       // diagnostics: what buttons Claude is showing
            var names: [String] = []
            _ = axFind(wins, { e, role in
                if role == "AXButton" { let l = self.axLabel(e); if !l.isEmpty && names.count < 25 { names.append(l) } }
                return false
            })
            return names.joined(separator: "|")
        }
        func busy() -> Bool {
            axFind(wins, { e, role in role == "AXButton" && Set(self.axLabel(e).split(separator: " ")) == ["stop"] }) != nil
        }
        func tick() {
            ticks += 1
            if arrived() {
                log(String(format: "sent in %.2fs windows=%d%@", Date().timeIntervalSince(t0), wins.count, sawBusy ? " (waited for Claude)" : ""))
                app?.flash("SENT TO CLAUDE"); done(); return
            }
            if ticks % 25 == 0 && !typed { wins = axWindowsAllSpaces(pid: pid) }  // fresh window list every ~2 s until typed
            if !typed { typed = axFill(wins, text: text) }                        // type once; never retype (no double sends)
            if typed && !pressed { pressed = axPressSend(wins) }                   // press once, as soon as Send exists
            let isBusy = typed && !pressed && ticks % 6 == 0 && busy()
            if isBusy && !sawBusy { sawBusy = true; app?.flash("CLAUDE BUSY - WILL SEND NEXT") }
            // typed but Send not pressable yet (e.g. Claude reconnecting after the Mac wakes): keep waiting
            if typed && !pressed && !sawBusy && !sawWaiting && Date().timeIntervalSince(t0) > 3 {
                sawWaiting = true; app?.flash("WAITING FOR CLAUDE…")
            }
            let limit: TimeInterval = sawBusy ? 300 : (typed ? 90 : 10)
            if Date().timeIntervalSince(t0) < limit {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { tick() }; return
            }
            log("FAILED after \(Int(limit))s windows=\(wins.count) typed=\(typed) pressed=\(pressed) busy=\(sawBusy) buttons=[\(buttonLabels())]")
            // keep the message on the clipboard (don't call done(), which restores the old clipboard)
            app?.flash(typed ? "IN CLAUDE BOX - PRESS SEND" : "COPIED - PASTE IN CLAUDE")
            failed?()
        }
        tick()
    }

    // ---- killswitch: press Claude's Stop button in every window, then shut the orb down ----
    func pressClaudeStop() -> Int {
        var n = 0
        for claude in NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundle) {
            for w in axWindowsAllSpaces(pid: claude.processIdentifier) {
                if let b = axFind([w], { e, role in
                    role == "AXButton" && Set(self.axLabel(e).split(separator: " ")) == ["stop"]
                }), AXUIElementPerformAction(b, kAXPressAction as CFString) == .success { n += 1 }
            }
        }
        return n
    }

    func engageKillswitch() {
        let stopped = AXIsProcessTrusted() ? pressClaudeStop() : 0
        log("killswitch: stopped \(stopped) running task(s)")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/killswitch.sh").path, "kill"]
        try? p.run()   // creates the killed flag and quits this app
    }

    // ---- accessibility helpers (work while Claude stays in the background) ----
    func axAttr(_ e: AXUIElement, _ n: String) -> AnyObject? {
        var v: AnyObject?; AXUIElementCopyAttributeValue(e, n as CFString, &v); return v
    }
    func axLabel(_ e: AXUIElement) -> String {
        [axAttr(e, "AXTitle"), axAttr(e, "AXDescription"), axAttr(e, "AXHelp")]
            .compactMap { $0 as? String }.joined(separator: " ").lowercased()
    }
    func axFind(_ wins: [AXUIElement], _ match: (AXUIElement, String) -> Bool) -> AXUIElement? {
        var seen = 0
        func walk(_ e: AXUIElement, _ d: Int) -> AXUIElement? {
            seen += 1; if seen > 8000 || d > 70 { return nil }
            if match(e, axAttr(e, "AXRole") as? String ?? "") { return e }
            for c in (axAttr(e, "AXChildren") as? [AXUIElement]) ?? [] { if let f = walk(c, d + 1) { return f } }
            return nil
        }
        for w in wins { if let f = walk(w, 0) { return f } }
        return nil
    }
    func axFill(_ wins: [AXUIElement], text: String) -> Bool {
        guard let box = axFind(wins, { e, role in role == "AXTextArea" && self.axLabel(e).contains("prompt") }) else { return false }
        return AXUIElementSetAttributeValue(box, "AXValue" as CFString, text as CFString) == .success
    }
    func axPressSend(_ wins: [AXUIElement]) -> Bool {
        // exact match only: Claude's Send button is labelled just "Send". A loose "contains send"
        // match used to press other buttons (e.g. a progress step named "...send log...").
        guard let btn = axFind(wins, { e, role in
            role == "AXButton" && { let w = Set(self.axLabel(e).split(separator: " ")); return w == ["send"] || w == ["submit"] }()
        }) else { return false }
        return AXUIElementPerformAction(btn, kAXPressAction as CFString) == .success
    }

    func key(_ code: CGKeyCode, _ flags: CGEventFlags, pid: pid_t? = nil) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = flags
            if let p = pid { e?.postToPid(p) } else { e?.post(tap: .cghidEventTap) }
        }
    }
}
