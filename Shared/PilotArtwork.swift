import AppKit

// The pointer and menu artwork is shared by the host and Finder extension.
enum PilotArtwork {
    private static var brands: [CGFloat: NSImage] = [:]
    private static var menus: [MenuIcon: NSImage] = [:]
    static func brand(size: CGFloat, sourceURL: URL? = nil) -> NSImage {
        if sourceURL == nil, let cached = brands[size] { return cached }
        let small = size <= 32 ? Bundle.main.url(forResource: "AppIconSmall", withExtension: "png") : nil
        let url = sourceURL ?? small ?? Bundle.main.url(forResource: "AppIcon", withExtension: "png")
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
    // The same silhouette as AppIconSmall, optically aligned for the menu bar.
    static let statusIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let pointer = NSBezierPath()
            pointer.move(to: NSPoint(x: 1.8, y: 16))
            for point in [NSPoint(x: 3, y: 4), NSPoint(x: 6, y: 7),
                          NSPoint(x: 9.4, y: 1.5), NSPoint(x: 12, y: 3.2),
                          NSPoint(x: 8.6, y: 8.5), NSPoint(x: 12.3, y: 9)] {
                pointer.line(to: point)
            }
            pointer.close()
            pointer.lineJoinStyle = .round
            pointer.lineWidth = 0.9
            pointer.fill()
            pointer.stroke()
            for rect in [NSRect(x: 8.5, y: 14.5, width: 8.5, height: 2),
                         NSRect(x: 12, y: 11, width: 5, height: 2)] {
                NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1).fill()
            }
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
