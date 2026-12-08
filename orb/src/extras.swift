import Cocoa
import AVFoundation
import Speech
import Vision
import EventKit

// Jarvis extras: live audio levels, "Hey Jarvis" wake word, spoken commands (routines, protocols,
// screen questions, briefing, themes), calendar, morning briefing, login startup sequence,
// and camera features (hand gestures in the HUD, welcome-back greeting).
// Feature switches are flag files in ~/.claude/orb: wake-on, gestures-on, presence-on.
// Settings live in voice.conf: briefing=on|off, briefing_time=HH:MM, work_apps=App1,App2

let orbDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb")
func orbFile(_ n: String) -> URL { orbDir.appendingPathComponent(n) }
func orbFlag(_ n: String) -> Bool { FileManager.default.fileExists(atPath: orbFile(n).path) }
func orbConf(_ key: String) -> String? {
    guard let t = try? String(contentsOf: orbFile("voice.conf"), encoding: .utf8) else { return nil }
    for l in t.split(separator: "\n") where l.hasPrefix(key + "=") { return String(l.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces) }
    return nil
}
func orbTheme() -> String { ((try? String(contentsOf: orbFile("hud-theme"), encoding: .utf8)) ?? "jarvis").trimmingCharacters(in: .whitespacesAndNewlines) }
func orbName() -> String { orbTheme() == "ultron" ? "Ultron" : "Jarvis" }

/// Run ~/.claude/orb/hud-action.sh in the background.
func hudAction(_ args: String...) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = [orbFile("hud-action.sh").path] + args
    try? p.run()
}
/// Speak a line in Jarvis's voice (Kokoro), unless muted.
func jarvisSay(_ text: String) { hudAction("say", text) }

// ---- live audio levels (0-1)
func rmsLevel(_ b: AVAudioPCMBuffer) -> Float {
    guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
    var s: Float = 0; for i in 0..<Int(b.frameLength) { s += d[i] * d[i] }
    let db = 20 * log10(max(sqrt(s / Float(b.frameLength)), 1e-6))
    return min(1, max(0, (db + 50) / 42))
}
enum Levels {
    static var mic: Float = 0                      // set by the ⌘J listener while it hears you
    static func speech() -> Float {                // written by bin/jvoice while Jarvis talks
        let u = orbFile("speak-level")
        guard let m = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date,
              Date().timeIntervalSince(m) < 0.35,
              let t = try? String(contentsOf: u, encoding: .utf8), let v = Float(t.trimmingCharacters(in: .whitespacesAndNewlines)) else { return 0 }
        return v
    }
    static var speakingRecently: Bool {
        guard let m = (try? FileManager.default.attributesOfItem(atPath: orbFile("speak-level").path))?[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(m) < 1.5
    }
}
func userIdleSeconds() -> Double {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
}

// ---- "Hey Jarvis" wake word: on-device speech recognition, restarted every ~50 s
final class WakeWord {
    weak var app: App?
    private let rec = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var engine: AVAudioEngine?
    private var req: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var started = Date.distantPast
    private var cooldownUntil = Date.distantPast
    private(set) var running = false
    static let words = ["jarvis", "jervis", "javis", "jarvas", "ultron"]

    init(app: App) {
        self.app = app
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.tick() }
    }

