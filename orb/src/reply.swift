import Cocoa

// Shows Claude's reply to an orb-sent message (⌘J / ⌘T) above the orb,
// typed out like it's being written. Stays until you use ⌘T or ⌘J again.
// The Stop hook (speak.py) writes the reply to ~/.claude/orb/reply.txt.

let replyURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/reply.txt")
let replyYellow = NSColor(red: 1.00, green: 0.82, blue: 0.20, alpha: 1)

final class ReplyBox: NSObject {
    weak var app: App?
    var panel: NSPanel!
    var scroll: NSScrollView!
    var textView: NSTextView!
    var full: [Character] = []
    var shown = 0
    var timer: Timer?
    var lastSeen: Date?
    let w: CGFloat = 400, maxH: CGFloat = 300, headerH: CGFloat = 26, pad: CGFloat = 12
    var isOpen: Bool { panel.isVisible }

    init(app: App) {
        self.app = app
        super.init()
        lastSeen = mtime()   // don't replay an old reply on launch
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: 80),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false

        let bg = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 80))
        bg.wantsLayer = true
        bg.autoresizingMask = [.width, .height]
        panel.contentView = bg

        let tag = NSTextField(labelWithString: "◉ JARVIS")
        tag.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
        tag.textColor = replyYellow
        tag.frame = NSRect(x: pad, y: 80 - headerH + 2, width: 120, height: 16)
        tag.autoresizingMask = [.minYMargin]
        bg.addSubview(tag)
        let hint = NSTextField(labelWithString: "⌘T to reply")
        hint.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
        hint.textColor = NSColor.white.withAlphaComponent(0.35)
        hint.alignment = .right
        hint.frame = NSRect(x: w - pad - 120, y: 80 - headerH + 3, width: 120, height: 14)
        hint.autoresizingMask = [.minYMargin]
        bg.addSubview(hint)

        scroll = NSScrollView(frame: NSRect(x: pad, y: pad - 4, width: w - pad * 2, height: 80 - headerH - pad + 4))
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        textView = NSTextView(frame: scroll.bounds)
        textView.isEditable = false; textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.autoresizingMask = [.width]
        scroll.documentView = textView
        bg.addSubview(scroll)
    }

    func mtime() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: replyURL.path))?[.modificationDate] as? Date
    }

    var attrs: [NSAttributedString.Key: Any] {
        let ps = NSMutableParagraphStyle(); ps.lineSpacing = 2
        return [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white.withAlphaComponent(0.92),
                .paragraphStyle: ps]
    }

    /// called from the app's 0.25 s poll
    func check() {
        let hide = replyURL.deletingLastPathComponent().appendingPathComponent("hide-reply")
        if FileManager.default.fileExists(atPath: hide.path) {      // "/remove reply"
            try? FileManager.default.removeItem(at: hide); close()
        }
        let hud = replyURL.deletingLastPathComponent().appendingPathComponent("open-hud")
        if FileManager.default.fileExists(atPath: hud.path) {       // touch ~/.claude/orb/open-hud to toggle the HUD
            try? FileManager.default.removeItem(at: hud); app?.fullHUD.toggle()
        }
        guard let m = mtime(), m != lastSeen else { return }
        lastSeen = m
        guard let t = try? String(contentsOf: replyURL, encoding: .utf8),
              !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        show(t)
    }

    func show(_ text: String) {
        guard let app = app else { return }
        app.textBox.close()
        full = Array(text); shown = 0
        textView.string = ""

        // size the panel to fit the whole reply (up to maxH), then type into it
        let measure = NSAttributedString(string: text, attributes: attrs)
        let tw = w - pad * 2
        let r = measure.boundingRect(with: NSSize(width: tw, height: 10_000),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading])
        let h = min(maxH, ceil(r.height) + headerH + pad + 6)
        let o = app.win.frame
        panel.setFrame(NSRect(x: o.maxX - w - 8, y: o.maxY + 6, width: w, height: h), display: true)
        if let bg = panel.contentView { hudStyle(bg, replyYellow) }   // chrome sized to this reply
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        app.replyActive = true
        app.poll()

        timer?.invalidate()
        // fast typewriter: ~4 characters per frame, longer replies type faster
        let step = max(4, full.count / 90)   // whole reply written in ~1.5 s
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            let next = min(self.full.count, self.shown + step)
            let chunk = String(self.full[self.shown..<next])
            self.textView.textStorage?.append(NSAttributedString(string: chunk, attributes: self.attrs))
            self.shown = next
            self.textView.scrollToEndOfDocument(nil)
            if next >= self.full.count { t.invalidate() }
        }
    }

    func close() {
        timer?.invalidate(); timer = nil
        guard isOpen || app?.replyActive == true else { return }
        panel.orderOut(nil)
        app?.replyActive = false
        app?.poll()
    }
}
