import Cocoa
import SceneKit
import simd

// 3D Jarvis orb (SceneKit): plasma shell with electric veins, a 3D particle sphere,
// a blazing core with bloom, two tilted orbital rings, drifting shards and a light flare.
// Same interface as the old 2D OrbView: init(frame:), apply(_:), boot().

final class Orb3DView: NSView {
    let scnView: SCNView
    let scene = SCNScene()
    let world = SCNNode()                 // everything; scaled by boot()
    var tinted: [(SCNMaterial, CGFloat)] = []   // (material, alpha) recoloured per state; white parts are left white
    var shell: SCNMaterial!
    var glows: [SCNMaterial] = []           // image sprites tinted through multiply
    var spinners: [(SCNNode, String)] = []
    let sphereArea: NSRect
    var zoom: CGFloat = 1                  // scroll / pinch to resize
    var spinVel = CGPoint.zero             // inertia after a flick
    var lastDrag = CGPoint.zero, dragTime = Date()
    var movingWindow = false, grabOffset = CGPoint.zero
    var inertia: Timer?
    var onMoved: ((NSPoint) -> Void)?
    var onDoubleClick: (() -> Void)?       // double-click: open the full-screen HUD      // window moved by the user: remember where

    override init(frame: NSRect) {
        sphereArea = NSRect(x: 0, y: 30, width: frame.width, height: frame.height - 30)
        scnView = SCNView(frame: sphereArea, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .clear
        build(scene)
        scnView.scene = scene
        scnView.backgroundColor = .clear
        scnView.wantsLayer = true
        scnView.layer?.isOpaque = false
        scnView.antialiasingMode = .multisampling4X
        scnView.isPlaying = true
        scnView.rendersContinuously = true
        scnView.preferredFramesPerSecond = 30
        addSubview(scnView)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// SCNView's Metal layer is opaque by default on macOS, which paints a black box behind the orb.
    func clearBackdrop() {
        scnView.layer?.isOpaque = false
        scnView.layer?.backgroundColor = .clear
        if let ml = scnView.layer as? CAMetalLayer { ml.isOpaque = false; ml.backgroundColor = .clear }
        scnView.layer?.sublayers?.forEach { $0.isOpaque = false; $0.backgroundColor = .clear }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        clearBackdrop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.clearBackdrop() }
    }

    // ---- scene ----
    func constant(_ c: NSColor, add: Bool = true) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = c
        m.blendMode = add ? .add : .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        if c != .white { tinted.append((m, c.alphaComponent)) }
        return m
    }

