import Foundation

public enum Action: String, Codable, CaseIterable {
    case createFile, createCustomFile, createFolder, pasteText, pasteImage
    case copyPath, copyShellPath, copyFileURL, copyName, copyStem, copyParent, copyExtension, markdownLink
    case terminal, editor, favorite, addFavorite, settings, hideItems, showItems, hideContents, showContents
    case copyTo, copyFavorite, duplicate, fileInfo, convertPNG, convertJPEG, convertHEIC, compactJPEG, thumbnailPNG, imagesPDF, sha256

    // Let Launch Services transfer keyboard focus before presenting an accessory
    // panel. Clipboard-only actions should leave the user in Finder.
    public var activatesHost: Bool {
        switch self {
        case .copyPath, .copyShellPath, .copyFileURL, .copyName, .copyStem, .copyParent, .copyExtension, .markdownLink,
             .terminal, .editor, .favorite: return false
        default: return true
        }
    }
}
public struct ActionRequest: Codable, Equatable {
    static let payloadLimit = 24_000
    public var version = 1
    public var id: UUID
    public var action: Action
    public var paths: [String]
    public var editor: EditorChoice?
    public var template: Template?
    public var favoriteID: UUID?
    public var customTemplateID: UUID?
    public init(action: Action, paths: [String] = [], template: Template? = nil, favoriteID: UUID? = nil, customTemplateID: UUID? = nil, editor: EditorChoice? = nil) {
        self.editor = editor; self.id = UUID(); self.action = action; self.paths = paths; self.template = template; self.favoriteID = favoriteID; self.customTemplateID = customTemplateID
    }
    public func validate() throws {
        guard version == 1, paths.count <= 100 else { throw PilotError.invalid("不支持的操作或一次选择超过 100 个文件。") }
        for path in paths { try Paths.validate(path) }
        switch action {
        case .createFile: guard paths.count == 1, template != nil else { throw PilotError.invalid("新建文件参数不完整。") }
        case .createCustomFile: guard paths.count == 1, customTemplateID != nil else { throw PilotError.invalid("自定义模板参数不完整。") }
        case .copyFavorite:
            guard favoriteID != nil, !paths.isEmpty else { throw PilotError.invalid("缺少所选项目或目标目录。") }
        case .editor:
            guard editor != nil, !paths.isEmpty else { throw PilotError.invalid("缺少编辑器或要打开的项目。") }
        case .createFolder, .pasteText, .pasteImage, .terminal, .addFavorite, .hideContents, .showContents: guard paths.count == 1 else { throw PilotError.invalid("请选择一个目录。") }
        case .copyPath, .copyShellPath, .copyFileURL, .copyName, .copyStem, .copyParent, .copyExtension, .markdownLink,
             .hideItems, .showItems, .copyTo, .duplicate, .fileInfo, .convertPNG, .convertJPEG, .convertHEIC, .compactJPEG, .thumbnailPNG, .imagesPDF, .sha256:
            guard !paths.isEmpty else { throw PilotError.invalid("没有可操作的文件。") }
        case .favorite: guard favoriteID != nil, paths.isEmpty else { throw PilotError.invalid("常用目录参数不完整。") }
        case .settings: guard paths.isEmpty else { throw PilotError.invalid("无效的设置请求。") }
        }
        if action != .createCustomFile && customTemplateID != nil { throw PilotError.invalid("此操作不接受自定义模板。") }
        if action != .createFile && template != nil { throw PilotError.invalid("此操作不接受模板。") }
        if action != .editor && editor != nil { throw PilotError.invalid("此操作不接受编辑器。") }
        if action != .favorite && action != .copyFavorite && favoriteID != nil { throw PilotError.invalid("此操作不接受目录标识。") }
    }
    static func selectionFits(_ paths: [String]) -> Bool {
        let request = ActionRequest(action: .copyFavorite, paths: paths, favoriteID: UUID())
        guard let data = try? JSONEncoder().encode(request) else { return false }
        return data.count <= payloadLimit
    }
    public func url() throws -> URL {
        try validate()
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.payloadLimit else { throw PilotError.invalid("选中的路径过多，请分批操作。") }
        var c = URLComponents(); c.scheme = "rightpilot"; c.host = "action"
        c.queryItems = [URLQueryItem(name: "payload", value: data.base64EncodedString())]
        guard let url = c.url else { throw PilotError.invalid("无法生成操作请求。") }; return url
    }
    public static func decode(_ url: URL) throws -> ActionRequest {
        guard url.absoluteString.utf8.count <= 40_000, let c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.scheme == "rightpilot", c.host == "action", c.path.isEmpty, c.fragment == nil, c.user == nil, c.password == nil, c.port == nil,
              let items = c.queryItems, items.count == 1, items[0].name == "payload", let value = items[0].value, let data = Data(base64Encoded: value), data.count <= Self.payloadLimit else { throw PilotError.invalid("无效的 RightPilot 操作链接。") }
        let request = try JSONDecoder().decode(ActionRequest.self, from: data); try request.validate(); return request
    }
}
public enum CopyFormat { case path, shell, fileURL, name, stem, parent, fileExtension, markdownLink }
public enum ClipboardText {
    public static func render(_ paths: [String], as format: CopyFormat, isDirectory: (String) -> Bool = { path in var directory: ObjCBool = false; return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue }) throws -> String {
        guard !paths.isEmpty else { throw PilotError.invalid("没有可复制的路径。") }
        for p in paths { try Paths.validate(p) }
        return try paths.map { path in
            let url = URL(fileURLWithPath: path)
            switch format {
            case .path: return path
            case .shell: return Paths.shellQuote(path)
            case .fileURL: return url.absoluteString
            case .name: return url.lastPathComponent
            case .stem: return isDirectory(path) ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
            case .parent: return url.deletingLastPathComponent().path
            case .fileExtension:
                guard !url.pathExtension.isEmpty, !isDirectory(path) else { throw PilotError.invalid("请选择带扩展名的文件。") }
                return url.pathExtension
            case .markdownLink:
                let label = url.lastPathComponent.replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
                    .components(separatedBy: .newlines).joined(separator: " ")
                return "[\(label)](<\(url.absoluteString)>)"
            }
        }.joined(separator: format == .shell ? " " : "\n")
    }
}
// Template bodies stay in the host; the extension receives only menu metadata.
public struct MenuSnapshot: Codable {
    public struct TemplateInfo: Codable {
        public var id: UUID; public var name: String; public var suffix: String; public var enabled: Bool
    }
    public var version = 1
    public var revision: UUID?
    public var menuOrder: [MenuSection]?
    public var pinnedFeatures: [Feature]?
    public var enabled: Set<Feature>
    public var templates: Set<Template>
    public var favorites: [Favorite]
    public var terminal: TerminalChoice
    public var revealCreated: Bool
    public var customTemplates: [TemplateInfo]
    public init(_ c: Configuration, revision: UUID? = nil) {
        self.revision = revision; menuOrder = c.menuOrder; pinnedFeatures = c.pinnedFeatures; enabled = c.enabled; templates = c.templates; favorites = c.favorites
        terminal = c.terminal; revealCreated = c.revealCreated
        customTemplates = c.customTemplates.map { TemplateInfo(id: $0.id, name: $0.name, suffix: $0.suffix, enabled: $0.enabled) }
    }
    public func configuration() throws -> Configuration {
        guard version == 1 else { throw PilotError.invalid("不支持的菜单快照版本。") }
        var c = Configuration(); c.enabled = enabled; c.templates = templates; c.favorites = favorites
        c.menuOrder = menuOrder ?? MenuSection.allCases
        if let pinnedFeatures { c.pinnedFeatures = pinnedFeatures }
        c.terminal = terminal; c.revealCreated = revealCreated
        c.customTemplates = customTemplates.map { CustomTemplate(id: $0.id, name: $0.name, suffix: $0.suffix, body: "", enabled: $0.enabled) }
        try c.validate(); return c
    }
}
public enum PilotIPC {
    public static let config = "cn.aichanning.RightPilot.config.v2"
    public static let requestConfig = "cn.aichanning.RightPilot.requestConfig.v2"
    public static let acknowledge = "cn.aichanning.RightPilot.ack.v2"
    public static func encode(_ configuration: Configuration, revision: UUID? = nil) throws -> String {
        try configuration.validate()
        return String(decoding: try JSONEncoder().encode(MenuSnapshot(configuration, revision: revision)), as: UTF8.self)
    }
    public static func snapshot(_ text: String) throws -> MenuSnapshot {
        guard text.utf8.count <= 180_000 else { throw PilotError.invalid("配置过大。") }
        let value = try JSONDecoder().decode(MenuSnapshot.self, from: Data(text.utf8))
        _ = try value.configuration(); return value
    }
    public static func decode(_ text: String) throws -> Configuration { try snapshot(text).configuration() }
}
