import Cocoa
import Speech
import AVFoundation
import QuartzCore

// Claude Orb v2: an arc-reactor style HUD orb, click-through, bottom-right.
// State from ~/.claude/orb/state (idle | working | computer | waiting), written by hooks.

let stateURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/state")
let killedURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/killed")
let posURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/orb-pos.txt")
let staleAfter: TimeInterval = 300

enum OrbState: String { case idle, working, computer, waiting, listening, replying
    var color: NSColor {
        switch self {
        case .computer: return NSColor(red: 1.00, green: 0.66, blue: 0.22, alpha: 1)
        case .waiting:  return NSColor(red: 0.74, green: 0.52, blue: 1.00, alpha: 1)
        case .listening: return NSColor(red: 0.30, green: 1.00, blue: 0.70, alpha: 1)
        case .replying: return NSColor(red: 1.00, green: 0.82, blue: 0.20, alpha: 1)
        default:        return NSColor(red: 0.25, green: 0.85, blue: 1.00, alpha: 1)
        }
    }
    var label: String {
        switch self {
        case .computer: return "CONTROLLING MAC"
        case .waiting:  return "AWAITING YOU"
        case .working:  return "CLAUDE ACTIVE"
        case .listening: return "LISTENING…"
        case .replying: return "JARVIS REPLY"
        case .idle:     return ""
        }
    }
    var speed: Float { self == .computer ? 2.2 : self == .waiting ? 0.5 : self == .listening ? 1.5 : 1 }
}

func spin(_ l: CALayer, _ secs: Double, reverse: Bool = false) {
    let a = CABasicAnimation(keyPath: "transform.rotation.z")
    a.fromValue = 0; a.toValue = (reverse ? 1 : -1) * Double.pi * 2
    a.duration = secs; a.repeatCount = .infinity
    l.add(a, forKey: "spin")
}
func circlePath(_ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: 0, y: 0, width: r*2, height: r*2), transform: nil) }

final class OrbView: NSView {
    let rig = CALayer()                 // everything that spins; its speed follows state
    var glow = CAGradientLayer(), plasma = CAGradientLayer(), shine = CAGradientLayer()
    var strokes: [(CAShapeLayer, CGFloat)] = []   // (layer, alpha)
    var fills: [(CAShapeLayer, CGFloat)] = []
    var waves: [CAShapeLayer] = []
    var texts: [CATextLayer] = []
    var bars: [CAShapeLayer] = []
    var center = CGPoint.zero
    var flares: [CAGradientLayer] = []
    var radar = CAGradientLayer(), sparks = CAEmitterLayer()
    var readL = CATextLayer(), readR = CATextLayer()
    var readTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let root = layer!
        center = CGPoint(x: bounds.midX, y: bounds.maxY - 104)
        rig.frame = bounds
        root.addSublayer(rig)

        // ambient glow
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
        glow.frame = CGRect(x: center.x - 112, y: center.y - 112, width: 224, height: 224)
        glow.locations = [0, 0.35, 1]
        rig.addSublayer(glow)
        let breathe = CABasicAnimation(keyPath: "opacity")
        breathe.fromValue = 0.55; breathe.toValue = 1; breathe.duration = 1.6
        breathe.autoreverses = true; breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        glow.add(breathe, forKey: "b")

        // shockwaves
        for i in 0..<2 {
            let w = ring(r: 40, width: 1.5, alpha: 0.9)
            let g = CAAnimationGroup()
            let s = CABasicAnimation(keyPath: "transform.scale"); s.fromValue = 0.9; s.toValue = 1.9
            let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0.9; o.toValue = 0
            g.animations = [s, o]; g.duration = 2.6; g.repeatCount = .infinity
            g.timingFunction = CAMediaTimingFunction(name: .easeOut)
            g.beginTime = CACurrentMediaTime() + Double(i) * 1.3
            w.add(g, forKey: "wave"); w.opacity = 0
            waves.append(w)
        }

        // tick ring (60 fine ticks + 12 major)
        let ticks = ring(r: 66, width: 5, alpha: 0.45)
        let circ = 2 * Double.pi * 66
        ticks.lineDashPattern = [NSNumber(value: 1.2), NSNumber(value: circ / 60 - 1.2)]
        spin(ticks, 40)
        let major = ring(r: 66, width: 9, alpha: 0.85)
        major.lineDashPattern = [NSNumber(value: 2), NSNumber(value: circ / 12 - 2)]
        spin(major, 40)

