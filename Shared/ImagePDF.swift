import CoreGraphics
import Foundation

enum ImagePDF {
    static func combine(_ paths: [String], in directory: URL, name: String,
                        cancellation: CancellationToken, progress: (Double) -> Void) throws -> URL {
        guard (1...100).contains(paths.count) else { throw PilotError.invalid("请选择 1–100 张图片。") }
        guard (name as NSString).pathExtension.lowercased() == "pdf" else {
            throw PilotError.invalid("请使用 .pdf 扩展名。")
        }
        try cancellation.check()
        return try ImageSink.write(in: directory, name: name) { consumer in
            guard let context = CGContext(consumer: consumer, mediaBox: nil, nil) else {
                throw PilotError.invalid("无法创建 PDF 文档。")
            }
            do {
                defer { context.closePDF() }
                for (index, path) in paths.enumerated() {
                    try cancellation.check()
                    try autoreleasepool {
                        let image: CGImage
                        do { image = try ImageConverter.read(path) }
                        catch {
                            let file = URL(fileURLWithPath: path).lastPathComponent
                            throw PilotError.invalid("第 \(index + 1) 张图片“\(file)”读取失败。\(error.localizedDescription)")
                        }
                        try cancellation.check()
                        // Bound the page by A4's long edge without enlarging small images.
                        let scale = min(1, 842 / CGFloat(max(image.width, image.height)))
                        var page = CGRect(x: 0, y: 0, width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                        context.beginPage(mediaBox: &page)
                        context.setFillColor(gray: 1, alpha: 1)
                        context.fill(page)
                        context.draw(image, in: page)
                        context.endPage()
                    }
                    progress(Double(index + 1) / Double(paths.count))
                }
            }
            try cancellation.check()
        }
    }
}
