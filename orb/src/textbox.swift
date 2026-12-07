import Cocoa

// Cmd+T anywhere: a small Jarvis text box pops up above the orb.
// Return sends the text to Claude in the background (same path as Cmd+J voice),
// Esc or clicking elsewhere closes it. It never switches apps or Spaces.

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class TextBox: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    weak var app: App?
    var panel: KeyPanel!
    var field: NSTextField!
    var prevApp: NSRunningApplication?
    let w: CGFloat = 400, h: CGFloat = 44

    init(app: App) {
        self.app = app
        super.init()
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.delegate = self

        let bg = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        bg.wantsLayer = true
        let teal = OrbState.listening.color
        hudStyle(bg, teal)
        panel.contentView = bg

        let tag = NSTextField(labelWithString: "◉ JARVIS ›")
        tag.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
        tag.textColor = teal
        tag.frame = NSRect(x: 12, y: 13, width: 80, height: 18)
        bg.addSubview(tag)

        field = NSTextField(frame: NSRect(x: 94, y: 11, width: w - 106, height: 22))
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 14)
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(string: "Type a command, Return to send",
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.35), .font: NSFont.systemFont(ofSize: 14)])
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        bg.addSubview(field)
    }

    var isOpen: Bool { panel.isVisible }

    func toggle() { isOpen ? close() : open() }

    func open() {
        guard let app = app else { return }
        prevApp = NSWorkspace.shared.frontmostApplication
        app.replyBox.close()
        let o = app.win.frame
        panel.setFrameOrigin(NSPoint(x: o.maxX - w - 8, y: o.maxY + 6))
        field.stringValue = ""
        app.setListening("TYPE TO JARVIS")
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(field)
        NSSound(named: "Tink")?.play()
    }

    func close() {
        guard isOpen else { return }
        panel.orderOut(nil)
        app?.endListening()
    }

    func submit() {
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        close()
        guard !text.isEmpty else { return }
        if text.lowercased() == "/killswitch" { app?.listener.engageKillswitch(); return }
        if ["/remove reply", "/remove-reply", "/hide reply"].contains(text.lowercased()) { app?.replyBox.close(); return }
        app?.listener.send(text, spoken: false, marker: "\u{1}typed-cmdt")   // ⌘T: reply shows on the orb
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { submit(); return true }
        if sel == #selector(NSResponder.cancelOperation(_:)) { close(); return true }
        return false
    }

    func windowDidResignKey(_ n: Notification) { close() }
}
