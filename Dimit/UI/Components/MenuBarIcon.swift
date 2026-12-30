import AppKit

/// Mojave port: upstream drew this from SF Symbols
/// (NSImage(systemSymbolName:), macOS 11+). Same meaning — outline
/// circle when OFF, filled circle when ON — drawn by hand as a
/// template image so it follows the menu bar appearance on 10.14.
enum MenuBarIcon {
    static func image(isOn: Bool, accessibilityDescription: String) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            let circle = rect.insetBy(dx: 2, dy: 2)
            let path = NSBezierPath(ovalIn: circle)
            NSColor.black.set()
            if isOn {
                path.fill()
            } else {
                path.lineWidth = 1.5
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }
}
