import AppKit

// Draw in a 1024-point, top-left coordinate system. Use a simplified mark
// for the small Finder list representations and the context menu.
func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

func fill(_ path: NSBezierPath, _ colors: [NSColor], _ angle: CGFloat = 90) {
    NSGradient(colors: colors)!.draw(in: path, angle: angle)
}

func render(compact: Bool) throws -> Data {
    let size = compact ? 256 : 1024
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
    let context = NSGraphicsContext.current!.cgContext
    let scale = CGFloat(size) / 1024
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: scale, y: -scale)
    func shadow(_ path: NSBezierPath, _ offset: CGFloat, _ blur: CGFloat, _ opacity: CGFloat) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -offset * scale), blur: blur * scale,
                          color: color(0x001753, opacity).cgColor)
        color(0x0b49b5).setFill()
        path.fill()
        context.restoreGState()
    }

    let tile = NSBezierPath(roundedRect: NSRect(x: 86, y: 86, width: 852, height: 852), xRadius: 194, yRadius: 194)
    shadow(tile, 14, 26, 0.3)
    fill(tile, [color(0x42dafa), color(0x158bff), color(0x2158ee), color(0x1422a1)], 68)
    context.saveGState()
    tile.addClip()
    if !compact {
        let light = NSBezierPath(ovalIn: NSRect(x: -400, y: -760, width: 1890, height: 1370))
        fill(light, [color(0xffffff, 0), color(0xffffff, 0.12)], 78)
        tile.lineWidth = 10
        color(0xffffff, 0.26).setStroke()
        tile.stroke()
    }
    context.restoreGState()

    let rows: [(CGFloat, CGFloat)] = compact ? [(500, 266), (628, 433)] : [(490, 255), (602, 390), (734, 525)]
    for (index, row) in rows.enumerated() {
        let height: CGFloat = compact ? 98 : 72
        let frame = NSRect(x: row.0, y: row.1 - height / 2, width: 830 - row.0, height: height)
        let bar = NSBezierPath(roundedRect: frame, xRadius: height / 2, yRadius: height / 2)
        shadow(bar, 9, 15, 0.25)
        let gold = [color(0xffeb91), color(0xffb225)]
        fill(bar, index == 0 ? gold : [color(0xffffff), color(0xb9efff)])
    }

    let pointer = NSBezierPath()
    let points: [NSPoint] = [
        .init(x: 218, y: 222), .init(x: 275, y: 710), .init(x: 397, y: 601),
        .init(x: 525, y: 806), .init(x: 636, y: 738), .init(x: 506, y: 532), .init(x: 652, y: 514)
    ]
    pointer.move(to: points[0])
    for p in points.dropFirst() { pointer.line(to: p) }
    pointer.close()
    pointer.lineJoinStyle = .round
    pointer.lineWidth = compact ? 62 : 44
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -22 * scale), blur: 32 * scale, color: color(0x00105a, 0.46).cgColor)
    NSColor.white.set()
    pointer.stroke()
    pointer.fill()
    context.restoreGState()
    NSColor.white.set()
    pointer.stroke()
    pointer.fill()
    if !compact {
        let bevel = NSBezierPath()
        bevel.move(to: points[0])
        bevel.line(to: points[1])
        bevel.line(to: points[2])
        bevel.line(to: points[3])
        bevel.line(to: NSPoint(x: 572, y: 778))
        bevel.close()
        fill(bevel, [color(0xffffff), color(0xc4e6ff), color(0xf7fbff)], 146)
    }
    return bitmap.representation(using: .png, properties: [:])!
}

for compact in [false, true] {
    let name = compact ? "AppIconSmall" : "AppIcon"
    try render(compact: compact).write(to: URL(fileURLWithPath: "Resources/\(name).png"), options: .atomic)
}