    func radialImage(_ size: Int, stops: [(CGFloat, CGFloat)]) -> NSImage {
        // premultiplied soft radial sprite drawn with Core Graphics
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colors = stops.map { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: $0.1) } as CFArray   // fade to transparent, not to black
        let g = CGGradient(colorsSpace: cs, colors: colors, locations: stops.map { $0.0 })!
        let c = CGPoint(x: size / 2, y: size / 2)
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(size) / 2, options: [])
        return NSImage(cgImage: ctx.makeImage()!, size: NSSize(width: size, height: size))
    }

    func build(_ scene: SCNScene) {
        scene.background.contents = nil          // nil (not .clear) keeps the view see-through
        scene.rootNode.addChildNode(world)

        let cam = SCNCamera()
        cam.fieldOfView = 30
        cam.wantsHDR = true
        cam.bloomIntensity = 0.9
        cam.bloomThreshold = 0.55
        cam.bloomBlurRadius = 8
        cam.wantsExposureAdaptation = false
        cam.zNear = 0.1
        let camNode = SCNNode(); camNode.camera = cam
        camNode.position = SCNVector3(0, 0.05, 6.2)
        scene.rootNode.addChildNode(camNode)

        let tilt = SCNNode()                 // whole sphere leans slightly toward the viewer
        tilt.eulerAngles = SCNVector3(0.32, 0, 0.08)
        world.addChildNode(tilt)

        // soft outer glow sprite (always faces the camera)
        let glow = SCNNode(geometry: SCNPlane(width: 3.6, height: 3.6))
        glow.geometry!.firstMaterial = constant(.white)
        glow.geometry!.firstMaterial!.diffuse.contents = radialImage(256, stops: [(0, 0.30), (0.4, 0.10), (1, 0)])
        glows.append(glow.geometry!.firstMaterial!)
        glow.constraints = [SCNBillboardConstraint()]
        glow.renderingOrder = -10
        world.addChildNode(glow)

        // plasma shell: fresnel rim + crawling electric veins (Metal shader modifier)
        let shellGeo = SCNSphere(radius: 1.0); shellGeo.segmentCount = 96
        shell = SCNMaterial()
        shell.lightingModel = .constant
        shell.blendMode = .add
        shell.writesToDepthBuffer = false
        shell.isDoubleSided = false
        shell.diffuse.contents = NSColor.black
        shell.shaderModifiers = [.fragment: """
        #pragma arguments
        float3 tint;
        #pragma body
        float3 n = normalize(_surface.normal);
        float3 v = normalize(_surface.view);
        float fres = pow(1.0 - abs(dot(n, v)), 3.0);
        float t = scn_frame.time;
        float3 p = _surface.position * 2.6;
        float a = sin(p.x * 3.1 + t * 1.7 + sin(p.y * 4.3 - t * 1.1) * 1.8);
        float b = sin(p.y * 3.7 - t * 1.3 + sin(p.z * 5.1 + t * 0.9) * 1.6);
        float c = sin(p.z * 4.2 + t * 2.1 + sin(p.x * 3.3 + t * 1.4) * 1.7);
        float vein = 1.0 - min(abs(a * b), abs(b * c));
        float bolt = pow(smoothstep(0.80, 1.0, vein), 3.0);
        float flick = 0.75 + 0.25 * sin(t * 23.0 + p.x * 9.0);
        float3 col = tint * (fres * 0.9 + bolt * 1.4 * flick + 0.015) + float3(bolt * 0.22 * flick);
        _output.color = float4(col, 1.0);
        """]
        shell.setValue(SCNVector3(0.3, 0.8, 1.0), forKey: "tint")
        shellGeo.firstMaterial = shell
        let shellNode = SCNNode(geometry: shellGeo)
        tilt.addChildNode(shellNode)
        spin(shellNode, axis: SCNVector3(0, 1, 0.15), secs: 14, key: "shell")

        // 3D particle sphere (fibonacci points, a little jitter)
        var pts: [SCNVector3] = []
        let N = 2200
        for i in 0..<N {
            let y = 1 - (Double(i) + 0.5) / Double(N) * 2
            let r = sqrt(1 - y * y), th = Double(i) * 2.399963
            let j = 1.0 + Double((i * 7919) % 100) / 100 * 0.09 - 0.02
            pts.append(SCNVector3(cos(th) * r * j, y * j, sin(th) * r * j))
        }
        let src = SCNGeometrySource(vertices: pts)
        let el = SCNGeometryElement(indices: Array(0..<Int32(N)), primitiveType: .point)
        el.pointSize = 2.2
        el.minimumPointScreenSpaceRadius = 0.8
        el.maximumPointScreenSpaceRadius = 2.2
        let dots = SCNNode(geometry: SCNGeometry(sources: [src], elements: [el]))
        dots.geometry!.firstMaterial = constant(NSColor(red: 0.6, green: 0.9, blue: 1, alpha: 0.9))
        tilt.addChildNode(dots)
        spin(dots, axis: SCNVector3(0, 1, 0), secs: 22, key: "dots")

        // blazing core
        let core = SCNNode(geometry: SCNSphere(radius: 0.13))
        core.geometry!.firstMaterial = constant(.white)
        core.geometry!.firstMaterial!.diffuse.contents = NSColor(white: 1, alpha: 1)
        tilt.addChildNode(core)
        let coreGlow = SCNNode(geometry: SCNPlane(width: 0.9, height: 0.9))
        coreGlow.geometry!.firstMaterial = constant(.white)
        coreGlow.geometry!.firstMaterial!.diffuse.contents = radialImage(128, stops: [(0, 1), (0.18, 0.55), (0.5, 0.12), (1, 0)])
        glows.append(coreGlow.geometry!.firstMaterial!)
        coreGlow.constraints = [SCNBillboardConstraint()]
        tilt.addChildNode(coreGlow)
        let pulse = SCNAction.repeatForever(.sequence([.scale(to: 1.18, duration: 0.6), .scale(to: 0.9, duration: 0.6)]))
        coreGlow.runAction(pulse, forKey: "pulse")

        // two tilted orbital rings
        for (k, cfg) in [(1.55, 0.22, 0.10), (1.32, -0.30, -0.22)].enumerated() {
            let (rr, tx, tz) = cfg
            let ring = SCNNode(geometry: SCNTorus(ringRadius: CGFloat(rr), pipeRadius: k == 0 ? 0.010 : 0.007))
            (ring.geometry as! SCNTorus).ringSegmentCount = 160
            ring.geometry!.firstMaterial = constant(NSColor(red: 0.5, green: 0.85, blue: 1, alpha: 1))
            let holder = SCNNode(); holder.eulerAngles = SCNVector3(tx, 0, tz)
            holder.addChildNode(ring); world.addChildNode(holder)
            spin(ring, axis: SCNVector3(0, 1, 0), secs: k == 0 ? 9 : 13, key: "ring\(k)", reverse: k == 1)
            // a bright bead running around each ring
            let bead = SCNNode(geometry: SCNSphere(radius: 0.035))
            bead.geometry!.firstMaterial = constant(.white)
            bead.position = SCNVector3(rr, 0, 0)
            ring.addChildNode(bead)
        }

        // drifting shards
        let shards = SCNNode(); world.addChildNode(shards)
        for i in 0..<16 {
            let s = CGFloat(0.035 + Double((i * 37) % 10) / 160)
            let g: SCNGeometry = i % 2 == 0 ? SCNPyramid(width: s, height: s * 1.4, length: s) : SCNBox(width: s, height: s * 0.6, length: s * 1.2, chamferRadius: 0)
            g.firstMaterial = constant(NSColor(red: 0.4, green: 0.75, blue: 1, alpha: 0.55))
            let n = SCNNode(geometry: g)
            let a = Double(i) / 16 * 2 * .pi, rad = 1.35 + Double((i * 53) % 10) / 18
            n.position = SCNVector3(cos(a) * rad, Double((i * 29) % 11) / 11 * 1.6 - 0.8, sin(a) * rad)
            n.runAction(.repeatForever(.rotateBy(x: 1.3, y: 2.1, z: 0.7, duration: 3 + Double(i % 5))))
            shards.addChildNode(n)
        }
        spin(shards, axis: SCNVector3(0, 1, 0), secs: 30, key: "shards")

        // horizontal light flare
        let flare = SCNNode(geometry: SCNPlane(width: 4.2, height: 0.025))
        flare.geometry!.firstMaterial = constant(.white)
        flare.geometry!.firstMaterial!.diffuse.contents = NSImage(size: NSSize(width: 256, height: 4), flipped: false) { r in
            NSGradient(colors: [.clear, .white, .clear])!.draw(in: r, angle: 0); return true }
        glows.append(flare.geometry!.firstMaterial!)
        flare.position = SCNVector3(0, 0, 1.2)
        world.addChildNode(flare)
        flare.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.25, duration: 0.9), .fadeOpacity(to: 0.6, duration: 0.9)])))
    }

    func spin(_ n: SCNNode, axis: SCNVector3, secs: Double, key: String, reverse: Bool = false) {
        let act = SCNAction.repeatForever(.rotate(by: (reverse ? -1 : 1) * 2 * .pi, around: axis, duration: secs))
        n.runAction(act, forKey: key)
        spinners.append((n, key))
    }

    // ---- same interface as the 2D orb ----
    func apply(_ s: OrbState, animated: Bool = true) {
        let col = s.color.usingColorSpace(.sRGB) ?? s.color
        let light = col.blended(withFraction: 0.18, of: .white)!
        SCNTransaction.begin(); SCNTransaction.animationDuration = animated ? 0.6 : 0
        for (m, a) in tinted { m.diffuse.contents = light.withAlphaComponent(a) }
        for m in glows { m.multiply.contents = light }
        shell.setValue(SCNVector3(col.redComponent, col.greenComponent, col.blueComponent), forKey: "tint")
        SCNTransaction.commit()
        clearBackdrop()
        let speed = CGFloat(s.speed)
        for (n, k) in spinners { n.action(forKey: k)?.speed = speed }
    }

    func boot() {
        world.removeAction(forKey: "boot")
        world.scale = SCNVector3(0.25*zoom, 0.25*zoom, 0.25*zoom)
        world.opacity = 0
        let grow = SCNAction.group([.fadeIn(duration: 0.35), .scale(to: zoom, duration: 0.55)])
        grow.timingMode = .easeOut
        world.runAction(grow, forKey: "boot")
    }

    // ---- grab it: drag = turn it in 3D, ⌥-drag or drag the label = move it, scroll/pinch = size, double-click = reset ----
    override func hitTest(_ p: NSPoint) -> NSView? { frame.contains(p) ? self : nil }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    func turn(dx: CGFloat, dy: CGFloat) {
        let k: CGFloat = 0.012
        let qy = simd_quatf(angle: Float(dx * k), axis: SIMD3(0, 1, 0))     // screen-space axes
        let qx = simd_quatf(angle: Float(-dy * k), axis: SIMD3(1, 0, 0))
        world.simdOrientation = simd_normalize(qx * qy * world.simdOrientation)
    }
    override func mouseDown(with e: NSEvent) {
        inertia?.invalidate(); spinVel = .zero
        if e.clickCount == 2 && !e.modifierFlags.contains(.option), let open = onDoubleClick {
            open(); return                           // double-click: full-screen HUD
        }
        if e.clickCount == 2 {                       // ⌥-double-click: reset view
            SCNTransaction.begin(); SCNTransaction.animationDuration = 0.5
            world.simdOrientation = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)); zoom = 1
            world.scale = SCNVector3(1, 1, 1)
            SCNTransaction.commit(); return
        }
        let p = convert(e.locationInWindow, from: nil)
        movingWindow = e.modifierFlags.contains(.option) || e.modifierFlags.contains(.command) || p.y < sphereArea.minY
        let m = NSEvent.mouseLocation, o = window?.frame.origin ?? .zero
        grabOffset = CGPoint(x: m.x - o.x, y: m.y - o.y)
        lastDrag = m; dragTime = Date()
        if movingWindow { NSCursor.closedHand.push() }
    }
    override func mouseDragged(with e: NSEvent) {
        let m = NSEvent.mouseLocation
        if movingWindow {
            window?.setFrameOrigin(NSPoint(x: m.x - grabOffset.x, y: m.y - grabOffset.y))
        } else {
            let dx = m.x - lastDrag.x, dy = m.y - lastDrag.y
            turn(dx: dx, dy: dy)
            let dt = max(Date().timeIntervalSince(dragTime), 1.0/120)
            spinVel = CGPoint(x: dx / dt / 60, y: dy / dt / 60)   // per 60 Hz frame
        }
        lastDrag = m; dragTime = Date()
    }
    override func mouseUp(with e: NSEvent) {
        if movingWindow {
            NSCursor.pop(); movingWindow = false
            if let o = window?.frame.origin { onMoved?(o) }
            return
        }
        if Date().timeIntervalSince(dragTime) > 0.08 { spinVel = .zero }   // held still before letting go
        guard hypot(spinVel.x, spinVel.y) > 0.3 else { return }
        inertia = Timer.scheduledTimer(withTimeInterval: 1.0/60, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            self.turn(dx: self.spinVel.x, dy: self.spinVel.y)
            self.spinVel = CGPoint(x: self.spinVel.x * 0.95, y: self.spinVel.y * 0.95)
            if hypot(self.spinVel.x, self.spinVel.y) < 0.05 { t.invalidate() }
        }
    }
    /// Voice pulse: swell slightly with the live audio level (0-1).
    private var pulseLv: CGFloat = 0
    func pulse(_ level: CGFloat) {
        pulseLv += (level - pulseLv) * 0.35
        guard world.action(forKey: "boot") == nil else { return }
        let s = zoom * (1 + pulseLv * 0.12)
        world.scale = SCNVector3(s, s, s)
    }
    func setZoom(_ z: CGFloat) {
        zoom = min(1.5, max(0.5, z))
        world.removeAction(forKey: "boot")
        world.scale = SCNVector3(zoom, zoom, zoom)
    }
    override func scrollWheel(with e: NSEvent) { setZoom(zoom * (1 + e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.004 : 0.05))) }
    override func magnify(with e: NSEvent) { setZoom(zoom * (1 + e.magnification)) }

    /// debug: render one frame to a PNG (used to check the look without the screen)
    func renderPNG(to path: String, state: OrbState, time: TimeInterval = 1.7, dark: Bool = true) {
        apply(state, animated: false)
        let dark = dark && ProcessInfo.processInfo.environment["ORB_CLEAR"] == nil
        if ProcessInfo.processInfo.environment["ORB_NOHDR"] != nil { scene.rootNode.childNodes.first { $0.camera != nil }?.camera?.wantsHDR = false }
        if dark { scene.background.contents = NSColor(red: 0.02, green: 0.04, blue: 0.07, alpha: 1) }
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = scene
        r.pointOfView = scene.rootNode.childNodes.first { $0.camera != nil }
        let img = r.snapshot(atTime: time, with: CGSize(width: sphereArea.width * 2, height: sphereArea.height * 2), antialiasingMode: .multisampling4X)
        if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let a = rep.colorAt(x: 4, y: 4)?.alphaComponent ?? -1, m = rep.colorAt(x: rep.pixelsWide/2, y: rep.pixelsHigh/2)?.alphaComponent ?? -1
            print(String(format: "corner alpha %.2f, centre alpha %.2f", a, m))
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}
