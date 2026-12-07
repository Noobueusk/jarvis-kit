import Cocoa
import WebKit

/// Full-screen J.A.R.V.I.S. HUD (double-click the orb). Esc or double-click closes it.
/// Loads ~/.claude/orb/hud/index.html and feeds it the orb's live state and latest reply.
final class HUDWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onEsc: (() -> Void)?
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { onEsc?() } else { super.keyDown(with: e) } }
    override func cancelOperation(_ sender: Any?) { onEsc?() }
}

final class FullHUD: NSObject, WKScriptMessageHandler {
    private var win: HUDWindow?
    private var web: WKWebView?
    private var timer: Timer?
    private let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb")

    var isOpen: Bool { win != nil }
    var onSend: ((String) -> Void)?        // text box -> Claude
    var onMic: (() -> Void)?               // mic button -> ⌘J listening

    func toggle() { isOpen ? close() : open() }

    func open() {
        let page = dir.appendingPathComponent("hud/index.html")
        guard FileManager.default.fileExists(atPath: page.path) else { return }
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main!
        let w = HUDWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = .screenSaver          // above the desktop orb and its reply popup
        w.backgroundColor = .black
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.isReleasedWhenClosed = false
        w.onEsc = { [weak self] in self?.close() }

        let cfg = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        ucc.add(self, name: "jarvis")
        cfg.userContentController = ucc
        let v = WKWebView(frame: NSRect(origin: .zero, size: screen.frame.size), configuration: cfg)
        v.autoresizingMask = [.width, .height]
        v.setValue(false, forKey: "drawsBackground")
        v.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        w.contentView = v
        win = w; web = v

        w.alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(v)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.35; w.animator().alphaValue = 1 }

        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.push() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.push() }
    }

    /// Send the live orb state and the latest reply to the page.
    private func push() {
        guard let web else { return }
        let state = ((try? String(contentsOf: dir.appendingPathComponent("state"), encoding: .utf8)) ?? "idle")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let reply = (try? String(contentsOf: dir.appendingPathComponent("hud-reply.txt"), encoding: .utf8)) ?? ""
        guard let data = try? JSONSerialization.data(withJSONObject: [state, String(reply.prefix(600))]),
              let args = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.jarvisLive && window.jarvisLive(...\(args))", completionHandler: nil)
    }

    /// Live speech from ⌘J / the mic button (nil when listening stops).
    func listening(_ text: String?) {
        guard let web else { return }
        let arg = text.flatMap { try? JSONSerialization.data(withJSONObject: [$0]) }.flatMap { String(data: $0, encoding: .utf8) }
        web.evaluateJavaScript(arg.map { "window.jarvisListening && window.jarvisListening(...\($0))" } ?? "window.jarvisListening && window.jarvisListening(null)", completionHandler: nil)
    }

    func close() {
        timer?.invalidate(); timer = nil
        guard let w = win else { return }
        win = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; w.animator().alphaValue = 0 }) { [weak self] in
            w.orderOut(nil)
            self?.web?.configuration.userContentController.removeScriptMessageHandler(forName: "jarvis")
            self?.web = nil
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        if (m.body as? String) == "close" { close(); return }
        guard let d = m.body as? [String: Any] else { return }
        if let t = d["send"] as? String, !t.trimmingCharacters(in: .whitespaces).isEmpty { onSend?(t) }
        if d["mic"] != nil { onMic?() }
    }
}