    var wanted: Bool {
        orbFlag("wake-on") && !orbFlag("killed") && !(Listener.shared?.listening ?? false) && Date() > cooldownUntil
            && SFSpeechRecognizer.authorizationStatus() == .authorized && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    private var lastWhy = ""
    func tick() {
        let why = !orbFlag("wake-on") ? "off" : SFSpeechRecognizer.authorizationStatus() != .authorized ? "no speech permission"
            : AVCaptureDevice.authorizationStatus(for: .audio) != .authorized ? "no mic permission" : "ok"
        if why != lastWhy { lastWhy = why; Listener.shared?.log("wake word: \(why)") }
        if running && (!wanted || Date().timeIntervalSince(started) > 50) { stop() }
        if !running && wanted { start() }
    }

    func start() {
        guard let rec, rec.isAvailable else { return }
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.contextualStrings = ["Jarvis", "Hey Jarvis", "Ultron"]
        if rec.supportsOnDeviceRecognition { r.requiresOnDeviceRecognition = true }
        let e = AVAudioEngine()
        let input = e.inputNode, fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { return }
        input.installTap(onBus: 0, bufferSize: 2048, format: fmt) { buf, _ in r.append(buf) }
        e.prepare()
        guard (try? e.start()) != nil else { input.removeTap(onBus: 0); return }
        engine = e; req = r; running = true; started = Date()
        if ProcessInfo.processInfo.environment["WAKE_DEBUG"] != nil || orbFlag("wake-debug") { Listener.shared?.log("wake word: listening") }
        task = rec.recognitionTask(with: r) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.running else { return }
                if let res = result {
                    if orbFlag("wake-debug") { Listener.shared?.log("wake heard: " + res.bestTranscription.formattedString.suffix(60)) }
                    let words = res.bestTranscription.formattedString.lowercased()
                        .components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
                    if words.suffix(6).contains(where: { WakeWord.words.contains($0) }) && !Levels.speakingRecently { self.heard() }
                    else if res.isFinal { self.stop() }
                } else if error != nil { self.stop() }
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        engine?.stop(); engine?.inputNode.removeTap(onBus: 0)
        req?.endAudio(); task?.cancel()
        engine = nil; req = nil; task = nil
    }

    /// Wake word heard: hand the mic to the normal ⌘J listener for the actual command.
    private func heard() {
        stop(); cooldownUntil = Date().addingTimeInterval(2)
        Listener.shared?.log("wake word heard")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let l = Listener.shared, !l.listening else { return }
            self?.app?.textBox.close()
            l.begin()
        }
    }
}

// ---- spoken commands handled on the Mac instead of being sent to Claude
enum Commands {
    static func clean(_ raw: String) -> String {
        var t = raw.lowercased().components(separatedBy: CharacterSet.letters.union(.whitespaces).inverted).joined()
        t = t.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
        for p in ["hey jarvis ", "ok jarvis ", "jarvis ", "hey ultron ", "ultron ", "please ", "can you ", "could you "] where t.hasPrefix(p) {
            let rest = String(t.dropFirst(p.count))
            // "ultron theme" / "jarvis mode" / "ultron protocol": the name is part of the command, keep it
            if ["theme", "mode", "protocol"].contains(where: { rest.hasPrefix($0) }) { break }
            t = rest
        }
        if t.hasSuffix(" please") { t = String(t.dropLast(7)) }
        return t.trimmingCharacters(in: .whitespaces)
    }

