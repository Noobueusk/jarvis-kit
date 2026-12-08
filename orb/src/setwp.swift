import AppKit
// setwp            -> print the current wallpaper of the main screen
// setwp <image>    -> set that image as the wallpaper on every screen
let args = CommandLine.arguments
if args.count < 2 { print(NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0)?.path } ?? ""); exit(0) }
let url = URL(fileURLWithPath: args[1])
var ok = true
for s in NSScreen.screens {
    do { try NSWorkspace.shared.setDesktopImageURL(url, for: s, options: [:]) } catch { ok = false; FileHandle.standardError.write("\(error)\n".data(using: .utf8)!) }
}
exit(ok ? 0 : 1)
