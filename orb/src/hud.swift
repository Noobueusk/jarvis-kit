import Cocoa

// Shared HUD chrome for the ⌘T box and the reply panel:
// glowing border, corner brackets, a sweeping accent line and faint scanlines.
// Safe to call again after a resize: old chrome layers (named "hud") are replaced.
func hudStyle(_ bg: NSView, _ col: NSColor) {
    guard let L = bg.layer else { return }
    L.sublayers?.filter { $0.name == "hud" }.forEach { $0.removeFromSuperlayer() }
    let b = bg.bounds
    L.backgroundColor = NSColor(red: 0.015, green: 0.03, blue: 0.055, alpha: 0.94).cgColor
    L.cornerRadius = 6
    L.borderWidth = 1
    L.borderColor = col.withAlphaComponent(0.45).cgColor
    L.masksToBounds = false

    let wash = CAGradientLayer(); wash.name = "hud"
    wash.frame = b; wash.cornerRadius = 6
    wash.colors = [col.withAlphaComponent(0.13).cgColor, col.withAlphaComponent(0).cgColor]
    wash.startPoint = CGPoint(x: 0.5, y: 1); wash.endPoint = CGPoint(x: 0.5, y: 0.35)
    L.insertSublayer(wash, at: 0)

    let scan = CAShapeLayer(); scan.name = "hud"
    let sp = CGMutablePath()
    var y: CGFloat = 2
    while y < b.height { sp.move(to: CGPoint(x: 2, y: y)); sp.addLine(to: CGPoint(x: b.width - 2, y: y)); y += 3 }
    scan.path = sp; scan.lineWidth = 0.5
    scan.strokeColor = NSColor.white.withAlphaComponent(0.025).cgColor
    L.insertSublayer(scan, at: 1)

    let br = CAShapeLayer(); br.name = "hud"
    let p = CGMutablePath(), k: CGFloat = 10, o: CGFloat = -2
    for (x, y, dx, dy) in [(o, o, 1, 1), (b.width - o, o, -1, 1), (o, b.height - o, 1, -1), (b.width - o, b.height - o, -1, -1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        p.move(to: CGPoint(x: x, y: y + dy * k)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + dx * k, y: y))
    }
    br.path = p; br.fillColor = nil; br.lineWidth = 2
    br.strokeColor = col.cgColor
    br.shadowColor = col.cgColor; br.shadowRadius = 5; br.shadowOpacity = 1; br.shadowOffset = .zero
    L.addSublayer(br)

    let sweep = CAGradientLayer(); sweep.name = "hud"
    sweep.frame = CGRect(x: 0, y: b.height - 1.5, width: 70, height: 1.5)
    sweep.startPoint = CGPoint(x: 0, y: 0.5); sweep.endPoint = CGPoint(x: 1, y: 0.5)
    sweep.colors = [col.withAlphaComponent(0).cgColor, NSColor.white.cgColor, col.withAlphaComponent(0).cgColor]
    sweep.shadowColor = col.cgColor; sweep.shadowRadius = 4; sweep.shadowOpacity = 1; sweep.shadowOffset = .zero
    let mv = CABasicAnimation(keyPath: "position.x")
    mv.fromValue = -35; mv.toValue = b.width + 35; mv.duration = 2.4; mv.repeatCount = .infinity
    mv.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    sweep.add(mv, forKey: "mv")
    L.addSublayer(sweep)

    L.shadowColor = col.cgColor; L.shadowRadius = 12; L.shadowOpacity = 0.55; L.shadowOffset = .zero
}
