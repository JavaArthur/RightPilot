import Foundation

public enum PilotError: LocalizedError {
    case invalid(String)
    public var errorDescription: String? { if case .invalid(let text) = self { return text }; return nil }
}
public enum Template: String, Codable, CaseIterable {
    case text, markdown, docx, xlsx, pptx, rtf, csv, empty
    case json, yaml, xml, html, css, javascript, typescript, swift, java, python, shell, sql
    public var title: String {
        switch self {
        case .text: return "文本文档"
        case .markdown: return "Markdown"
        case .docx: return "Word 文档"
        case .xlsx: return "Excel 工作簿"
        case .pptx: return "PowerPoint 演示文稿"
        case .rtf: return "富文本文档"
        case .csv: return "CSV 表格"
        case .empty: return "空白文件（自定扩展名）"
        case .python: return "Python"
        case .shell: return "Shell 脚本"
        case .javascript: return "JavaScript"
        case .typescript: return "TypeScript"
        case .swift: return "Swift"
        case .java: return "Java"
        case .html: return "HTML 网页"
        default: return rawValue.uppercased()
        }
    }
    public var suffix: String {
        switch self {
        case .empty: return ""
        case .text: return "txt"
        case .markdown: return "md"
        case .python: return "py"
        case .shell: return "sh"
        case .javascript: return "js"
        case .typescript: return "ts"
        default: return rawValue
        }
    }
    public var isDeveloper: Bool {
        switch self {
        case .text, .markdown, .docx, .xlsx, .pptx, .rtf, .csv, .empty: return false
        default: return true
        }
    }
    public var contents: Data {
        let value: String
        switch self {
        case .docx: return OfficeTemplates.docx
        case .xlsx: return OfficeTemplates.xlsx
        case .pptx: return OfficeTemplates.pptx
        case .json: value = "{}\n"; case .yaml: value = "# YAML\n"; case .python: value = "#!/usr/bin/env python3\n"; case .shell: value = "#!/bin/sh\n"; case .rtf: value = "{\\rtf1\\ansi\\deff0 {\\fonttbl {\\f0 Helvetica;}}\\f0\\fs24 \n}"; case .csv: value = "column1,column2\n"; case .html: value = "<!doctype html>\n<html lang=\"zh-CN\"><head><meta charset=\"utf-8\"><title>Untitled</title></head><body></body></html>\n"; case .xml: value = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<root/>\n"; default: value = "" }
        return Data(value.utf8)
    }
}
public enum Feature: String, Codable, CaseIterable {
    case newFile, newFolder, fromClipboard, copyPath, shellPath, fileURL, copyName, copyStem
    case copyParent, copyExtension, markdownLink, terminal, editor, favorites, visibility, copyTo
    case duplicate, fileInfo, imageConversion, checksum
    public var title: String {
        switch self {
        case .newFile: return "新建文件"
        case .newFolder: return "新建文件夹"
        case .fromClipboard: return "剪贴板存为文件"
        case .copyPath: return "复制路径"
        case .shellPath: return "复制 Shell 路径"
        case .fileURL: return "复制文件链接"
        case .copyName: return "复制文件名"
        case .copyStem: return "复制文件名（不含扩展名）"
        case .copyParent: return "复制上级目录路径"
        case .copyExtension: return "复制扩展名"
        case .markdownLink: return "复制 Markdown 链接"
        case .terminal: return "在终端打开"
        case .editor: return "用编辑器打开"
        case .favorites: return "常用目录"
        case .visibility: return "隐藏／取消隐藏"
        case .copyTo: return "复制到指定目录或常用目录"
        case .duplicate: return "创建副本"
        case .fileInfo: return "查看文件信息"
        case .imageConversion: return "图片转换与缩放"
        case .checksum: return "文件 SHA-256"
        }
    }
}
public enum EditorChoice: String, Codable, CaseIterable {
    case vscode = "com.microsoft.VSCode", cursor = "com.todesktop.230313mzl4w4u92"
    case zed = "dev.zed.Zed", sublime = "com.sublimetext.4", bbedit = "com.barebones.bbedit"
    case textEdit = "com.apple.TextEdit"
    public var title: String {
        switch self {
        case .vscode: return "Visual Studio Code"
        case .cursor: return "Cursor"
        case .zed: return "Zed"
        case .sublime: return "Sublime Text"
        case .bbedit: return "BBEdit"
        case .textEdit: return "文本编辑"
        }
    }
}
public enum MenuSection: String, CaseIterable, Codable {
    case newFile, newFolder, clipboard, copyPath, moreCopies, terminal, editor, favorites, tools, images
}
public enum TerminalChoice: String, Codable, CaseIterable {
    case terminal, iterm
    public var title: String { self == .terminal ? "Terminal" : "iTerm2" }
    public var bundleID: String { self == .terminal ? "com.apple.Terminal" : "com.googlecode.iterm2" }
}
public struct Favorite: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var path: String
    public init(id: UUID = UUID(), name: String, path: String) { self.id = id; self.name = name; self.path = path }
}
public struct CustomTemplate: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var suffix: String
    public var body: String
    public var enabled: Bool
    public init(id: UUID = UUID(), name: String, suffix: String, body: String, enabled: Bool = true) {
        self.id = id; self.name = name; self.suffix = suffix; self.body = body; self.enabled = enabled
    }
    public func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 80,
              !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw PilotError.invalid("模板名称需要 1–80 个字符，且不能包含控制字符。") }
        guard !suffix.isEmpty, suffix.utf8.count <= 20,
              suffix.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" }) else { throw PilotError.invalid("扩展名需要 1–20 字节，只能包含字母、数字、下划线或连字符，不含点号。") }
        guard body.utf8.count <= 64 * 1024, !body.utf8.contains(0) else { throw PilotError.invalid("模板正文不能超过 64 KiB，且不能包含空字符。") }
    }
}
public struct Configuration: Codable, Equatable {
    public static let currentVersion = 5
    public var version = currentVersion
    public var menuOrder = MenuSection.allCases
    public var pinnedFeatures: [Feature] = [.copyPath]
    public var enabled: Set<Feature> = Set(Feature.allCases)
    public var templates: Set<Template> = Set(Template.allCases)
    public var favorites: [Favorite] = []
    public var terminal: TerminalChoice = .terminal
    public var revealCreated = true
    public var customTemplates: [CustomTemplate] = []
    public init() {}
    private enum CodingKeys: String, CodingKey { case version, menuOrder, pinnedFeatures, enabled, templates, favorites, terminal, revealCreated, customTemplates }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let storedVersion = try c.decode(Int.self, forKey: .version)
        guard (1...Self.currentVersion).contains(storedVersion) else { throw PilotError.invalid("配置版本不受支持，原文件已保留。") }
        version = Self.currentVersion
        enabled = try c.decode(Set<Feature>.self, forKey: .enabled)
        templates = try c.decode(Set<Template>.self, forKey: .templates)
        favorites = try c.decode([Favorite].self, forKey: .favorites)
        terminal = try c.decode(TerminalChoice.self, forKey: .terminal)
        revealCreated = try c.decode(Bool.self, forKey: .revealCreated)
        if storedVersion >= 3 { customTemplates = try c.decode([CustomTemplate].self, forKey: .customTemplates) }
        if storedVersion < 4 {
            enabled.formUnion([.fromClipboard, .copyParent, .copyExtension, .markdownLink, .editor, .duplicate, .fileInfo])
            templates.formUnion([.docx, .xlsx, .pptx, .empty, .css, .javascript, .typescript, .swift, .java, .sql])
        } else { menuOrder = try c.decode([MenuSection].self, forKey: .menuOrder) }
        if storedVersion >= 5 { pinnedFeatures = try c.decode([Feature].self, forKey: .pinnedFeatures) }
        if storedVersion < 3 { enabled.insert(.copyStem) }
        if storedVersion == 1 {
            enabled.formUnion([.visibility, .copyTo, .imageConversion, .checksum])
            templates.formUnion([.rtf, .csv, .html, .xml])
        }
        try validate()
    }
    public static func initial(home: URL) -> Configuration {
        var c = Configuration()
        // Finder caches these IDs even before the user first saves preferences.
        c.favorites = [
            ("144A9A35-8760-4C5A-84DB-6277C9A3189B", "桌面", "Desktop"),
            ("E06DFBCC-DA61-4146-8355-29F9BA39F71D", "下载", "Downloads"),
            ("337B688D-D068-4FF0-BA57-97D769E83C92", "文稿", "Documents")
        ].map { Favorite(id: UUID(uuidString: $0.0)!, name: $0.1, path: home.appendingPathComponent($0.2).path) }
        return c
    }
    public func validate() throws {
        guard version == Self.currentVersion else { throw PilotError.invalid("配置版本不受支持，原文件已保留。") }
        guard Set(pinnedFeatures).count == pinnedFeatures.count else { throw PilotError.invalid("右键第一层不能重复固定同一功能。") }
        guard menuOrder.count == MenuSection.allCases.count, Set(menuOrder).count == menuOrder.count else { throw PilotError.invalid("菜单顺序不完整或含重复分组。") }
        guard favorites.count <= 30, Set(favorites.map(\.id)).count == favorites.count else { throw PilotError.invalid("常用目录最多 30 个，且标识不能重复。") }
        guard customTemplates.count <= 30, Set(customTemplates.map(\.id)).count == customTemplates.count else { throw PilotError.invalid("自定义模板最多 30 个，且标识不能重复。") }
        guard customTemplates.reduce(0, { $0 + $1.body.utf8.count }) <= 1024 * 1024 else { throw PilotError.invalid("模板正文总量不能超过 1 MiB。") }
        for template in customTemplates { try template.validate() }
        for f in favorites {
            guard !f.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, f.name.count <= 80, !f.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw PilotError.invalid("目录名称需要 1–80 个字符。") }
            try Paths.validate(f.path)
        }
    }
}
public enum ConfigurationStore {
    public static func read(_ url: URL, fallback: Configuration) throws -> Configuration {
        guard FileManager.default.fileExists(atPath: url.path) else { return fallback }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
        guard size <= 8 * 1024 * 1024 else { throw PilotError.invalid("配置文件过大，原文件已保留。") }
        let value = try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: url))
        try value.validate(); return value
    }
    public static func save(_ value: Configuration, to url: URL) throws {
        try value.validate()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
            guard size <= 8 * 1024 * 1024 else { throw PilotError.invalid("配置文件过大，保存已暂停。") }
            let existing = try Data(contentsOf: url)
            _ = try JSONDecoder().decode(Configuration.self, from: existing)
            let object = try JSONSerialization.jsonObject(with: existing) as? [String: Any]
            if let version = object?["version"] as? Int, version < Configuration.currentVersion {
                let backup = url.appendingPathExtension("v\(version).backup")
                if !FileManager.default.fileExists(atPath: backup.path) { try existing.write(to: backup, options: .withoutOverwriting) }
            }
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
public enum Paths {
    public static func validate(_ path: String) throws {
        guard path.hasPrefix("/"), path.utf8.count <= 4096, !path.utf8.contains(0), !path.split(separator: "/").contains("..") else { throw PilotError.invalid("路径必须是有效的本机绝对路径。") }
    }
    public static func directory(_ path: String) throws -> URL {
        try validate(path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { throw PilotError.invalid("目录不存在或无法访问：\(path)") }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    public static func shellQuote(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
