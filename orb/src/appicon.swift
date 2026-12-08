// appicon: give the Claude desktop app a custom icon (the Jarvis orb).
//   appicon make <source.png> <out.png>   compose a Mac-style icon: dark rounded square + the image
//   appicon set <icon.png> [app]          apply it (default /Applications/Claude.app)
//   appicon ensure <icon.png> [app]       apply only if the app lost it (after a Claude update)
//   appicon reset [app]                   back to the original icon
import AppKit

let args = CommandLine.arguments
func die(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }
let appPath = { (i: Int) in args.count > i ? args[i] : "/Applications/Claude.app" }

func make(_ src: String, _ out: String) {
    guard let raw = NSImage(contentsOfFile: src),
          let cg = raw.cgImage(forProposedRect: nil, context: nil, hints: nil) else { die("can't read \(src)") }
    // work on plain premultiplied RGBA bytes
    let W = cg.width, H = cg.height
    var px = [UInt8](repeating: 0, count: W * H * 4)
    let space = CGColorSpaceCreateDeviceRGB(), info = CGImageAlphaInfo.premultipliedLast.rawValue
    px.withUnsafeMutableBytes { buf in
        let ctx = CGContext(data: buf.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: space, bitmapInfo: info)!
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
    }
    // remove faint full-width lines (an artifact some glow images carry): a line row is faint all the way
    // out to both edges where the rows around it are empty; blend it from the clean rows above and below
    func alpha(_ x: Int, _ y: Int) -> Int { Int(px[(y * W + x) * 4 + 3]) }
    let edges = Array(0..<(W / 8)) + Array((W - W / 8)..<W)
    let count = (0..<H).map { y in edges.filter { let a = alpha($0, y); return a > 10 && a < 90 }.count }
    let lines = Set((8..<(H - 8)).filter { y in count[y] > edges.count / 2 && min(count[y - 8], count[y + 8]) < edges.count / 8 })
    // un-composite the line: estimate its colour and opacity from the empty edges of each row,
    // then remove that layer from every pixel (X = (O - L) / (1 - aL), premultiplied)
    for y in lines {
        let samples = edges.map { (y * W + $0) * 4 }.filter { px[$0 + 3] > 10 && px[$0 + 3] < 90 }
        guard !samples.isEmpty else { continue }
        func median(_ c: Int) -> Double { let v = samples.map { Double(px[$0 + c]) }.sorted(); return v[v.count / 2] }
        let L = (0..<4).map(median)                    // the line as a premultiplied pixel
        let aL = L[3] / 255
        guard aL < 0.9 else { continue }
        for x in 0..<W { for c in 0..<4 {
            let i = (y * W + x) * 4 + c
            px[i] = UInt8(max(0, min(255, ((Double(px[i]) - L[c]) / (1 - aL)).rounded())))
        } }
    }
    let cleaned = px.withUnsafeMutableBytes { buf in
        CGContext(data: buf.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: space, bitmapInfo: info)!.makeImage()!
    }
    let img = NSImage(cgImage: cleaned, size: NSSize(width: W, height: H))
    let S: CGFloat = 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // Apple's icon grid: 824 pt rounded square centred in 1024, corner radius ~185
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    NSShadow().then { $0.shadowColor = NSColor.black.withAlphaComponent(0.45); $0.shadowBlurRadius = 24
        $0.shadowOffset = NSSize(width: 0, height: -10); $0.set() }
    NSColor.black.setFill(); shape.fill()
    NSShadow().set()
    shape.addClip()
    NSGradient(colors: [NSColor(red: 0.02, green: 0.10, blue: 0.16, alpha: 1),
                        NSColor(red: 0.00, green: 0.02, blue: 0.05, alpha: 1)])!
        .draw(in: shape, relativeCenterPosition: NSPoint(x: 0, y: 0.1))
    // soft cyan halo behind the orb
    let halo = NSGradient(colors: [NSColor(red: 0.3, green: 0.9, blue: 1, alpha: 0.32), NSColor(red: 0.3, green: 0.9, blue: 1, alpha: 0)])!
    halo.draw(fromCenter: NSPoint(x: 512, y: 512), radius: 0, toCenter: NSPoint(x: 512, y: 512), radius: 400, options: [])
    // the image, fitted inside the tile
    let box = tile.insetBy(dx: 18, dy: 18)
    let k = min(box.width / img.size.width, box.height / img.size.height)
    let w = img.size.width * k, h = img.size.height * k
    img.draw(in: NSRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h),
             from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false,
             hints: [.interpolation: NSImageInterpolation.high])
    // thin glass rim
    NSColor(red: 0.5, green: 0.95, blue: 1, alpha: 0.35).setStroke()
    let rim = NSBezierPath(roundedRect: tile.insetBy(dx: 3, dy: 3), xRadius: 182, yRadius: 182); rim.lineWidth = 6; rim.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
}

extension NSObject { @discardableResult func then(_ f: (Self) -> Void) -> Self { f(self); return self } }

func hasCustomIcon(_ app: String) -> Bool { FileManager.default.fileExists(atPath: app + "/Icon\r") }
func set(_ icon: String, _ app: String) {
    guard let img = NSImage(contentsOfFile: icon) else { die("can't read \(icon)") }
    guard NSWorkspace.shared.setIcon(img, forFile: app, options: []) else { die("couldn't set the icon on \(app)") }
    // refresh Finder / Dock / Launchpad
    let now = Date(); try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: app)
    print("icon set on \(app)")
}

switch args.count > 1 ? args[1] : "" {
case "make" where args.count >= 4: make(args[2], args[3])
case "set" where args.count >= 3: set(args[2], appPath(3))
case "ensure" where args.count >= 3:
    if FileManager.default.fileExists(atPath: appPath(3)) && !hasCustomIcon(appPath(3)) { set(args[2], appPath(3)) }
case "reset":
    NSWorkspace.shared.setIcon(nil, forFile: appPath(2), options: []); print("original icon restored")
default: die("usage: appicon make|set|ensure|reset ...")
}