        // outer segmented arcs
        let outer = ring(r: 58, width: 2.5, alpha: 0.9)
        outer.lineDashPattern = [44, 14, 10, 14].map { NSNumber(value: $0) }
        spin(outer, 9)
        let outer2 = ring(r: 52, width: 1, alpha: 0.5)
        outer2.lineDashPattern = [3, 5].map { NSNumber(value: $0) }
        spin(outer2, 14, reverse: true)

        // scanner sweep with glow
        let sweep = ring(r: 58, width: 3.5, alpha: 1)
        sweep.strokeEnd = 0.16; sweep.lineCap = .round
        sweep.shadowRadius = 6; sweep.shadowOpacity = 1; sweep.shadowOffset = .zero
        spin(sweep, 2.2, reverse: true)

        // inner arcs
        let inner = ring(r: 44, width: 4, alpha: 0.75)
        inner.lineDashPattern = [20, 8].map { NSNumber(value: $0) }
        spin(inner, 6, reverse: true)
        let inner2 = ring(r: 38, width: 1, alpha: 0.6)
        spin(inner2, 20)

        // orbiting particles
        let orbit = CALayer()
        orbit.frame = CGRect(x: center.x - 52, y: center.y - 52, width: 104, height: 104)
        rig.addSublayer(orbit)
        for k in 0..<3 {
            let a = Double(k) * 2 * Double.pi / 3
            let d = CAShapeLayer()
            let rr: CGFloat = k == 0 ? 3.2 : 2.2
            d.path = CGPath(ellipseIn: CGRect(x: -rr, y: -rr, width: rr*2, height: rr*2), transform: nil)
            d.position = CGPoint(x: 52 + cos(a) * 52, y: 52 + sin(a) * 52)
            d.shadowRadius = 5; d.shadowOpacity = 1; d.shadowOffset = .zero
            orbit.addSublayer(d); fills.append((d, 1))
        }
        spin(orbit, 3.4)

        // horizontal lens flare through the core
        let flare = CAGradientLayer()
        flare.startPoint = CGPoint(x: 0, y: 0.5); flare.endPoint = CGPoint(x: 1, y: 0.5)
        flare.frame = CGRect(x: center.x - 112, y: center.y - 0.75, width: 224, height: 1.5)
        flare.locations = [0, 0.5, 1]
        rig.addSublayer(flare); flares.append(flare)
        let fl = CABasicAnimation(keyPath: "opacity")
        fl.fromValue = 0.25; fl.toValue = 0.9; fl.duration = 1.1; fl.autoreverses = true; fl.repeatCount = .infinity
        flare.add(fl, forKey: "f")

