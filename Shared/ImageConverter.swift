import AppKit
import ImageIO
import UniformTypeIdentifiers
import Darwin

enum ImageConverter {
    enum Format {
        case png, jpeg, heic, compactJPEG, thumbnailPNG

        var type: UTType {
            switch self {
            case .png, .thumbnailPNG: return .png
            case .jpeg, .compactJPEG: return .jpeg
            case .heic: return .heic
            }
        }
        var suffix: String {
            switch self {
            case .png, .thumbnailPNG: return "png"
            case .jpeg, .compactJPEG: return "jpg"
            case .heic: return "heic"
            }
        }
        var nameSuffix: String {
            switch self {
            case .compactJPEG: return "-压缩"
            case .thumbnailPNG: return "-缩略图"
            default: return ""
            }
        }
        var maxDimension: Int? {
            switch self {
            case .compactJPEG: return 1920
            case .thumbnailPNG: return 512
            default: return nil
            }
        }
    }
    private static let byteLimit = 100 * 1024 * 1024
    private static let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary

    static func clipboardPNG(_ data: Data) throws -> Data {
        try autoreleasepool {
            guard !data.isEmpty, data.count <= byteLimit,
                  let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
                  let type = CGImageSourceGetType(source) as String?,
                  type == UTType.png.identifier || type == UTType.tiff.identifier else {
                throw PilotError.invalid("请先复制一张 100 MB 以内的 PNG 或 TIFF 图片。")
            }
            let image = try decode(source, for: .png)
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
                throw PilotError.invalid("无法创建 PNG 编码器。")
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw PilotError.invalid("剪贴板图片转 PNG 失败。") }
            return output as Data
        }
    }

    static func convert(_ path: String, to format: Format) throws -> URL {
        do {
            let result = try autoreleasepool { try convertImage(path, to: format) }
            // ImageIO can leave large freed surfaces in allocator caches. Trim only
            // large-image work, after all image/encoder objects have been released.
            if result.1 { malloc_zone_pressure_relief(nil, 0) }
            return result.0
        } catch { malloc_zone_pressure_relief(nil, 0); throw error }
    }
    private static func decode(_ source: CGImageSource, for format: Format) throws -> CGImage {
        guard CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 40_000_000 / height else { throw PilotError.invalid("仅支持单帧且不超过 4000 万像素的图片；动画和多页图片保持原状。") }
        let longSide = max(width, height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(longSide, format.maxDimension ?? longSide),
            kCGImageSourceShouldCache: false
        ]
        guard var image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw PilotError.invalid("系统无法解码这张图片。") }
        let hasAlpha = [.first, .last, .premultipliedFirst, .premultipliedLast].contains(image.alphaInfo)
        if format.type == .jpeg && hasAlpha {
            guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw PilotError.invalid("无法创建 JPEG 画布。") }
            context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard let opaque = context.makeImage() else { throw PilotError.invalid("JPEG 合成失败。") }; image = opaque
        }
        return image
    }

    static func read(_ path: String, for format: Format = .png) throws -> CGImage {
        try Paths.validate(path)
        let input = URL(fileURLWithPath: path)
        let info = try input.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? Int.max) <= byteLimit else { throw PilotError.invalid("仅支持 100 MB 以内的普通图片文件。") }
        guard let source = CGImageSourceCreateWithURL(input as CFURL, sourceOptions),
              let type = CGImageSourceGetType(source) as String?,
              UTType(type)?.conforms(to: .image) == true else { throw PilotError.invalid("系统无法识别这张图片。") }
        return try decode(source, for: format)
    }

    private static func convertImage(_ path: String, to format: Format) throws -> (URL, Bool) {
        let image = try read(path, for: format)
        let input = URL(fileURLWithPath: path)
        let directory = input.deletingLastPathComponent()
        let stem = input.deletingPathExtension().lastPathComponent + format.nameSuffix
        let name = FileCreator.suggestedName(in: directory, stem: stem, suffix: format.suffix)
        let output = try ImageSink.write(in: directory, name: name) { consumer in
            guard let destination = CGImageDestinationCreateWithDataConsumer(consumer, format.type.identifier as CFString, 1, nil) else { throw PilotError.invalid("系统无法创建 \(format.suffix.uppercased()) 编码器。") }
            let quality = format == .compactJPEG ? 0.72 : 0.9
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw PilotError.invalid("\(format.suffix.uppercased()) 编码失败，请尝试其他格式。") }
        }
        return (output, image.width * image.height >= 8_000_000)
    }
}

/// Streams ImageIO and Core Graphics output to an exclusively created destination.
final class ImageSink {
    private let fd: Int32
    private var error: Int32?
    private init(_ fd: Int32) { self.fd = fd }

    static func write(in directory: URL, name: String, encode: (CGDataConsumer) throws -> Void) throws -> URL {
        try FileCreator.validateName(name)
        guard directory.isFileURL else { throw PilotError.invalid("只能在本地目录写入文件。") }
        _ = try Paths.directory(directory.path)
        let output = directory.appendingPathComponent(name)
        let fd = Darwin.open(output.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o644))
        if fd < 0 && errno == EEXIST { throw PilotError.invalid("“\(name)”已存在，请换一个名称。原文件没有改动。") }
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let sink = ImageSink(fd)
        var completed = false
        defer { if !completed { FileCreator.removeIncompleteFile(output, descriptor: fd) }; Darwin.close(fd) }
        var callbacks = CGDataConsumerCallbacks(putBytes: { pointer, bytes, count in
            let sink = Unmanaged<ImageSink>.fromOpaque(pointer!).takeUnretainedValue()
            var offset = 0
            while offset < count {
                let written = Darwin.write(sink.fd, bytes.advanced(by: offset), count - offset)
                if written < 0 && errno == EINTR { continue }
                if written <= 0 { sink.error = errno; return offset }
                offset += written
            }
            return offset
        }, releaseConsumer: nil)
        guard let consumer = CGDataConsumer(info: Unmanaged.passUnretained(sink).toOpaque(), cbks: &callbacks) else {
            throw PilotError.invalid("无法创建输出流。")
        }
        try withExtendedLifetime(sink) { try encode(consumer) }
        if let code = sink.error { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
        guard fsync(fd) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        completed = true
        return output
    }
}