    static func handle(_ raw: String, app: App) -> Bool {
        let t = clean(raw)
        guard !t.isEmpty else { return false }
        let has = { (w: String) in t.contains(w) }

        // routines
        if ["filming mode", "film mode", "recording mode", "start filming"].contains(where: has) { routine("filming", app); return true }
        if ["work mode", "focus mode", "time to work"].contains(where: has) { routine("work", app); return true }
        if ["normal mode", "exit filming mode", "stop filming", "relax mode", "back to normal"].contains(where: has) { routine("normal", app); return true }

        // protocols: "initiate house party protocol", "lockdown protocol", ...
        if t.hasSuffix("protocol") || t.contains("protocol ") {
            var name = t.components(separatedBy: "protocol")[0]
            for v in ["initiate ", "activate ", "engage ", "execute ", "start ", "run ", "begin ", "the "] { name = name.replacingOccurrences(of: v, with: "") }
            name = name.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { runProtocol(name, app); return true }
        }

        // themes
        let themes: [(String, [String])] = [("ironman", ["iron man theme", "iron man mode", "red and gold"]), ("stealth", ["stealth theme", "stealth mode", "white theme"]),
                                            ("ultron", ["ultron theme", "ultron mode", "purple theme"]), ("jarvis", ["jarvis theme", "jarvis mode", "blue theme", "default theme"])]
        for (k, keys) in themes where keys.contains(where: has) { setTheme(k, app); jarvisSay(k == "ultron" ? "Ultron online." : "Theme changed, sir."); return true }

        // HUD
        if ["open hud", "open the hud", "show hud", "show the hud", "full screen"].contains(where: has) { app.fullHUD.open(); return true }
        if ["close hud", "close the hud", "hide hud", "hide the hud"].contains(where: has) { app.fullHUD.close(); return true }

        // briefing
        if t == "good morning" || has("briefing") || has("brief me") { Briefing.shared.run(app, greeting: t == "good morning"); return true }

        // keep awake (caffeinate): "keep awake", "stay awake for 2 hours", "don't sleep for 30 minutes", "let it sleep"
        if ["stop keeping awake", "stop staying awake", "let the mac sleep", "let my mac sleep", "let it sleep", "allow sleep", "can sleep now", "keep awake off", "turn off keep awake", "stop caffeinate"].contains(where: has) {
            hudAction("awake", "off"); jarvisSay("Very well, sir. Normal sleep settings restored."); return true
        }
        if ["keep awake", "stay awake", "keep the mac awake", "keep my mac awake", "keep it awake", "don't sleep", "dont sleep", "do not sleep", "no sleep", "caffeinate"].contains(where: has) {
            if let m = awakeMinutes(t) {
                hudAction("awake", String(m))
                jarvisSay("Staying awake for \(m % 60 == 0 ? "\(m / 60) hour\(m == 60 ? "" : "s")" : "\(m) minutes"), sir.")
            } else { hudAction("awake", "on"); jarvisSay("Understood, sir. I'll keep the Mac awake until you say otherwise.") }
            return true
        }

        // self-test: checks every Jarvis part and says what's broken
        if ["self test", "self-test", "selftest", "diagnostics", "run diagnostics", "check yourself", "are you working"].contains(where: has) {
            jarvisSay("Running diagnostics, sir."); hudAction("selftest"); return true
        }
        // system vitals
        if ["system status", "systems status", "status report", "how's my mac", "hows my mac", "how is my mac", "vitals"].contains(where: has) {
            jarvisSay(Vitals.shared.report()); return true
        }
        if ["clean up storage", "clean up my storage", "clean my mac", "clear the cache", "clear cache", "free up space", "free up storage", "clean up space"].contains(where: has) {
            jarvisSay("Clearing caches now, sir."); hudAction("cleanup"); return true
        }

        // screen awareness
        let screenAsk = ["my screen", "on screen", "the screen", "this error", "this window", "this page"].contains(where: has)
            || ["whats this", "what is this", "look at this", "explain this", "read this", "what am i looking at"].contains(where: { t.hasPrefix($0) })
        if screenAsk { askAboutScreen(raw, app); return true }
        return false
    }

    /// "for 2 hours", "for an hour", "for half an hour", "for 45 minutes", "for one and a half hours" -> minutes
    static func awakeMinutes(_ t: String) -> Int? {
        let words = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
                     "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "forty five": 45, "fifty": 50, "ninety": 90]
        if t.contains("half an hour") || t.contains("half hour") { return 30 }
        guard let r = t.range(of: #"(\d+(\.\d+)?|forty five|[a-z]+)( and a half)? (hour|hours|hr|hrs|minute|minutes|min|mins)\b"#, options: .regularExpression) else { return nil }
        let parts = t[r].components(separatedBy: " ")
        let unit = parts.last ?? ""
        let numText = t[r].replacingOccurrences(of: " and a half", with: "").components(separatedBy: " ").dropLast().joined(separator: " ")
        guard var n = Double(numText) ?? words[numText].map(Double.init) else { return nil }
        if t[r].contains("and a half") { n += 0.5 }
        let mins = Int((unit.hasPrefix("h") ? n * 60 : n).rounded())
        return mins > 0 ? min(mins, 24 * 60) : nil
    }

    static func setTheme(_ k: String, _ app: App) {
        try? k.write(to: orbFile("hud-theme"), atomically: true, encoding: .utf8)
        app.fullHUD.js("window.applyTheme && applyTheme('\(k)', true)")
    }

    static func routine(_ name: String, _ app: App) {
        hudAction("routine", name)
        let line = ["filming": "Filming mode. Dark wallpaper on, dock hidden. Ready when you are, sir.",
                    "work": "Work mode, sir. Opening your apps.",
                    "normal": "Back to normal, sir."][name] ?? "Done, sir."
        app.flash(name.uppercased() + " MODE")
        jarvisSay(orbName() == "Ultron" ? line.replacingOccurrences(of: ", sir", with: "").replacingOccurrences(of: " sir", with: "") : line)
        if name == "filming" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { app.fullHUD.open() } }
    }

