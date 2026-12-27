import AppKit

// The folded pointer artwork is shared by the host and Finder extension.
enum PilotArtwork {
    private static var brands: [CGFloat: NSImage] = [:]
    private static var menus: [MenuIcon: NSImage] = [:]
    static func brand(size: CGFloat, sourceURL: URL? = nil) -> NSImage {
        if sourceURL == nil, let cached = brands[size] { return cached }
        let url = sourceURL ?? Bundle.main.url(forResource: "AppIcon", withExtension: "png")
        let source = url.flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: "RightPilot")!
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        image.unlockFocus()
        image.isTemplate = false
        if sourceURL == nil, brands.count < 8 { brands[size] = image }
        return image
    }
    // Keep the pointer and the click mark distinct at menu-bar scale.
    static let statusIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let pointer = NSBezierPath()
            pointer.move(to: NSPoint(x: 1.5, y: 10))
            pointer.line(to: NSPoint(x: 16.5, y: 16.5))
            pointer.line(to: NSPoint(x: 10, y: 1.5))
            pointer.line(to: NSPoint(x: 8, y: 8))
            pointer.close()
            pointer.lineJoinStyle = .round
            pointer.lineWidth = 1.1
            pointer.fill()
            pointer.stroke()
            let click = NSBezierPath()
            click.move(to: NSPoint(x: 2, y: 2))
            click.line(to: NSPoint(x: 5, y: 5))
            click.lineWidth = 2.2
            click.lineCapStyle = .round
            click.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "RightPilot"
        return image
    }()

    static func menu(_ icon: MenuIcon) -> NSImage {
        if icon == .brand { return brand(size: 16) }
        if let cached = menus[icon] { return cached }
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let image = NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) ?? NSImage(size: NSSize(width: 16, height: 16))
        image.isTemplate = true
        menus[icon] = image
        return image
    }
}
