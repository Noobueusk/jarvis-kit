import Cocoa

/// Menu bar icon for the orb: click it to Hide / Show the orb (or open the full-screen HUD).
/// Hidden = ~/.claude/orb/orb-hidden exists (the orb never appears, even while Claude works).
final class OrbMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: 28)
    private let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb")
    weak var app: App?
    private var hiddenURL: URL { dir.appendingPathComponent("orb-hidden") }
    private var alwaysURL: URL { dir.appendingPathComponent("orb-always") }
    var isHidden: Bool { FileManager.default.fileExists(atPath: hiddenURL.path) }

    init(app: App) {
        self.app = app
        super.init()
        item.button?.image = OrbMenu.icon()
        item.button?.toolTip = "Jarvis orb"
        let menu = NSMenu(); menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let toggle = NSMenuItem(title: isHidden ? "Show Orb" : "Hide Orb", action: #selector(toggleOrb), keyEquivalent: "")
        toggle.target = self; menu.addItem(toggle)
        let hud = NSMenuItem(title: "Open Full-Screen HUD", action: #selector(openHUD), keyEquivalent: "")
        hud.target = self; menu.addItem(hud)
    }

    @objc func toggleOrb() {
        if isHidden {
            try? FileManager.default.removeItem(at: hiddenURL)
            FileManager.default.createFile(atPath: alwaysURL.path, contents: nil)
        } else {
            FileManager.default.createFile(atPath: hiddenURL.path, contents: nil)
            app?.replyBox.close()
        }
        item.button?.image = OrbMenu.icon(dim: isHidden)
        app?.poll()
    }

    @objc func openHUD() { app?.fullHUD.open() }

    /// A small glowing orb with an orbit ring (template-free so it keeps its cyan glow).
    static func icon(dim: Bool = false) -> NSImage {
        let s: CGFloat = 22
        let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { r in
            let a: CGFloat = dim ? 0.4 : 1
            let c = NSPoint(x: r.midX, y: r.midY)
            // soft glow
            NSGradient(colors: [NSColor(red: 0, green: 0.9, blue: 1, alpha: 0.55 * a), NSColor(red: 0, green: 0.9, blue: 1, alpha: 0)])?
                .draw(in: NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)), relativeCenterPosition: .zero)
            // sphere
            let ball = NSRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)
            NSGradient(colors: [NSColor(red: 0.92, green: 1, blue: 1, alpha: a),
                                NSColor(red: 0.1, green: 0.88, blue: 1, alpha: a),
                                NSColor(red: 0.0, green: 0.55, blue: 0.75, alpha: a)])?
                .draw(in: NSBezierPath(ovalIn: ball), relativeCenterPosition: NSPoint(x: -0.25, y: 0.3))
            NSColor(red: 0.7, green: 1, blue: 1, alpha: 0.9 * a).setStroke()
            let edge = NSBezierPath(ovalIn: ball); edge.lineWidth = 0.8; edge.stroke()
            // orbit ring
            let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 10.6, y: c.y - 3.3, width: 21.2, height: 6.6))
            var t = AffineTransform(); t.translate(x: c.x, y: c.y); t.rotate(byDegrees: -14); t.translate(x: -c.x, y: -c.y)
            ring.transform(using: t)
            NSColor(red: 0.55, green: 1, blue: 1, alpha: a).setStroke(); ring.lineWidth = 1.5; ring.stroke()
            // white-hot core
            NSColor(white: 1, alpha: a).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)).fill()
            return true
        }
        img.isTemplate = false
        return img
    }
}
