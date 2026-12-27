import AppKit

enum NativeActions {
    static func copy(_ paths: [String], as format: CopyFormat, to board: NSPasteboard = .general) throws {
        let text = try ClipboardText.render(paths, as: format)
        board.clearContents()
        guard board.setString(text, forType: .string) else { throw PilotError.invalid("无法写入剪贴板。") }
    }
    static func clipboardData(image: Bool, from board: NSPasteboard = .general) throws -> Data {
        guard board.availableType(from: [.fileURL]) == nil else {
            throw PilotError.invalid("剪贴板中是文件。请复制文本或图片内容后再试。")
        }
        if image {
            guard let type = board.availableType(from: [.png, .tiff]), let data = board.data(forType: type), !data.isEmpty else {
                throw PilotError.invalid("剪贴板中没有图片。请先复制图片内容或截图。")
            }
            return data
        }
        guard let text = board.string(forType: .string), !text.isEmpty, !text.utf8.contains(0), text.utf8.count <= 8 * 1024 * 1024 else {
            throw PilotError.invalid("请先复制不超过 8 MiB 的非空文本。")
        }
        return Data(text.utf8)
    }
    static func terminalRequest(path: String, terminal: TerminalChoice) throws -> (directory: URL, application: URL) {
        let folder = try Paths.directory(path)
        guard let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminal.bundleID) else { throw PilotError.invalid("未安装 \(terminal.title)，请在设置中选择 Terminal。") }
        return (folder, application)
    }
    static func openTerminal(path: String, terminal: TerminalChoice, completion: @escaping (Error?) -> Void) throws {
        let request = try terminalRequest(path: path, terminal: terminal)
        let options = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([request.directory], withApplicationAt: request.application, configuration: options) { _, error in completion(error) }
    }
}

extension NativeActions {
    // Read only on demand. Resolve disk availability separately on the worker.
    static func directoryPath(from board: NSPasteboard) throws -> String {
        let invalid = PilotError.invalid("请复制一个本机文件夹或完整目录路径。")
        guard board.pasteboardItems?.count == 1 else { throw invalid }
        let path: String
        let text = board.string(forType: .string)?.trimmingCharacters(in: .newlines)
        if let raw = board.string(forType: .fileURL) ?? text, let url = URL(string: raw), url.isFileURL {
            guard (url.host ?? "").isEmpty || url.host == "localhost", url.query == nil, url.fragment == nil else { throw invalid }
            path = url.path
        } else if let text, board.availableType(from: [.fileURL]) == nil {
            path = text == "~" || text.hasPrefix("~/") ? (text as NSString).expandingTildeInPath : text
        } else { throw invalid }
        guard path.rangeOfCharacter(from: .newlines) == nil else { throw invalid }
        try Paths.validate(path)
        return path
    }
}
