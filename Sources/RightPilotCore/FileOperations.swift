import Foundation
import CryptoKit
import Darwin

public struct BatchOutcome {
    public var succeeded: [String] = []
    public var failures: [String] = []
    public init() {}
    public var summary: String {
        "成功 \(succeeded.count) 项，失败 \(failures.count) 项。" + (failures.isEmpty ? "" : "\n\n" + failures.prefix(8).joined(separator: "\n"))
    }
}
public enum FileOperations {
    public static func immediateChildren(of directory: String) throws -> [String] {
        let root = try Paths.directory(directory)
        var failure: Error?
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsSubdirectoryDescendants], errorHandler: { _, error in failure = error; return false }) else { throw PilotError.invalid("无法读取目录。") }
        var paths: [String] = []
        for case let url as URL in enumerator {
            paths.append(url.path)
            guard paths.count <= 1000 else { throw PilotError.invalid("目录项目超过 1000 个，请分批选择项目操作。") }
        }
        if let failure { throw failure }
        return paths.sorted()
    }
    public static func setHidden(_ paths: [String], hidden: Bool) -> BatchOutcome {
        var outcome = BatchOutcome()
        for path in paths {
            do {
                try Paths.validate(path)
                var info = stat()
                guard lstat(path, &info) == 0 else { throw posix() }
                guard info.st_mode & S_IFMT != S_IFLNK else { throw PilotError.invalid("跳过符号链接，不修改其目标。") }
                guard URL(fileURLWithPath: path).lastPathComponent.first != "." else { throw PilotError.invalid("点号文件保持原状；本功能不会重命名文件。") }
                let flags = hidden ? info.st_flags | UInt32(UF_HIDDEN) : info.st_flags & ~UInt32(UF_HIDDEN)
                guard lchflags(path, flags) == 0 else { throw posix() }
                outcome.succeeded.append(path)
            } catch { outcome.failures.append("\(URL(fileURLWithPath: path).lastPathComponent)：\(error.localizedDescription)") }
        }
        return outcome
    }
    public static func copy(_ paths: [String], to directory: URL) -> BatchOutcome {
        var result = BatchOutcome()
        for path in paths {
            do {
                try Paths.validate(path); _ = try Paths.directory(directory.path)
                let source = URL(fileURLWithPath: path)
                let destination = directory.appendingPathComponent(source.lastPathComponent)
                let sourceReal = source.resolvingSymlinksInPath().standardizedFileURL.path
                let destinationReal = destination.resolvingSymlinksInPath().standardizedFileURL.path
                guard destinationReal != sourceReal, !destinationReal.hasPrefix(sourceReal + "/") else { throw PilotError.invalid("不能复制到自身或其子目录。") }
                // Foundation refuses existing destinations, including dangling symlinks.
                try FileManager.default.copyItem(at: source, to: destination)
                result.succeeded.append(destination.path)
            } catch {
                let native = error as NSError
                let collision = (native.domain == NSCocoaErrorDomain && native.code == NSFileWriteFileExistsError) || (native.domain == NSPOSIXErrorDomain && native.code == Int(EEXIST))
                let reason = collision ? "目标目录已有同名项目，已跳过；原件和目标保持不变。" : error.localizedDescription + " 如已创建部分副本，请到目标目录检查。"
                result.failures.append("\(URL(fileURLWithPath: path).lastPathComponent)：\(reason)")
            }
        }
        return result
    }
    public static func duplicate(_ path: String) throws -> URL {
        try Paths.validate(path)
        let source = URL(fileURLWithPath: path).standardizedFileURL
        var info = stat()
        guard lstat(source.path, &info) == 0 else { throw posix() }
        let isFolder = info.st_mode & S_IFMT == S_IFDIR
        guard source.path != "/", isFolder || info.st_mode & S_IFMT == S_IFREG else {
            throw PilotError.invalid("仅支持普通文件和文件夹，跳过符号链接与根目录。")
        }
        let parent = source.deletingLastPathComponent()
        let stem = isFolder ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        let name = FileCreator.suggestedName(in: parent, stem: stem + " 副本", suffix: isFolder ? nil : source.pathExtension)
        try FileCreator.validateName(name)
        let destination = parent.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }
    public static func details(_ path: String) throws -> String {
        try Paths.validate(path)
        var info = stat()
        guard lstat(path, &info) == 0 else { throw posix() }
        let kind: String
        switch info.st_mode & S_IFMT {
        case S_IFDIR: kind = "文件夹"
        case S_IFLNK: kind = "符号链接"
        case S_IFREG:
            let exact = "\(info.st_size) 字节"
            let size = ByteCountFormatter.string(fromByteCount: info.st_size, countStyle: .file)
            kind = "普通文件 · " + (info.st_size < 1000 ? exact : "\(size)（\(exact)）")
        default: kind = "特殊文件"
        }
        let modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
        let created = Date(timeIntervalSince1970: TimeInterval(info.st_birthtimespec.tv_sec))
        let permissions = String(format: "%04o", Int(info.st_mode & 0o7777))
        return "\(kind) · 权限 \(permissions)\n创建于 \(created.formatted()) · 修改于 \(modified.formatted())"
    }
    public static func sha256(_ path: String, cancellation: CancellationToken? = nil, progress: ((Int64, Int64) -> Void)? = nil) throws -> String {
        try Paths.validate(path)
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw posix() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { Darwin.close(fd); throw PilotError.invalid("SHA-256 只支持普通文件，不读取链接、目录或设备。") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var hash = SHA256()
        var read: Int64 = 0
        while true {
            try cancellation?.check()
            let count = try autoreleasepool { () throws -> Int in
                guard let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty else { return 0 }
                hash.update(data: chunk); return chunk.count
            }
            if count == 0 { break }
            read += Int64(count); progress?(read, info.st_size)
        }
        try cancellation?.check()
        var after = stat()
        guard fstat(fd, &after) == 0, after.st_size == info.st_size, after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec, after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec else { throw PilotError.invalid("计算期间文件发生变化，请重试。") }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    private static func posix() -> Error { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
