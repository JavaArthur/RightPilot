import AppKit
import ImageIO
import UniformTypeIdentifiers

var passed = 0
var failed = 0
func check(_ name: String, _ body: () throws -> Bool) {
    do { if try body() { passed += 1; print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") } } catch { failed += 1; print("FAIL \(name): \(error)") }
}
final class Target: NSObject {
    var lastTag: Int?
    @objc func run(_ sender: NSMenuItem) { lastTag = sender.tag }
}
// NSMenu.performActionForItem routes through NSApp even with an explicit target.
NSApplication.shared.setActivationPolicy(.prohibited)
let target = Target()
let registry = MenuRequestRegistry()
let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RightPilot-native-" + UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let board = NSPasteboard(name: NSPasteboard.Name("RightPilot-checks-" + UUID().uuidString))
check("native clipboard writes exact unicode text") { try NativeActions.copy([directory.path + "/中文 ' $.txt"], as: .path, to: board); return board.string(forType: .string) == directory.path + "/中文 ' $.txt" }
check("native shell clipboard writes quoted arguments") { try NativeActions.copy(["/a'b", "/c d"], as: .shell, to: board); return board.string(forType: .string) == "'/a'\\''b' '/c d'" }
check("native file URL clipboard") { try NativeActions.copy([directory.path], as: .fileURL, to: board); guard let text = board.string(forType: .string), let url = URL(string: text) else { return false }; return url.isFileURL && url.path == directory.path }
check("destination from Finder folder URL") {
    board.clearContents()
    return try board.writeObjects([directory as NSURL]) && NativeActions.directoryPath(from: board) == directory.path
}
check("destination from a copied file link") {
    try NativeActions.copy([directory.path + "/有 空格"], as: .fileURL, to: board)
    return try NativeActions.directoryPath(from: board) == directory.path + "/有 空格"
}
check("destination accepts absolute paths and home shorthand") {
    board.clearContents()
    board.setString("/tmp/目录 A\n", forType: .string)
    guard try NativeActions.directoryPath(from: board) == "/tmp/目录 A" else { return false }
    board.clearContents()
    board.setString("~/Desktop", forType: .string)
    return try NativeActions.directoryPath(from: board) == NSHomeDirectory() + "/Desktop"
}
check("destination rejects multiple paths, remote hosts and relative paths") {
    for value in ["/a\n/b", "file://remote/data", "https://example.org", "abc", "../foo", "/tmp/../var"] {
        board.clearContents()
        board.setString(value, forType: .string)
        if (try? NativeActions.directoryPath(from: board)) != nil { return false }
    }
    board.clearContents()
    board.writeObjects([directory as NSURL, directory.appendingPathComponent("b") as NSURL])
    return (try? NativeActions.directoryPath(from: board)) == nil
}
let context = MenuContext(target: directory, selected: [], background: true) { _ in true }
let menu = MenuRenderer.make(MenuPolicy.entries(context: context, configuration: Configuration()), target: target, selector: #selector(Target.run(_:)), registry: registry)
check("native menu renders every enabled template exactly once") {
    func templates(in menu: NSMenu) -> [Template] {
        menu.items.flatMap { item -> [Template] in
            if let submenu = item.submenu { return templates(in: submenu) }
            return registry.request(for: item.tag)?.template.map { [$0] } ?? []
        }
    }
    guard let create = menu.items.first?.submenu else { return false }
    let actual = templates(in: create)
    return Set(actual) == Configuration().templates && actual.count == Configuration().templates.count
}
check("native menu preserves request snapshot") { let item = menu.items.first?.submenu?.items.first; let restored = NSMenuItem(); restored.tag = item?.tag ?? 0; let request = registry.request(for: restored.tag); return request?.paths == [directory.path] && request?.template == .text }
check("native menu callbacks point at target") { menu.items.last?.target === target && menu.items.last?.action == #selector(Target.run(_:)) }
check("native disabled context stays disabled") { let m = MenuRenderer.make(MenuPolicy.entries(context: MenuContext(target: nil, selected: [], background: true) { _ in false }, configuration: Configuration()), target: target, selector: #selector(Target.run(_:)), registry: registry); return m.items.first?.isEnabled == false && m.items.last?.isEnabled == true }
check("Terminal resolves installed app and exact directory") { let r = try NativeActions.terminalRequest(path: directory.path, terminal: .terminal); return r.directory.path == directory.path && Bundle(url: r.application)?.bundleIdentifier == "com.apple.Terminal" }
check("new JSON artifact readable by native Foundation") { let url = try FileCreator.create(in: directory, name: "native.json", template: .json); return (try JSONSerialization.jsonObject(with: Data(contentsOf: url))) is [String: Any] }
check("all nonseparator menu items have icons") {
    func inspect(_ menu: NSMenu) -> Bool { menu.items.allSatisfy { $0.isSeparatorItem || ($0.image != nil && ($0.submenu.map(inspect) ?? true)) } }
    return inspect(menu)
}
check("all menu symbols resolve on this OS") { MenuIcon.allCases.allSatisfy { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil } }
check("status item and Finder toolbar have a drawable template image") {
    let image = PilotArtwork.statusIcon
    guard image.isTemplate, let data = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: data) else { return false }
    func ink(_ x: Int, _ y: Int) -> Bool {
        (bitmap.colorAt(x: x * bitmap.pixelsWide / 18, y: y * bitmap.pixelsHigh / 18)?.alphaComponent ?? 0) > 0.5
    }
    return ink(4, 7) && ink(14, 2) && ink(14, 6) && !ink(14, 13)
}
check("selected brand asset decodes with alpha and renders compact size") {
    let source = URL(fileURLWithPath: "Resources/AppIcon.png")
    guard let data = try? Data(contentsOf: source), let bitmap = NSBitmapImageRep(data: data) else { return false }
    return bitmap.hasAlpha && bitmap.pixelsWide >= 1024 && bitmap.pixelsWide == bitmap.pixelsHigh
        && PilotArtwork.brand(size: 128, sourceURL: source).tiffRepresentation != nil
        && PilotArtwork.brand(size: 16, sourceURL: source).size.width == 16
}
check("compact artwork and app icon metadata are present for both bundles") {
    let root = URL(fileURLWithPath: "Resources")
    guard let small = NSBitmapImageRep(data: try Data(contentsOf: root.appendingPathComponent("AppIconSmall.png"))),
          small.hasAlpha, small.pixelsWide == 256, small.pixelsHigh == 256 else { return false }
    for name in ["App-Info.plist", "Extension-Info.plist"] {
        let data = try Data(contentsOf: root.appendingPathComponent(name))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard plist?["CFBundleIconFile"] as? String == "AppIcon.icns" else { return false }
    }
    return true
}
check("RTF template decodes as rich text") { (try? NSAttributedString(data: Template.rtf.contents, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)) != nil }
let png = directory.appendingPathComponent("transparent.png")
check("PNG conversion preserves alpha and original bytes") {
    let data = try fixture(width: 8, height: 6)
    try data.write(to: png)
    let output = try ImageConverter.convert(png.path, to: .png)
    let result = try decoded(Data(contentsOf: output), type: .png)
    let original = try Data(contentsOf: png)
    return output != png && original == data && result.width == 8 && result.height == 6 && result.alphaInfo != .none && firstPixel(result)[3] == 0
}
check("JPEG flattens transparency to white") {
    let output = try ImageConverter.convert(png.path, to: .jpeg)
    let image = try decoded(Data(contentsOf: output), type: .jpeg)
    return firstPixel(image).allSatisfy { $0 > 245 } && image.width == 8 && image.height == 6
}
check("invalid image reports failure without output") {
    let invalid = try FileCreator.write(Data("not an image".utf8), in: directory, name: "bad.png")
    do { _ = try ImageConverter.convert(invalid.path, to: .jpeg); return false } catch { return !FileManager.default.fileExists(atPath: directory.appendingPathComponent("bad.jpg").path) }
}
check("menu snapshot survives archiving with icon and tag") {
    let item = menu.items.first!.submenu!.items.first!
    let data = try NSKeyedArchiver.archivedData(withRootObject: item, requiringSecureCoding: false)
    // NSMenuItem supports NSCoding only. This archive is created in-process above.
    let reader = try NSKeyedUnarchiver(forReadingFrom: data)
    reader.requiresSecureCoding = false
    defer { reader.finishDecoding() }
    guard let restored = reader.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSMenuItem else { return false }
    return restored.image != nil && registry.request(for: restored.tag)?.template == .text
}
check("image conversion applies EXIF orientation") {
    let input = try FileCreator.write(fixture(width: 4, height: 8, type: .tiff, orientation: 6), in: directory, name: "rotated.tiff")
    let output = try ImageConverter.convert(input.path, to: .png)
    let image = try decoded(Data(contentsOf: output), type: .png)
    return image.width == 8 && image.height == 4
}
check("animated image rejected without flattening frames") {
    let input = try FileCreator.write(fixture(width: 4, height: 4, type: .gif, frames: 2), in: directory, name: "animated.gif")
    do { _ = try ImageConverter.convert(input.path, to: .png); return false } catch { return !FileManager.default.fileExists(atPath: directory.appendingPathComponent("animated.png").path) }
}

func fixture(width: Int, height: Int, type: UTType = .png, orientation: Int = 1, frames: Int = 1, fill: CGColor? = nil) throws -> Data {
    let data = NSMutableData()
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw PilotError.invalid("fixture canvas failed") }
    if let fill {
        context.setFillColor(fill)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    guard let image = context.makeImage(),
          let encoder = CGImageDestinationCreateWithData(data, type.identifier as CFString, frames, nil) else { throw PilotError.invalid("fixture setup failed") }
    for _ in 0..<frames {
        CGImageDestinationAddImage(encoder, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    }
    guard CGImageDestinationFinalize(encoder) else { throw PilotError.invalid("fixture encoding failed") }
    return data as Data
}

func decoded(_ data: Data, type: UTType) throws -> CGImage {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          CGImageSourceGetType(source) as String? == type.identifier,
          CGImageSourceGetCount(source) == 1,
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PilotError.invalid("invalid output \(type.identifier)") }
    return image
}

func firstPixel(_ image: CGImage) -> [UInt8] {
    var pixel = [UInt8](repeating: 0, count: 4)
    pixel.withUnsafeMutableBytes { bytes in
        let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    return pixel
}

check("compact JPEG scales and rotates to 1920 px on white") {
    let input = try FileCreator.write(fixture(width: 1024, height: 2048, type: .tiff, orientation: 6), in: directory, name: "竖图.tiff")
    let url = try ImageConverter.convert(input.path, to: .compactJPEG)
    let image = try decoded(Data(contentsOf: url), type: .jpeg)
    return image.width == 1920 && image.height == 960 && firstPixel(image).allSatisfy { $0 > 245 }
}
check("PNG thumbnail keeps transparency, aspect ratio and existing destination") {
    let input = try FileCreator.write(fixture(width: 768, height: 1536), in: directory, name: "portrait.png")
    let first = try ImageConverter.convert(input.path, to: .thumbnailPNG)
    let bytes = try Data(contentsOf: first)
    let second = try ImageConverter.convert(input.path, to: .thumbnailPNG)
    let image = try decoded(Data(contentsOf: second), type: .png)
    let preserved = try Data(contentsOf: first)
    return first != second && bytes == preserved && image.width == 256 && image.height == 512 && firstPixel(image)[3] == 0
}
check("small images do not upscale in compact and thumbnail actions") {
    for format: ImageConverter.Format in [.compactJPEG, .thumbnailPNG] {
        let output = try ImageConverter.convert(png.path, to: format)
        let image = try decoded(Data(contentsOf: output), type: format == .compactJPEG ? .jpeg : .png)
        if image.width != 8 || image.height != 6 { return false }
    }
    return true
}
check("HEIC reopens at original size or reports an unavailable system encoder") {
    let input = try FileCreator.write(fixture(width: 128, height: 64), in: directory, name: "heic-input.png")
    // Some virtualized macOS runners cannot encode HEIC even when ImageIO advertises it.
    let supported = (try? fixture(width: 128, height: 64, type: .heic)) != nil
    do {
        let output = try ImageConverter.convert(input.path, to: .heic)
        let image = try decoded(Data(contentsOf: output), type: .heic)
        return image.width == 128 && image.height == 64 && output.pathExtension == "heic"
    } catch where !supported {
        print("HEIC unavailable, verified explicit failure and cleanup")
        return error.localizedDescription.contains("HEIC") && !FileManager.default.fileExists(atPath: directory.appendingPathComponent("heic-input.heic").path)
    }
}
check("clipboard PNG and TIFF become single transparent, oriented PNG images") {
    let original = try decoded(ImageConverter.clipboardPNG(Data(contentsOf: png)), type: .png)
    let rotated = try decoded(ImageConverter.clipboardPNG(fixture(width: 24, height: 48, type: .tiff, orientation: 6)), type: .png)
    return original.width == 8 && original.height == 6 && firstPixel(original)[3] == 0
        && rotated.width == 48 && rotated.height == 24 && firstPixel(rotated)[3] == 0
}
check("clipboard rejects empty bytes, non-images, unsupported formats and multi-page TIFF") {
    let invalid = [Data(), Data("not an image".utf8), try fixture(width: 8, height: 8, type: .jpeg), try fixture(width: 8, height: 8, type: .tiff, frames: 2)]
    return invalid.allSatisfy { (try? ImageConverter.clipboardPNG($0)) == nil }
}
check("private clipboard keeps text whitespace, Unicode and line endings intact") {
    board.clearContents()
    let text = "  会议记录📁\r\n\t第二行  \n"
    guard board.setString(text, forType: .string) else { return false }
    let revision = board.changeCount
    let bytes = try NativeActions.clipboardData(image: false, from: board)
    return bytes == Data(text.utf8) && board.changeCount == revision && (try? NativeActions.clipboardData(image: true, from: board)) == nil
}
check("private clipboard extracts original PNG and TIFF bytes without modifying them") {
    for (type, representation): (UTType, NSPasteboard.PasteboardType) in [(.png, .png), (.tiff, .tiff)] {
        let image = try fixture(width: 24, height: 48, type: type)
        board.clearContents()
        guard board.setData(image, forType: representation) else { return false }
        let revision = board.changeCount
        let bytes = try NativeActions.clipboardData(image: true, from: board)
        guard bytes == image, revision == board.changeCount, (try? NativeActions.clipboardData(image: false, from: board)) == nil else { return false }
    }
    return true
}
check("private clipboard rejects empty content, empty text and text over 8 MiB") {
    board.clearContents()
    guard (try? NativeActions.clipboardData(image: false, from: board)) == nil,
          (try? NativeActions.clipboardData(image: true, from: board)) == nil else { return false }
    for invalid in ["", "a\0b", String(repeating: "好", count: 8 * 1024 * 1024 / 3 + 1)] {
        board.clearContents()
        guard board.setString(invalid, forType: .string),
              (try? NativeActions.clipboardData(image: false, from: board)) == nil else { return false }
    }
    return true
}
check("private clipboard rejects Finder file references even with text or icon representations") {
    board.clearContents()
    let item = NSPasteboardItem()
    guard item.setString(png.absoluteString, forType: .fileURL),
          item.setString(png.lastPathComponent, forType: .string),
          item.setData(try Data(contentsOf: png), forType: .png),
          board.writeObjects([item]) else { return false }
    return (try? NativeActions.clipboardData(image: true, from: board)) == nil
        && (try? NativeActions.clipboardData(image: false, from: board)) == nil
}
check("image conversion rejects symbolic links without writing a thumbnail") {
    let link = directory.appendingPathComponent("link.png")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: png)
    let before = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    do { _ = try ImageConverter.convert(link.path, to: .thumbnailPNG); return false }
    catch { return try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == before }
}
check("PDF preserves input order, EXIF orientation, white background and small dimensions") {
    let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    let bytes = try fixture(width: 24, height: 48, type: .tiff, orientation: 6, fill: red)
    let photo = try FileCreator.write(bytes, in: directory, name: "照片.tiff")
    let large = try FileCreator.write(fixture(width: 2048, height: 1024), in: directory, name: "wide.png")
    var progress: [Double] = []
    let output = try ImagePDF.combine([photo.path, png.path, large.path], in: directory, name: "我的图片.PDF", cancellation: CancellationToken()) { progress.append($0) }
    guard let pdf = CGPDFDocument(output as CFURL), pdf.numberOfPages == 3,
          let first = pdf.page(at: 1), let second = pdf.page(at: 2), let third = pdf.page(at: 3),
          first.getBoxRect(.mediaBox).size == CGSize(width: 48, height: 24),
          second.getBoxRect(.mediaBox).size == CGSize(width: 8, height: 6),
          third.getBoxRect(.mediaBox).size == CGSize(width: 842, height: 421) else { return false }
    func render(_ page: CGPDFPage) -> [UInt8] {
        let bounds = page.getBoxRect(.mediaBox)
        let bitmap = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        bitmap.drawPDFPage(page)
        return firstPixel(bitmap.makeImage()!)
    }
    let color = render(first)
    let original = try Data(contentsOf: photo)
    return progress == [1.0 / 3, 2.0 / 3, 1] && original == bytes && color[0] > 240 && color[1] < 15 && color[2] < 15
        && render(second).allSatisfy { $0 > 245 }
}
check("PDF accepts up to 100 pages and rejects empty, excess or invalid names") {
    let images = Array(repeating: png.path, count: 100)
    let output = try ImagePDF.combine(images, in: directory, name: "hundred.pdf", cancellation: CancellationToken()) { _ in }
    guard CGPDFDocument(output as CFURL)?.numberOfPages == 100 else { return false }
    let invalid = [([], "empty.pdf"), (images + [png.path], "101.pdf"), ([png.path], "wrong.txt"), ([png.path], "./wrong.pdf")]
    return invalid.allSatisfy { paths, name in
        (try? ImagePDF.combine(paths, in: directory, name: name, cancellation: CancellationToken()) { _ in }) == nil
    }
}
check("PDF cannot overwrite an existing file or a symbolic link") {
    let original = Data("keep".utf8)
    let existing = try FileCreator.write(original, in: directory, name: "existing.pdf")
    let link = directory.appendingPathComponent("alias.pdf")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: existing)
    for path in [existing, link] {
        if (try? ImagePDF.combine([png.path], in: directory, name: path.lastPathComponent, cancellation: CancellationToken()) { _ in }) != nil { return false }
    }
    return try Data(contentsOf: existing) == original && link.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true
}
check("PDF cancellation between pages and before completion removes partial output") {
    for threshold in [0.5, 1.0] {
        let token = CancellationToken()
        do {
            _ = try ImagePDF.combine([png.path, png.path], in: directory, name: "stopped.pdf", cancellation: token) {
                if $0 >= threshold { token.cancel() }
            }
            return false
        } catch is OperationCancelled {
            if FileManager.default.fileExists(atPath: directory.appendingPathComponent("stopped.pdf").path) { return false }
        }
    }
    return true
}
check("PDF reports the failing image and cleans up when the second image is invalid") {
    let bad = try FileCreator.write(Data("not a png".utf8), in: directory, name: "invalid.pdf.png")
    do {
        _ = try ImagePDF.combine([png.path, bad.path], in: directory, name: "partial.pdf", cancellation: CancellationToken()) { _ in }
        return false
    } catch {
        return error.localizedDescription.contains(bad.lastPathComponent) && !FileManager.default.fileExists(atPath: directory.appendingPathComponent("partial.pdf").path)
    }
}
check("application packages target their parent without offering contents operations") {
    let app = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
    let context = MenuRenderer.context(target: app, selected: [app], background: false)
    let entries = MenuPolicy.entries(context: context, configuration: Configuration())
    return context.directory == app.deletingLastPathComponent().path && context.files.isEmpty
        && !entries.flatMap(\.children).contains { $0.action?.action == .hideContents || $0.action?.action == .sha256 }
}
check("native Finder root dispatches the pinned item with its original selection") {
    let file = directory.appendingPathComponent("中文 📝.txt")
    let ctx = MenuContext(target: directory, selected: [file], background: false) { _ in false }
    var c = Configuration()
    c.pinnedFeatures = [.copyPath, .copyName, .newFile]
    let entries = MenuPolicy.finderEntries(context: ctx, configuration: c)
    let native = MenuRenderer.make(entries, target: target, selector: #selector(Target.run(_:)), registry: registry)
    guard native.items.map(\.title) == ["RightPilot", "复制路径", "复制文件名", "新建文件"],
          native.items[0].image?.isTemplate == false, native.items[0].submenu != nil,
          native.items[3].submenu != nil, !native.autoenablesItems else { return false }
    for (index, action) in [(1, Action.copyPath), (2, Action.copyName)] {
        let item = native.items[index]
        native.performActionForItem(at: index)
        guard item.submenu == nil, item.isEnabled, item.image?.isTemplate == true,
              target.lastTag == item.tag, let request = registry.request(for: item.tag),
              request.action == action, !request.action.activatesHost, request.paths == [file.path],
              try ActionRequest.decode(request.url()) == request else { return false }
        try NativeActions.copy(request.paths, as: action == .copyPath ? .path : .name, to: board)
        guard board.string(forType: .string) == (action == .copyPath ? file.path : file.lastPathComponent) else { return false }
    }
    return true
}
check("all context actions survive native menu rendering and URL delivery") {
    var configuration = Configuration.initial(home: directory)
    configuration.customTemplates = [CustomTemplate(id: UUID(), name: "会议", suffix: "md", body: "## 会议", enabled: true)]
    let source = directory.appendingPathComponent("中文 📝.png")
    let contexts = [context, MenuContext(target: directory, selected: [source], background: false) { _ in false }]
    var actions = Set<Action>()
    var tags = Set<Int>()
    func inspect(_ menu: NSMenu) throws -> Bool {
        for item in menu.items where !item.isSeparatorItem {
            guard item.isEnabled, item.image?.isTemplate == true else { return false }
            if let children = item.submenu {
                if try !inspect(children) { return false }
            } else {
                guard tags.insert(item.tag).inserted, item.target === target,
                      let request = registry.request(for: item.tag),
                      try ActionRequest.decode(request.url()) == request else { return false }
                actions.insert(request.action)
            }
        }
        return true
    }
    for context in contexts {
        let entries = MenuPolicy.entries(context: context, configuration: configuration, editors: [.textEdit])
        let native = MenuRenderer.make(entries, target: target, selector: #selector(Target.run(_:)), registry: registry)
        guard try inspect(native) else { return false }
    }
    return actions == Set(Action.allCases)
}
board.releaseGlobally()
do { try FileManager.default.removeItem(at: directory) }
catch { failed += 1; print("FAIL native fixture cleanup: \(error)") }
print("Native checks: \(passed) passed, \(failed) failed (no Finder-hosted UI assertions)")
exit(failed == 0 ? 0 : 1)
