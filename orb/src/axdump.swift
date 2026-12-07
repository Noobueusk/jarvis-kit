import Cocoa
// Diagnostic: `open -n ClaudeOrb.app --args --ax-dump` writes the Claude app's
// text boxes and send buttons (read-only) to ~/.claude/orb/ax-dump.txt
func runAXDump() {
    var out = ""
    let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/orb/ax-dump.txt")
    defer { try? out.write(to: path, atomically: true, encoding: .utf8) }
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").first else { out = "Claude not running"; return }
    out += "trusted: \(AXIsProcessTrusted())\n"
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    Thread.sleep(forTimeInterval: 0.6)
    func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: AnyObject?; AXUIElementCopyAttributeValue(e, n as CFString, &v); return v }
    var count = 0
    func walk(_ e: AXUIElement, _ depth: Int) {
        count += 1; if count > 8000 || depth > 70 { return }
        let role = attr(e, "AXRole") as? String ?? ""
        if ["AXTextArea", "AXTextField", "AXButton"].contains(role) {
            let t = [attr(e,"AXTitle"), attr(e,"AXDescription"), attr(e,"AXHelp"), attr(e,"AXPlaceholderValue")]
                .compactMap { $0 as? String }.filter { !$0.isEmpty }.joined(separator: " | ")
            let low = t.lowercased()
            if role != "AXButton" || low.contains("send") || low.contains("submit") || low.contains("stop") {
                var settable: DarwinBoolean = false
                AXUIElementIsAttributeSettable(e, "AXValue" as CFString, &settable)
                out += "\(depth) \(role) [\(t)] valueSettable=\(settable.boolValue)\n"
            }
        }
        for c in (attr(e, "AXChildren") as? [AXUIElement]) ?? [] { walk(c, depth + 1) }
    }
    for w in axWindowsAllSpaces(pid: app.processIdentifier) { out += "WINDOW: \(attr(w,"AXTitle") as? String ?? "")\n"; walk(w, 0) }
    out += "elements scanned: \(count)\n"
}
