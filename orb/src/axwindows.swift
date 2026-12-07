import Cocoa

// AXWindows only lists windows on the current Space. When the user is in a
// full-screen app, Claude's window lives on another Space, so we also look the
// windows up by remote token (the technique window switchers such as AltTab use).
@_silgen_name("_AXUIElementCreateWithRemoteToken")
func _AXUIElementCreateWithRemoteToken(_ token: CFData) -> Unmanaged<AXUIElement>?

func axWindowsAllSpaces(pid: pid_t) -> [AXUIElement] {
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    var v: AnyObject?
    AXUIElementCopyAttributeValue(root, "AXWindows" as CFString, &v)
    var windows = (v as? [AXUIElement]) ?? []
    if !windows.isEmpty { return windows }
    var token = Data(count: 20)
    token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
    token.replaceSubrange(4..<8, with: withUnsafeBytes(of: Int32(0)) { Data($0) })
    token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f636f)) { Data($0) })
    for id: UInt64 in 0..<2000 {
        token.replaceSubrange(12..<20, with: withUnsafeBytes(of: id) { Data($0) })
        guard let el = _AXUIElementCreateWithRemoteToken(token as CFData)?.takeRetainedValue() else { continue }
        var role: AnyObject?
        AXUIElementCopyAttributeValue(el, "AXRole" as CFString, &role)
        if (role as? String) == "AXWindow" { windows.append(el) }
    }
    return windows
}