        // spectrum ring: 72 bars that dance like a voice meter
        for k in 0..<72 {
            let a = Double(k) / 72 * 2 * Double.pi
            let b = CAShapeLayer()
            b.bounds = CGRect(x: -1, y: 0, width: 2, height: 9)
            b.anchorPoint = CGPoint(x: 0.5, y: 0)
            b.position = CGPoint(x: center.x + CGFloat(cos(a)) * 74, y: center.y + CGFloat(sin(a)) * 74)
            b.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(a) - .pi / 2))
            let bp = CGMutablePath(); bp.move(to: .zero); bp.addLine(to: CGPoint(x: 0, y: 9))
            b.path = bp; b.lineWidth = 1.6; b.lineCap = .round; b.fillColor = nil
            let d = CABasicAnimation(keyPath: "strokeEnd")
            d.fromValue = 0.15; d.toValue = 1
            d.duration = 0.18 + Double((k * 37) % 23) / 60
            d.autoreverses = true; d.repeatCount = .infinity
            d.beginTime = CACurrentMediaTime() + Double((k * 13) % 17) / 40
            b.add(d, forKey: "d")
            rig.addSublayer(b); strokes.append((b, 0.7)); bars.append(b)
        }

        // rotating text ring
        let label = "J.A.R.V.I.S  ·  JUST A RATHER VERY INTELLIGENT SYSTEM  ·  ONLINE  ·  "
        let textRing = CALayer()
        textRing.frame = CGRect(x: center.x - 92, y: center.y - 92, width: 184, height: 184)
        rig.addSublayer(textRing)
        let chars = Array(label)
        for (i, ch) in chars.enumerated() {
            let a = Double.pi / 2 - Double(i) / Double(chars.count) * 2 * Double.pi
            let t = CATextLayer()
            t.string = String(ch)
            t.font = NSFont.monospacedSystemFont(ofSize: 6.5, weight: .bold)
            t.fontSize = 6.5
            t.alignmentMode = .center
            t.contentsScale = 2
            t.bounds = CGRect(x: 0, y: 0, width: 8, height: 9)
            t.position = CGPoint(x: 92 + CGFloat(cos(a)) * 88, y: 92 + CGFloat(sin(a)) * 88)
            t.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(a) - .pi / 2))
            textRing.addSublayer(t); texts.append(t)
        }
        spin(textRing, 30, reverse: true)

        // twin counter-rotating hexagons
        for (k, r) in [CGFloat(48), 48].enumerated() {
            let hx = CAShapeLayer()
            hx.bounds = CGRect(x: -r, y: -r, width: r*2, height: r*2)
            hx.position = center
            let hp = CGMutablePath()
            for j in 0...6 {
                let a = Double(j) / 6 * 2 * Double.pi + (k == 0 ? 0 : Double.pi / 6)
                let pt = CGPoint(x: CGFloat(cos(a)) * r, y: CGFloat(sin(a)) * r)
                j == 0 ? hp.move(to: pt) : hp.addLine(to: pt)
            }
            hx.path = hp; hx.fillColor = nil; hx.lineWidth = 0.8
            rig.addSublayer(hx); strokes.append((hx, 0.35))
            spin(hx, k == 0 ? 16 : 22, reverse: k == 1)
        }

        // radar sweep: a fading wedge turning inside the hexagons
        let radarBox = CALayer()
        radarBox.frame = CGRect(x: center.x - 46, y: center.y - 46, width: 92, height: 92)
        radarBox.cornerRadius = 46; radarBox.masksToBounds = true
        radar.type = .conic
        radar.startPoint = CGPoint(x: 0.5, y: 0.5); radar.endPoint = CGPoint(x: 1, y: 0.5)
        radar.frame = radarBox.bounds
        radar.locations = [0, 0.82, 0.995, 1]
        radarBox.addSublayer(radar)
        rig.addSublayer(radarBox)
        spin(radar, 2.6, reverse: true)

        // 3D gimbal rings tilting on different axes
        var persp = CATransform3DIdentity; persp.m34 = -1.0 / 380
        let gimbal = CATransformLayer()
        gimbal.frame = bounds
        rig.addSublayer(gimbal)
        rig.sublayerTransform = persp
        for (k, cfg) in [(CGFloat(62), "x", 5.5), (CGFloat(56), "y", 7.0), (CGFloat(68), "x", 9.0)].enumerated() {
            let (r, axis, dur) = cfg
            let g = CAShapeLayer()
            g.bounds = CGRect(x: 0, y: 0, width: r*2, height: r*2)
            g.position = center
            g.path = circlePath(r); g.fillColor = nil; g.lineWidth = k == 1 ? 1.4 : 0.9
            g.lineDashPattern = k == 2 ? [2, 4].map { NSNumber(value: $0) } : nil
            g.shadowRadius = 4; g.shadowOpacity = 0.9; g.shadowOffset = .zero
            let a = CABasicAnimation(keyPath: "transform.rotation.\(axis)")
            a.fromValue = 0; a.toValue = (k == 1 ? -1 : 1) * Double.pi * 2
            a.duration = dur; a.repeatCount = .infinity
            g.add(a, forKey: "g")
            gimbal.addSublayer(g); strokes.append((g, k == 1 ? 0.75 : 0.45))
        }

        // sparks thrown off the core
        sparks.emitterPosition = center
        sparks.emitterShape = .circle
        sparks.emitterSize = CGSize(width: 64, height: 64)
        sparks.renderMode = .additive
        sparks.frame = bounds
        let cell = CAEmitterCell()
        cell.name = "spark"
        let dotImg = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { r in
            NSColor.white.setFill(); NSBezierPath(ovalIn: r).fill(); return true }
        cell.contents = dotImg.cgImage(forProposedRect: nil, context: nil, hints: nil)
        cell.birthRate = 14; cell.lifetime = 1.4; cell.lifetimeRange = 0.5
        cell.velocity = 34; cell.velocityRange = 18
        cell.emissionRange = .pi * 2
        cell.scale = 0.28; cell.scaleRange = 0.15; cell.scaleSpeed = -0.16
        cell.alphaSpeed = -0.7
        sparks.emitterCells = [cell]
        rig.addSublayer(sparks)

        // plasma core: rotating conic gradient in a circle
        let cr: CGFloat = 30
        let coreBox = CALayer()
        coreBox.frame = CGRect(x: center.x - cr, y: center.y - cr, width: cr*2, height: cr*2)
        coreBox.cornerRadius = cr; coreBox.masksToBounds = true
        rig.addSublayer(coreBox)
        plasma.type = .conic
        plasma.startPoint = CGPoint(x: 0.5, y: 0.5); plasma.endPoint = CGPoint(x: 0.5, y: 0)
        plasma.frame = coreBox.bounds.insetBy(dx: -6, dy: -6)
        coreBox.addSublayer(plasma)
        spin(plasma, 2.8)
        shine.type = .radial
        shine.startPoint = CGPoint(x: 0.5, y: 0.5); shine.endPoint = CGPoint(x: 1, y: 1)
        shine.frame = coreBox.bounds
        shine.colors = [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0.55).cgColor, NSColor.white.withAlphaComponent(0).cgColor]
        shine.locations = [0, 0.3, 1]
        coreBox.addSublayer(shine)
        // arc-reactor segments: 10 dark spokes and an inner ring over the plasma
        let spokes = CAShapeLayer()
        spokes.frame = coreBox.bounds
        let sp = CGMutablePath()
        for j in 0..<10 {
            let a = Double(j) / 10 * 2 * Double.pi
            sp.move(to: CGPoint(x: cr + CGFloat(cos(a)) * 11, y: cr + CGFloat(sin(a)) * 11))
            sp.addLine(to: CGPoint(x: cr + CGFloat(cos(a)) * cr, y: cr + CGFloat(sin(a)) * cr))
        }
        sp.addEllipse(in: CGRect(x: cr - 11, y: cr - 11, width: 22, height: 22))
        spokes.path = sp; spokes.fillColor = nil; spokes.lineWidth = 2.2
        spokes.strokeColor = NSColor(red: 0.01, green: 0.03, blue: 0.06, alpha: 0.55).cgColor
        coreBox.addSublayer(spokes)
        spin(spokes, 12)
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 0.88; pulse.toValue = 1.05; pulse.duration = 0.8
        pulse.autoreverses = true; pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        coreBox.add(pulse, forKey: "p")
        let rim = ring(r: cr, width: 1.5, alpha: 1)
        rim.shadowRadius = 8; rim.shadowOpacity = 1; rim.shadowOffset = .zero
        rim.add(pulse, forKey: "p")

        for (t, x, al) in [(readL, CGFloat(6), CATextLayerAlignmentMode.left), (readR, bounds.width - 86, .right)] {
            t.frame = CGRect(x: x, y: bounds.height - 20, width: 80, height: 18)
            t.font = NSFont.monospacedSystemFont(ofSize: 7, weight: .semibold); t.fontSize = 7
            t.alignmentMode = al; t.contentsScale = 2
            root.addSublayer(t)
        }
        let fmt = DateFormatter(); fmt.dateFormat = "HH:mm:ss"
        var n = 0
        readTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            n += 1
            self.readL.string = "SYS \(fmt.string(from: Date()))\nPWR \(380 + (n * 7) % 40)%"
            self.readR.string = String(format: "0x%04X\nCORE %.1fK", (n * 2654435761) & 0xFFFF, 2.8 + Double(n % 9) / 10)
        }
    }

    /// boot-up: rings spring in from the centre with a bright flash
    func boot() {
        let sc = CASpringAnimation(keyPath: "transform.scale")
        sc.fromValue = 0.35; sc.toValue = 1; sc.damping = 9; sc.initialVelocity = 6
        sc.duration = sc.settlingDuration
        let op = CABasicAnimation(keyPath: "opacity"); op.fromValue = 0; op.toValue = 1; op.duration = 0.35
        rig.add(sc, forKey: "boot"); rig.add(op, forKey: "bootO")
        let flash = CAShapeLayer()
        flash.bounds = CGRect(x: 0, y: 0, width: 60, height: 60); flash.position = center
        flash.path = circlePath(30); flash.fillColor = nil; flash.lineWidth = 3
        flash.strokeColor = NSColor.white.cgColor
        flash.shadowColor = (strokes.first?.0.shadowColor) ?? NSColor.white.cgColor
        flash.shadowRadius = 10; flash.shadowOpacity = 1; flash.shadowOffset = .zero
        layer?.addSublayer(flash)
        let g = CAAnimationGroup()
        let s1 = CABasicAnimation(keyPath: "transform.scale"); s1.fromValue = 0.3; s1.toValue = 3.4
        let o1 = CABasicAnimation(keyPath: "opacity"); o1.fromValue = 1; o1.toValue = 0
        g.animations = [s1, o1]; g.duration = 0.7; g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        g.isRemovedOnCompletion = false; g.fillMode = .forwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { flash.removeFromSuperlayer() }
        flash.add(g, forKey: "f")
        CATransaction.commit()
    }
    required init?(coder: NSCoder) { fatalError() }

    @discardableResult func ring(r: CGFloat, width: CGFloat, alpha: CGFloat) -> CAShapeLayer {
        let l = CAShapeLayer()
        l.bounds = CGRect(x: 0, y: 0, width: r*2, height: r*2)
        l.position = center
        l.path = circlePath(r); l.fillColor = nil; l.lineWidth = width
        rig.addSublayer(l); strokes.append((l, alpha))
        return l
    }

    func apply(_ s: OrbState) {
        let col = s.color
        let light = col.blended(withFraction: 0.55, of: .white)!
        let dark = col.blended(withFraction: 0.55, of: .black)!
        CATransaction.begin(); CATransaction.setAnimationDuration(0.6)
        glow.colors = [col.withAlphaComponent(0.6).cgColor, col.withAlphaComponent(0.2).cgColor, col.withAlphaComponent(0).cgColor]
        plasma.colors = [col, light, dark, col, NSColor.white, col, dark, col].map { $0.cgColor }
        for (l, a) in strokes { l.strokeColor = col.withAlphaComponent(a).cgColor; l.shadowColor = col.cgColor }
        for (l, a) in fills { l.fillColor = light.withAlphaComponent(a).cgColor; l.shadowColor = col.cgColor }
        for t in texts { t.foregroundColor = light.withAlphaComponent(0.8).cgColor }
        for f in flares { f.colors = [col.withAlphaComponent(0).cgColor, light.cgColor, col.withAlphaComponent(0).cgColor] }
        radar.colors = [col.withAlphaComponent(0).cgColor, col.withAlphaComponent(0.05).cgColor, col.withAlphaComponent(0.55).cgColor, col.withAlphaComponent(0).cgColor]
        sparks.setValue(light.cgColor, forKeyPath: "emitterCells.spark.color")
        sparks.birthRate = s == .computer ? 2.2 : s == .listening ? 1.6 : 1
        for t in [readL, readR] { t.foregroundColor = col.withAlphaComponent(0.75).cgColor }
        CATransaction.commit()
        // change spin speed smoothly without jumping
        let now = CACurrentMediaTime()
        rig.timeOffset = rig.convertTime(now, from: nil)
        rig.beginTime = now
        rig.speed = s.speed
    }
}

