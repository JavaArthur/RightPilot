import AppKit

// Draw the master icon directly in sRGB. Origin is the lower-left corner.
let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                              samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.current = graphics
let context = graphics.cgContext
func color(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: alpha)
}
func shade(_ path: NSBezierPath, _ colors: [NSColor], _ angle: CGFloat) {
    NSGradient(colors: colors)!.draw(in: path, angle: angle)
}
let tile = NSBezierPath(roundedRect: NSRect(x: 86, y: 86, width: 852, height: 852), xRadius: 194, yRadius: 194)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 26, color: color(0x001943, 0.28).cgColor)
color(0x1146ce).setFill()
tile.fill()
context.restoreGState()
shade(tile,[color(0x101d80),color(0x1455dc),color(0x1598fa),color(0x54deff)],62)
context.saveGState()
tile.addClip()
let arc = NSBezierPath(ovalIn: NSRect(x: -400,y: 392,width: 1490,height: 1040))
shade(arc,[color(0xffffff,0.11),color(0xffffff,0)],90)
color(0xffffff,0.25).setStroke()
tile.lineWidth = 9
tile.stroke()
context.restoreGState()

// A pointer changing direction at a folded wing.
let pointer = NSBezierPath()
pointer.move(to: NSPoint(x: 745,y: 790))
pointer.curve(to: NSPoint(x: 795,y: 741),controlPoint1: NSPoint(x: 781,y: 807),controlPoint2: NSPoint(x: 811,y: 780))
pointer.line(to: NSPoint(x: 581,y: 221))
pointer.curve(to: NSPoint(x: 512,y: 226),controlPoint1: NSPoint(x: 568,y: 187),controlPoint2: NSPoint(x: 522,y: 191))
pointer.line(to: NSPoint(x: 457,y: 416))
pointer.curve(to: NSPoint(x: 414,y: 460),controlPoint1: NSPoint(x: 450,y: 440),controlPoint2: NSPoint(x: 439,y: 453))
pointer.line(to: NSPoint(x: 225,y: 514))
pointer.curve(to: NSPoint(x: 221,y: 583),controlPoint1: NSPoint(x: 188,y: 524),controlPoint2: NSPoint(x: 185,y: 570))
pointer.close()
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: color(0x031b72,0.46).cgColor)
NSColor.white.setFill()
pointer.fill()
context.restoreGState()
shade(pointer,[color(0xe4f4ff),.white],86)
context.saveGState()
pointer.addClip()
let fold = NSBezierPath()
fold.move(to: NSPoint(x: 439,y: 439))
fold.line(to: NSPoint(x: 802,y: 802))
fold.line(to: NSPoint(x: 561,y: 184))
fold.close()
shade(fold,[color(0x84c7ff),color(0xe7f7ff),.white],-40)
context.restoreGState()
let spark = NSBezierPath()
spark.move(to: NSPoint(x: 252,y: 251))
spark.line(to: NSPoint(x: 336,y: 335))
spark.lineCapStyle = .round
spark.lineWidth = 74
color(0xffb744).setStroke()
spark.stroke()
let data = bitmap.representation(using: .png, properties: [:])!
try data.write(to: URL(fileURLWithPath: "Resources/AppIcon.png"), options: .atomic)
