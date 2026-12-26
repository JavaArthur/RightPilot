import Foundation
import Darwin

public enum FileCreator {
    public static func validateName(_ name: String) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains(":"), !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains), name.utf8.count <= 255 else { throw PilotError.invalid("名称不能为空，且不能包含 /、:、控制字符或超过 255 字节。") }
    }
    /// A pasted name may replace the selected extension as well as the stem.
    /// Leave explicit extensions and dotfiles alone, and support extensionless templates.
    public static func completedName(_ input: String, suffix: String?, requireSuffix: Bool = false) throws -> String {
        try validateName(input)
        guard let suffix, !suffix.isEmpty else { return input }
        guard input.caseInsensitiveCompare("." + suffix) != .orderedSame else { throw PilotError.invalid("请在扩展名前输入文件名。") }
        let ext = (input as NSString).pathExtension
        if ext.caseInsensitiveCompare(suffix) == .orderedSame { return input }
        if !requireSuffix && (input.hasPrefix(".") || input.hasSuffix(".") || !ext.isEmpty) { return input }
        let name = input + "." + suffix
        try validateName(name)
        return name
    }
    public static func suggestedName(in directory: URL, stem: String, suffix: String? = nil) -> String {
        let ending = suffix.flatMap { $0.isEmpty ? nil : "." + $0 } ?? ""
        for index in 1...10_000 {
            let tail = (index == 1 ? "" : " \(index)") + ending
            var base = stem
            while !base.isEmpty && base.utf8.count + tail.utf8.count > 255 { base.removeLast() }
            let name = (base.isEmpty ? "未命名" : base) + tail
            var info = stat()
            if lstat(directory.appendingPathComponent(name).path, &info) != 0 { return name }
        }
        return UUID().uuidString + ending
    }
    @discardableResult public static func create(in directory: URL, name: String, template: Template?) throws -> URL {
        try validateName(name)
        guard directory.isFileURL else { throw PilotError.invalid("只能在本地文件夹中创建文件。") }
        _ = try Paths.directory(directory.path)
        let url = directory.appendingPathComponent(name)
        if let template {
            return try write(template.contents, in: directory, name: name)
        } else {
            guard mkdir(url.path, mode_t(0o755)) == 0 else { throw failure(errno, name: name) }
        }
        return url
    }
    @discardableResult public static func write(_ data: Data, in directory: URL, name: String) throws -> URL {
        try validateName(name)
        guard directory.isFileURL else { throw PilotError.invalid("只能在本地目录写入文件。") }
        _ = try Paths.directory(directory.path)
        let url = directory.appendingPathComponent(name)
        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o644))
        guard fd >= 0 else { throw failure(errno, name: name) }
        var completed = false
        defer { if !completed { removeIncompleteFile(url, descriptor: fd) }; Darwin.close(fd) }
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let n = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw failure(errno, name: name) }; offset += n
            }
        }
        guard fsync(fd) == 0 else { throw failure(errno, name: name) }
        completed = true
        return url
    }
    // Clean up only the exact inode created by this operation, never a replacement.
    public static func removeIncompleteFile(_ url: URL, descriptor: Int32) {
        var opened = stat(); var current = stat()
        if fstat(descriptor, &opened) == 0, lstat(url.path, &current) == 0,
           opened.st_dev == current.st_dev, opened.st_ino == current.st_ino { Darwin.unlink(url.path) }
    }
    private static func failure(_ code: Int32, name: String) -> Error {
        if code == EEXIST { return PilotError.invalid("“\(name)”已存在，请换一个名称；原文件没有改动。") }
        return NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSLocalizedDescriptionKey: "无法创建“\(name)”：\(String(cString: strerror(code)))"])
    }
}