    static func runProtocol(_ name: String, _ app: App) {
        let n = name.lowercased()
        let kind = n.contains("party") ? "party" : n.contains("lock") ? "lockdown" : n.contains("stealth") || n.contains("dark") ? "stealth"
            : n.contains("ultron") || n.contains("override") ? "ultron" : n.contains("clean") || n.contains("reset") || n.contains("jarvis") ? "reset" : "generic"
        if !app.fullHUD.isOpen { app.fullHUD.open() }
        let title = name.uppercased().replacingOccurrences(of: "'", with: "")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            app.fullHUD.js("window.jarvisProtocol && jarvisProtocol('\(title)', '\(kind)')")
            hudAction("protocol", kind)
        }
        let line: String
        switch kind {
        case "party": line = "Party protocol engaged, sir. Let's light it up."
        case "lockdown": line = "Lockdown protocol. Securing the system, sir."
        case "stealth": line = "Going dark, sir."
        case "ultron": line = "Override accepted. Ultron online."
        case "reset": line = "Clean slate, sir. Everything is back to default."
        default: line = "\(name.capitalized) protocol initiated, sir."
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { jarvisSay(line) }
        switch kind {
        case "stealth": DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { setTheme("stealth", app) }
        case "ultron": DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { setTheme("ultron", app) }
        case "reset": DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { setTheme("jarvis", app) }
        default: break
        }
    }

    /// Take a screenshot (without the HUD) and send the question plus the image path to Claude.
    static func askAboutScreen(_ question: String, _ app: App) {
        let wasOpen = app.fullHUD.isOpen
        if wasOpen { app.fullHUD.close() }
        app.flash("LOOKING AT YOUR SCREEN")
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasOpen ? 0.6 : 0.1)) {
            let dir = orbFile("screens"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // keep only the last 5 screenshots
            if let old = try? FileManager.default.contentsOfDirectory(atPath: dir.path).filter({ $0.hasSuffix(".png") }).sorted().dropLast(4) {
                for f in old { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
            }
            let f = dir.appendingPathComponent("screen-\(Int(Date().timeIntervalSince1970)).png")
            DispatchQueue.global().async {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                p.arguments = ["-x", "-m", f.path]; try? p.run(); p.waitUntilExit()
                DispatchQueue.main.async {
                    guard FileManager.default.fileExists(atPath: f.path) else { app.flash("ALLOW SCREEN RECORDING FOR CLAUDE ORB"); return }
                    Listener.shared?.send("\(question)\n\n[Screen question: a screenshot of my screen is at \(f.path), read it to answer.]", spoken: true)
                }
            }
        }
    }
}

// ---- calendar (EventKit) for the HUD and the briefing
final class Calendar2 {
    static let shared = Calendar2()
    private let store = EKEventStore()
    private(set) var granted = false