final class HaloView: NSView {
    // targeting reticle that follows the mouse while Claude controls the Mac
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let amber = NSColor(red: 1, green: 0.66, blue: 0.22, alpha: 1)
        func shape(_ path: CGPath, _ w: CGFloat, _ a: CGFloat) -> CAShapeLayer {
            let l = CAShapeLayer(); l.frame = bounds; l.path = path
            l.fillColor = nil; l.strokeColor = amber.withAlphaComponent(a).cgColor; l.lineWidth = w
            l.shadowColor = amber.cgColor; l.shadowRadius = 6; l.shadowOpacity = 1; l.shadowOffset = .zero
            layer?.addSublayer(l); return l
        }
        let outer = shape(CGPath(ellipseIn: CGRect(x: c.x-26, y: c.y-26, width: 52, height: 52), transform: nil), 2, 0.95)
        outer.lineDashPattern = [18, 9].map { NSNumber(value: $0) }
        spin(outer, 1.6)
        let p = CGMutablePath()
        for (dx, dy) in [(1,1),(1,-1),(-1,1),(-1,-1)] as [(CGFloat,CGFloat)] {
            let x = c.x + dx*16, y = c.y + dy*16
            p.move(to: CGPoint(x: x, y: y - dy*6)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - dx*6, y: y))
        }
        let brackets = shape(p, 2, 1)
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 1.15; pulse.toValue = 0.85; pulse.duration = 0.55
        pulse.autoreverses = true; pulse.repeatCount = .infinity
        brackets.add(pulse, forKey: "p")
        let dot = shape(CGPath(ellipseIn: CGRect(x: c.x-2, y: c.y-2, width: 4, height: 4), transform: nil), 0, 1)
        dot.fillColor = amber.cgColor
    }
    required init?(coder: NSCoder) { fatalError() }
}

