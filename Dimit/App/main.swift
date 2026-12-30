import AppKit

// Mojave port: upstream entered through SwiftUI's App protocol
// (macOS 10.15+). A menu-bar-only AppKit app needs none of that:
// create the application, hand it the delegate, run. LSUIElement in
// Info.plist keeps it out of the Dock.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