    func requestIfNeeded(_ done: @escaping (Bool) -> Void) {
        let st = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            if st == .fullAccess { granted = true; done(true); return }
            if st == .notDetermined { store.requestFullAccessToEvents { ok, _ in DispatchQueue.main.async { self.granted = ok; done(ok) } }; return }
        } else {
            if st == .authorized { granted = true; done(true); return }
            if st == .notDetermined { store.requestAccess(to: .event) { ok, _ in DispatchQueue.main.async { self.granted = ok; done(ok) } }; return }
        }
        done(false)
    }

    /// Events from now until the end of tomorrow.
    func upcoming() -> [EKEvent] {
        guard granted else { return [] }
        let cal = Calendar.current, now = Date()
        let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now))!
        let pred = store.predicateForEvents(withStart: cal.startOfDay(for: now), end: end, calendars: nil)
        return store.events(matching: pred).filter { $0.endDate > now }.sorted { $0.startDate < $1.startDate }
    }

    /// Write calendar.json for the HUD (read by hud-status.py).
    func writeCache() {
        requestIfNeeded { _ in
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            let cal = Calendar.current
            let items: [[String: Any]] = self.upcoming().prefix(8).map { e in
                ["title": e.title ?? "Event", "time": e.isAllDay ? "ALL DAY" : f.string(from: e.startDate),
                 "day": cal.isDateInToday(e.startDate) ? "today" : "tomorrow", "loc": e.location ?? ""]
            }
            let obj: [String: Any] = ["granted": self.granted, "events": items]
            if let d = try? JSONSerialization.data(withJSONObject: obj) { try? d.write(to: orbFile("calendar.json")) }
        }
    }
}

// ---- morning briefing (spoken + shown on the HUD)
final class Briefing {
    static let shared = Briefing()

    func text(greeting: Bool) -> String {
        let now = Date(), cal = Calendar.current, h = cal.component(.hour, from: now)
        let sir = orbName() == "Ultron" ? "" : ", sir"
        let hello = h < 12 ? "Good morning\(sir)." : h < 18 ? "Good afternoon\(sir)." : "Good evening\(sir)."
        let tf = DateFormatter(); tf.dateFormat = "h:mm"
        let df = DateFormatter(); df.dateFormat = "EEEE, d MMMM"
        var parts = ["\(hello) It's \(tf.string(from: now)) on \(df.string(from: now))."]
        if let w = try? String(contentsOf: orbFile("weather.txt"), encoding: .utf8) {
            let f = w.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|")
            if f.count >= 2 {
                let temp = f[1].replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "°C", with: " degrees").replacingOccurrences(of: "°F", with: " degrees")
                parts.append("Outside it's \(temp) and \(f[0].lowercased()).")
            }
        }
        let today = Calendar2.shared.upcoming().filter { cal.isDateInToday($0.startDate) || ($0.isAllDay && cal.isDateInToday($0.endDate.addingTimeInterval(-1))) }
        if !Calendar2.shared.granted { }
        else if today.isEmpty { parts.append("Your calendar is clear for the rest of today.") }
        else {
            let f = DateFormatter(); f.dateFormat = "h:mm a"
            let first = today[0]
            let when = first.isAllDay ? "all day" : "at \(f.string(from: first.startDate))"
            parts.append(today.count == 1 ? "You have one event: \(first.title ?? "an event") \(when)."
                                          : "You have \(today.count) events today. First up, \(first.title ?? "an event") \(when).")
        }
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["-g", "batt"]; p.standardOutput = pipe
        if (try? p.run()) != nil {
            p.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if let r = out.range(of: #"(\d+)%"#, options: .regularExpression) {
                let pct = Int(out[r].dropLast()) ?? 100
                if pct < 30 && !out.contains("AC Power") { parts.append("Battery is at \(pct) percent. You may want to plug in.") }
            }
        }
        parts.append("All systems are online.")
        return parts.joined(separator: " ")
    }

    func run(_ app: App, greeting: Bool = false) {
        hudAction("weather")                                     // refresh in the background for next time
        Calendar2.shared.requestIfNeeded { _ in
            let t = self.text(greeting: greeting)
            try? Date().description.write(to: orbFile("briefing-last"), atomically: true, encoding: .utf8)
            if !app.fullHUD.isOpen { app.fullHUD.open() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if let d = try? JSONSerialization.data(withJSONObject: [t]), let a = String(data: d, encoding: .utf8) {
                    app.fullHUD.js("window.jarvisBriefing && jarvisBriefing(...\(a))")
                }
                jarvisSay(t)
            }
        }
    }

    /// Called every 30 s: run once a day at briefing_time, as soon as you're at the Mac.
    func check(_ app: App) {
        guard (orbConf("briefing") ?? "off") == "on", !orbFlag("killed"),
              let hm = orbConf("briefing_time")?.split(separator: ":").compactMap({ Int($0) }), hm.count == 2 else { return }
        let cal = Calendar.current, now = Date()
        guard let due = cal.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: now), now >= due,
              now < due.addingTimeInterval(4 * 3600), userIdleSeconds() < 60 else { return }
        if let m = (try? FileManager.default.attributesOfItem(atPath: orbFile("briefing-last").path))?[.modificationDate] as? Date, m >= due { return }
        run(app)
    }
}