func overlayWindow(_ rect: NSRect) -> NSWindow {
    let w = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    w.hidesOnDeactivate = false; w.becomesKeyOnlyIfNeeded = true
    w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
    w.ignoresMouseEvents = true
    w.level = .screenSaver
    w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    w.alphaValue = 0
    return w
}

final class App: NSObject, NSApplicationDelegate {
    let size = NSSize(width: 240, height: 248)
    var win: NSWindow!, haloParts: [NSWindow] = [], orb: Orb3DView!, label: NSTextField!, dot: NSView!
    var state: OrbState = .idle
    var orbShown = false
    var mouseTimer: Timer?
    var override: OrbState?
    var listener: Listener!
    var textBox: TextBox!
    var replyBox: ReplyBox!
    let fullHUD = FullHUD()
    var orbMenu: OrbMenu?
    var replyActive = false
    var flashWork: DispatchWorkItem?

    func setLabel(_ text: String, _ col: NSColor) {
        var t = text
        if t.count > 24 { t = "…" + String(t.suffix(23)) }
        label.attributedStringValue = NSAttributedString(string: t, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: col.blended(withFraction: 0.35, of: .white)!,
            .kern: 1.2])
    }
    func setListening(_ text: String) {
        flashWork?.cancel()
        override = .listening; poll()
        setLabel(text, OrbState.listening.color)
        fullHUD.listening(text)
    }
    func endListening() { override = nil; poll(); fullHUD.listening(nil) }
    func flash(_ msg: String) {
        override = .waiting; poll(); setLabel(msg, OrbState.waiting.color)
        flashWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.override = nil; self?.poll() }
        flashWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        if FileManager.default.fileExists(atPath: killedURL.path) { NSApp.terminate(nil); return }
        listener = Listener(app: self)
        listener.install()
        // keep the Jarvis Discord bot running (only if it has been set up)
        let runBot = {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/discord/run.sh").path]
            try? p.run()
        }
        runBot()
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in runBot() }
        textBox = TextBox(app: self)
        replyBox = ReplyBox(app: self)
        win = overlayWindow(NSRect(origin: .zero, size: size))
        orb = Orb3DView(frame: NSRect(origin: .zero, size: size))
        win.contentView = orb
        orbMenu = OrbMenu(app: self)
        _ = Extras(app: self)                 // wake word, commands, briefing, camera, voice pulse
        orb.onDoubleClick = { [weak self] in self?.fullHUD.toggle() }
        fullHUD.onSend = { [weak self] t in
            let l = t.lowercased().trimmingCharacters(in: .whitespaces)
            if l == "/killswitch" { self?.listener.engageKillswitch() }
            else if ["/remove reply", "/remove-reply", "/hide reply"].contains(l) { self?.replyBox.close() }
            else { self?.listener.send(t, spoken: false) }
        }
        fullHUD.onMic = { [weak self] in self?.listener.pressed(1) }
        fullHUD.onAction = { [weak self] a, v in
            guard let self else { return }
            switch a {
            case "killswitch": self.fullHUD.close(); self.listener.engageKillswitch()
            case "replyclose": self.replyBox.close()
            case "briefnow": Briefing.shared.run(self)
            case "protocolrun": Commands.runProtocol(v, self)
            case "routine": Commands.routine(v, self)
            case "screen": Commands.askAboutScreen("What's on my screen right now? Give me a short summary.", self)
            case "calendar": Calendar2.shared.writeCache(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.fullHUD.pushStatus() }
            case "wake":
                self.fullHUD.runAction(a, v)
                if v == "on" { SFSpeechRecognizer.requestAuthorization { _ in }; AVCaptureDevice.requestAccess(for: .audio) { _ in } }
            case "type": self.fullHUD.close(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.textBox.open() }
            case "orb":
                if (v == "hide") != (self.orbMenu?.isHidden ?? false) { self.orbMenu?.toggleOrb() }
                self.fullHUD.pushStatus()
            default: self.fullHUD.runAction(a, v)
            }
        }
        orb.onMoved = { o in try? "\(Int(o.x)) \(Int(o.y))".write(to: posURL, atomically: true, encoding: .utf8) }
        // only grab the mouse while it is over the orb itself, so the corner stays click-through
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, self.win.isVisible, !self.orb.movingWindow else { return }
            let m = NSEvent.mouseLocation, f = self.win.frame
            let c = NSPoint(x: f.minX + f.width / 2, y: f.minY + 30 + (f.height - 30) / 2)
            let r = 80 * self.orb.zoom
            let over = hypot(m.x - c.x, m.y - c.y) < r || (f.insetBy(dx: 30, dy: 0).contains(m) && m.y < f.minY + 30)
            let busy = NSEvent.pressedMouseButtons != 0 && !over
            if !busy && self.win.ignoresMouseEvents == over { self.win.ignoresMouseEvents = !over }
        }

        let pill = NSView(frame: NSRect(x: 30, y: 6, width: size.width - 60, height: 24))
        pill.wantsLayer = true
        pill.layer?.backgroundColor = NSColor(red: 0.02, green: 0.04, blue: 0.07, alpha: 0.78).cgColor
        pill.layer?.cornerRadius = 4
        pill.layer?.borderWidth = 1
        orb.addSubview(pill)
        dot = NSView(frame: NSRect(x: 10, y: 9, width: 6, height: 6))
        dot.wantsLayer = true; dot.layer?.cornerRadius = 3
        let blink = CABasicAnimation(keyPath: "opacity")
        blink.fromValue = 1; blink.toValue = 0.15; blink.duration = 0.7; blink.autoreverses = true; blink.repeatCount = .infinity
        dot.layer?.add(blink, forKey: "blink")
        pill.addSubview(dot)
        label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: 20, y: 4, width: pill.frame.width - 26, height: 15)
        label.alignment = .center
        pill.addSubview(label)
        pillView = pill
        position()
        win.orderFrontRegardless()

        // the halo is 4 strips around the cursor with an empty 24x24 centre, so the
        // cursor tip itself is never covered by an orb window (clicks there are never blocked)
        for r in haloRects {
            let w = overlayWindow(NSRect(origin: .zero, size: r.size))
            let box = NSView(frame: NSRect(origin: .zero, size: r.size))
            box.wantsLayer = true; box.layer?.masksToBounds = true
            box.addSubview(HaloView(frame: NSRect(x: -r.minX, y: -r.minY, width: 72, height: 72)))
            w.contentView = box
            w.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            w.alphaValue = 1
            haloParts.append(w)
        }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.position() }
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            if FileManager.default.fileExists(atPath: killedURL.path) { NSApp.terminate(nil) }
            let req = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/snap-request")
            if FileManager.default.fileExists(atPath: req.path), let w = self?.win {
                try? FileManager.default.removeItem(at: req)
                _ = w
                if let snap = self?.orb.scnView.snapshot(), let tiff = snap.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                    let a = rep.colorAt(x: 6, y: 6)?.alphaComponent ?? -1
                    let out = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/orb-snap.png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: out)
                    try? String(format: "corner alpha %.2f, size %dx%d", a, rep.pixelsWide, rep.pixelsHigh)
                        .write(to: out.deletingPathExtension().appendingPathExtension("txt"), atomically: true, encoding: .utf8)
                }
            }
            self?.replyBox.check(); self?.poll() }
        poll()
    }
    var pillView: NSView!

    func position() {
        if let t = try? String(contentsOf: posURL, encoding: .utf8) {
            let n = t.split(separator: " ").compactMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            if n.count == 2, NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -100, dy: -100).contains(NSPoint(x: n[0] + 120, y: n[1] + 120)) }) {
                win.setFrameOrigin(NSPoint(x: n[0], y: n[1])); return
            }
        }
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        win.setFrameOrigin(NSPoint(x: vf.maxX - size.width - 8, y: vf.minY + 8))
    }

    func readState() -> OrbState {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: stateURL.path),
              let mod = attrs[.modificationDate] as? Date,
              let raw = try? String(contentsOf: stateURL, encoding: .utf8) else { return .idle }
        let s = OrbState(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .idle
        if s != .idle && s != .waiting && Date().timeIntervalSince(mod) > staleAfter { return .idle }
        return s
    }

    func poll() {
        let base = readState()
        let s = override ?? ((base == .idle && replyActive) ? .replying : base)
        // orb-always: keep the orb on screen even when Claude is idle
        let od = stateURL.deletingLastPathComponent()
        let show = !FileManager.default.fileExists(atPath: od.appendingPathComponent("orb-hidden").path)   // menu bar: Hide Orb
            && (s != .idle || FileManager.default.fileExists(atPath: od.appendingPathComponent("orb-always").path))
        guard s != state || show != orbShown else { return }
        state = s; orbShown = show
        if show {
            orb.apply(s)
            let col = s.color
            setLabel(s.label.isEmpty ? "STANDING BY" : s.label, col)
            dot.layer?.backgroundColor = col.cgColor
            pillView.layer?.borderColor = col.withAlphaComponent(0.45).cgColor
            position()
        }
        // fully remove hidden windows (an alpha-0 window still sits on screen and blocks clicks)
        orb.scnView.isPlaying = show; orb.scnView.rendersContinuously = show   // no 3D rendering while hidden
        if show { let wasHidden = !win.isVisible || win.alphaValue < 0.05; win.orderFrontRegardless(); if wasHidden { orb.boot() } }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.5
            win.animator().alphaValue = show ? 1 : 0
        }, completionHandler: { [weak self] in
            guard let self = self, !self.orbShown else { return }
            self.win.orderOut(nil)
        })
        if s == .computer { startHalo() } else { stopHalo() }
    }

    // strips of the 72x72 halo (origin = halo's bottom-left), leaving the centre 24x24 empty
    let haloRects = [NSRect(x: 0, y: 48, width: 72, height: 24), NSRect(x: 0, y: 0, width: 72, height: 24),
                     NSRect(x: 0, y: 24, width: 24, height: 24), NSRect(x: 48, y: 24, width: 24, height: 24)]
    func placeHalo(_ p: NSPoint) {
        for (w, r) in zip(haloParts, haloRects) { w.setFrameOrigin(NSPoint(x: p.x - 36 + r.minX, y: p.y - 36 + r.minY)) }
    }
    func startHalo() {
        mouseTimer?.invalidate()
        placeHalo(NSEvent.mouseLocation)
        haloParts.forEach { $0.orderFrontRegardless() }
        mouseTimer = Timer.scheduledTimer(withTimeInterval: 1.0/60, repeats: true) { [weak self] _ in
            self?.placeHalo(NSEvent.mouseLocation)
        }
    }
    func stopHalo() {
        mouseTimer?.invalidate(); mouseTimer = nil
        haloParts.forEach { $0.orderOut(nil) }
    }
}

if CommandLine.arguments.contains("--ax-dump") { runAXDump(); exit(0) }
if let i = CommandLine.arguments.firstIndex(of: "--render-orb"), CommandLine.arguments.count > i + 2 {
    let v = Orb3DView(frame: NSRect(x: 0, y: 0, width: 240, height: 248))
    v.renderPNG(to: CommandLine.arguments[i + 1], state: OrbState(rawValue: CommandLine.arguments[i + 2]) ?? .working)
    exit(0)
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