// ---- camera: hand gestures while the HUD is open, welcome-back greeting while you're away
final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    weak var app: App?
    private var session: AVCaptureSession?
    private let queue = DispatchQueue(label: "jarvis.camera")
    private var mode = ""                        // "gestures" | "presence" | ""
    private var lastFrame = Date.distantPast
    private var track: [(t: Date, x: CGFloat)] = []
    private var cooldown = Date.distantPast
    private var pinchFrames = 0, handVisible = false
    private var away = false, awaySince = Date.distantPast, faceFrames = 0

    init(app: App) {
        self.app = app; super.init()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        guard let app, !orbFlag("killed") else { setMode(""); return }
        let idle = userIdleSeconds()
        if idle > 300 && !away { away = true; awaySince = Date() }
        if idle < 3 && away { away = false; faceFrames = 0 }       // came back and touched the Mac: no camera needed
        let want: String
        if app.fullHUD.isOpen && orbFlag("gestures-on") { want = "gestures" }
        else if away && orbFlag("presence-on") { want = "presence" }
        else { want = "" }
        setMode(want)
    }

    private func setMode(_ m: String) {
        guard m != mode else { return }
        mode = m
        if m.isEmpty { stopSession(); return }
        if session == nil { startSession() }
        if m == "gestures" { DispatchQueue.main.async { self.app?.fullHUD.js("window.jarvisHand && jarvisHand(null)") } }
    }

    private func startSession() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: AVCaptureDevice.requestAccess(for: .video) { _ in }; mode = ""; return
        default: mode = ""; return
        }
        guard let dev = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: dev) else { mode = ""; return }
        let s = AVCaptureSession(); s.sessionPreset = .vga640x480
        let out = AVCaptureVideoDataOutput(); out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        guard s.canAddInput(input), s.canAddOutput(out) else { mode = ""; return }
        s.addInput(input); s.addOutput(out)
        session = s
        queue.async { s.startRunning() }
    }

    private func stopSession() {
        guard let s = session else { return }
        session = nil
        queue.async { s.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from c: AVCaptureConnection) {
        let m = mode
        let gap = m == "gestures" ? 1.0 / 15 : 0.5
        guard Date().timeIntervalSince(lastFrame) > gap else { return }
        lastFrame = Date()
        let h = VNImageRequestHandler(cmSampleBuffer: sb, orientation: .up)
        if m == "gestures" {
            let r = VNDetectHumanHandPoseRequest(); r.maximumHandCount = 1
            try? h.perform([r])
            guard let o = r.results?.first,
                  let wrist = try? o.recognizedPoint(.wrist), wrist.confidence > 0.4 else { hand(nil); return }
            let thumb = try? o.recognizedPoint(.thumbTip), index = try? o.recognizedPoint(.indexTip)
            // camera image is not mirrored: flip x so moving your hand right moves things right
            let x = 1 - wrist.location.x, y = wrist.location.y
            hand((x, y))
            track.append((Date(), x)); track.removeAll { Date().timeIntervalSince($0.t) > 0.45 }
            if Date() > cooldown, let first = track.first, abs(x - first.x) > 0.28 {
                gesture(x > first.x ? "right" : "left"); cooldown = Date().addingTimeInterval(1.0); track.removeAll()
            }
            if let th = thumb, let ix = index, th.confidence > 0.4, ix.confidence > 0.4, hypot(th.location.x - ix.location.x, th.location.y - ix.location.y) < 0.045 {
                pinchFrames += 1
                if pinchFrames == 4 && Date() > cooldown { gesture("pinch"); cooldown = Date().addingTimeInterval(1.5) }
            } else { pinchFrames = 0 }
        } else if m == "presence" {
            let r = VNDetectFaceRectanglesRequest()
            try? h.perform([r])
            faceFrames = (r.results?.isEmpty == false) ? faceFrames + 1 : 0
            if faceFrames >= 3 {
                faceFrames = 0
                DispatchQueue.main.async { self.welcomeBack() }
            }
        }
    }

    private func hand(_ p: (CGFloat, CGFloat)?) {
        let was = handVisible; handVisible = p != nil
        if p == nil && !was { return }
        let js = p.map { String(format: "window.jarvisHand && jarvisHand(%.3f, %.3f)", $0.0, $0.1) } ?? "window.jarvisHand && jarvisHand(null)"
        DispatchQueue.main.async { self.app?.fullHUD.js(js) }
    }

    private func gesture(_ g: String) {
        DispatchQueue.main.async {
            guard let app = self.app else { return }
            if g == "pinch" { app.fullHUD.js("window.jarvisGesture && jarvisGesture('pinch')"); app.listener.pressed(1) }
            else { app.fullHUD.js("window.jarvisGesture && jarvisGesture('\(g)')") }
        }
    }

    private func welcomeBack() {
        guard away else { return }
        away = false
        let mins = Int(Date().timeIntervalSince(awaySince) / 60) + 5
        let sir = orbName() == "Ultron" ? "" : ", sir"
        let line = mins > 90 ? "Welcome back\(sir). You were away for about \(mins / 60) hours." : "Welcome back\(sir)."
        app?.flash("WELCOME BACK")
        jarvisSay(line)
    }
}

// ---- wiring: called once from applicationDidFinishLaunching
// ---------------------------------------------------------------- system vitals
// Writes the thermal state for the HUD, warns once a day when storage runs low,
// and runs the monthly cache cleanup when autoclean-on is set.
final class Vitals {
    static let shared = Vitals()
    func volume() -> (free: Double, total: Double) {
        let path = FileManager.default.fileExists(atPath: "/System/Volumes/Data") ? "/System/Volumes/Data" : "/"
        let a = (try? FileManager.default.attributesOfFileSystem(forPath: path)) ?? [:]
        return ((a[.systemFreeSize] as? NSNumber)?.doubleValue ?? 0, (a[.systemSize] as? NSNumber)?.doubleValue ?? 1)
    }
    func thermal() -> String {
        switch ProcessInfo.processInfo.thermalState { case .fair: return "fair"; case .serious: return "serious"; case .critical: return "critical"; default: return "nominal" }
    }
    func writeThermal() { try? thermal().write(to: orbFile("thermal"), atomically: true, encoding: .utf8) }
    func today() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }
    func gb(_ b: Double) -> String { b >= 1e9 ? String(format: "%.0f gigabytes", b / 1e9) : String(format: "%.0f megabytes", b / 1e6) }

    func check() {
        writeThermal()
        // custom Claude app icon: a Claude update replaces the app and drops it, so put it back
        let icon = orbFile("icon/claude-icon.png"), tool = orbFile("bin/appicon")
        if FileManager.default.fileExists(atPath: icon.path), FileManager.default.isExecutableFile(atPath: tool.path),
           !FileManager.default.fileExists(atPath: "/Applications/Claude.app/Icon\r") {
            let p = Process(); p.executableURL = tool; p.arguments = ["ensure", icon.path]; try? p.run()
        }
        let v = volume()
        let low = v.free < 20e9 || v.free / v.total < 0.10
        let warned = (try? String(contentsOf: orbFile("storage-warned"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        if low && warned != today() {
            try? today().write(to: orbFile("storage-warned"), atomically: true, encoding: .utf8)
            jarvisSay("Sir, storage is running low. \(gb(v.free)) remaining. Say clean up storage and I'll clear the caches.")
        }
        // monthly maintenance
        if orbFlag("autoclean-on") {
            let last = ((try? String(contentsOf: orbFile("cleanup-last"), encoding: .utf8)) ?? "").split(separator: "|").first.map(String.init) ?? ""
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            let age = f.date(from: last).map { Date().timeIntervalSince($0) } ?? .infinity
            if age > 30 * 86400 && userIdleSeconds() > 120 { hudAction("cleanup", "auto") }   // wait until you step away
        }
    }

    func report() -> String {
        let v = volume()
        let pct = Int((1 - v.free / v.total) * 100)
        let batt = (try? shell("/usr/bin/pmset", "-g", "batt")) ?? ""
        let b = batt.range(of: #"\d+%"#, options: .regularExpression).map { String(batt[$0]) }
        var parts = ["All systems nominal, sir."]
        if thermal() != "nominal" { parts[0] = "Systems are running \(thermal()), sir." }
        parts.append("Storage is \(pct) percent used, \(gb(v.free)) free.")
        if let b { parts.append("Battery at \(b)" + (batt.contains("AC Power") ? ", charging." : ".")) }
        return parts.joined(separator: " ")
    }
    func shell(_ a: String...) throws -> String {
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: a[0]); p.arguments = Array(a.dropFirst()); p.standardOutput = o
        try p.run(); p.waitUntilExit()
        return String(data: o.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }
}

final class Extras {
    static var shared: Extras?
    let wake: WakeWord, camera: Camera
    weak var app: App?

    init(app: App) {
        self.app = app
        wake = WakeWord(app: app); camera = Camera(app: app)
        Extras.shared = self
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in Briefing.shared.check(app) }
        Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in Calendar2.shared.writeCache() }
        Vitals.shared.writeThermal()
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in Vitals.shared.writeThermal() }
        Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in Vitals.shared.check() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { Vitals.shared.check() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Calendar2.shared.writeCache(); hudAction("weather") }
        // scriptable commands: echo "filming mode" > ~/.claude/orb/jarvis-cmd  (same as saying it)
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            let f = orbFile("jarvis-cmd")
            guard let t = try? String(contentsOf: f, encoding: .utf8) else { return }
            try? FileManager.default.removeItem(at: f)
            let cmd = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cmd.isEmpty, !Commands.handle(cmd, app: app) { app.flash("UNKNOWN COMMAND") }
        }
        // the desktop orb pulses with your voice and Jarvis's voice
        Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak app] _ in
            guard let app, app.orbShown else { return }
            app.orb.pulse(CGFloat(max(Levels.mic, Levels.speech())))
        }
        // startup sequence: launched at login (LaunchAgent passes --login) or right after boot
        let atLogin = CommandLine.arguments.contains("--login") || ProcessInfo.processInfo.systemUptime < 240
        if atLogin && orbFlag("startup-on") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.bootSequence() }
        }
    }

    func bootSequence() {
        guard let app else { return }
        app.fullHUD.open(boot: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) {
            Calendar2.shared.requestIfNeeded { _ in
                let t = Briefing.shared.text(greeting: true)
                if let d = try? JSONSerialization.data(withJSONObject: [t]), let a = String(data: d, encoding: .utf8) {
                    app.fullHUD.js("window.jarvisBriefing && jarvisBriefing(...\(a))")
                }
                jarvisSay(t)
                try? Date().description.write(to: orbFile("briefing-last"), atomically: true, encoding: .utf8)
            }
        }
    }
}
