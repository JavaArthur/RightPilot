import Foundation

public struct MenuContext {
    public var paths: [String]
    public var directory: String?
    public var files: [String]
    public var background: Bool
    public init(target: URL?, selected: [URL], background: Bool, isPackage: (URL) -> Bool = { _ in false }, isDirectory: (URL) -> Bool) {
        let selection = Array(selected.lazy.filter(\.isFileURL).prefix(101))
        self.background = background || selection.isEmpty
        if self.background {
            paths = target.map { $0.isFileURL ? [$0.path] : [] } ?? []
            directory = target.flatMap { $0.isFileURL && isDirectory($0) && !isPackage($0) ? $0.path : nil }
            files = []
            return
        }
        paths = selection.map(\.path)
        files = selection.filter { !isDirectory($0) }.map(\.path)
        if selection.count == 1 && files.isEmpty && !isPackage(selection[0]) {
            directory = paths.first
        } else if selection.count <= 100 {
            // Search results can span directories even when Finder has a target URL.
            let parents = Set(selection.map { $0.deletingLastPathComponent().path })
            directory = parents.count == 1 ? parents.first : nil
        } else {
            directory = nil
        }
    }
}
public enum MenuIcon: String, CaseIterable {
    case brand, clipboard, editor, info, document, folder, path, terminal, favorite, addFavorite, settings, shell, link, name, hide, show, copyTo, image, checksum, tools
    public var symbol: String {
        switch self {
        case .brand: return "computermouse.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .editor: return "square.and.pencil"
        case .info: return "info.circle"
        case .document: return "doc.badge.plus"; case .folder: return "folder.badge.plus"; case .path: return "doc.on.clipboard"
        case .terminal: return "terminal"; case .favorite: return "heart.fill"; case .addFavorite: return "folder.badge.plus"; case .settings: return "gearshape"
        case .shell: return "chevron.left.forwardslash.chevron.right"; case .link: return "link"; case .name: return "textformat.abc"
        case .hide: return "eye.slash"; case .show: return "eye"; case .copyTo: return "doc.on.doc"; case .image: return "photo"; case .checksum: return "number"; case .tools: return "wrench.and.screwdriver"
        }
    }
}
public struct MenuEntry {
    public var title: String
    public var action: ActionRequest?
    public var children: [MenuEntry]
    public var enabled: Bool
    public var icon: MenuIcon
    var feature: Feature?
    public var isSeparator: Bool { title.isEmpty && action == nil && children.isEmpty }
    public init(_ title: String, action: ActionRequest? = nil, children: [MenuEntry] = [], enabled: Bool = true, icon: MenuIcon = .document, feature: Feature? = nil) {
        self.title = title; self.action = action; self.children = children
        self.enabled = enabled; self.icon = icon; self.feature = feature
    }
}
public enum MenuPolicy {
    /// Finder controls the position of the entire extension block. Keep our
    /// entry first and move chosen features out of their original groups.
    public static func finderEntries(context: MenuContext, configuration c: Configuration, editors: [EditorChoice] = []) -> [MenuEntry] {
        let content = entries(context: context, configuration: c, editors: editors)
        let pinned = Set(c.pinnedFeatures)
        var shortcuts: [Feature: [MenuEntry]] = [:]
        func remaining(_ entry: MenuEntry) -> MenuEntry? {
            guard entry.enabled else { return entry }
            if let feature = entry.feature {
                guard pinned.contains(feature) else { return entry }
                shortcuts[feature, default: []].append(entry)
                return nil
            }
            // Wrapper groups such as “更多复制” contain independent features.
            guard !entry.children.isEmpty else { return entry }
            var group = entry
            group.children = entry.children.compactMap(remaining)
            return group.children.isEmpty ? nil : group
        }
        var nested = content.compactMap(remaining)
        if nested.first?.isSeparator == true { nested.removeFirst() }
        var result = [MenuEntry("RightPilot", children: nested, icon: .brand)]
        for feature in c.pinnedFeatures {
            guard let items = shortcuts[feature] else { continue }
            if feature == .visibility {
                result.append(MenuEntry(feature.title, children: items, icon: .hide))
            } else {
                result += items
            }
        }
        return result
    }

    public static func entries(context: MenuContext, configuration c: Configuration, editors: [EditorChoice] = []) -> [MenuEntry] {
        var groups = [MenuSection: MenuEntry]()
        let directory = context.directory.map { [$0] } ?? []
        let paths = context.paths
        let withinLimit = paths.count <= 100
        // Preflight the largest selection request once, including JSON escaping.
        // Otherwise a deep folder selection can silently fail at URL dispatch.
        let tooLong = withinLimit && !paths.isEmpty && !ActionRequest.selectionFits(paths)
        let validSelection = !paths.isEmpty && withinLimit && !tooLong
        let onlyFiles = !context.background && paths.count == context.files.count
        if c.enabled.contains(.newFile) {
            let children = templates(in: directory, configuration: c)
            if !children.isEmpty { groups[.newFile] = MenuEntry("新建文件", children: children, enabled: !directory.isEmpty, feature: .newFile) }
        }
        if c.enabled.contains(.newFolder) {
            groups[.newFolder] = MenuEntry("新建文件夹…", action: ActionRequest(action: .createFolder, paths: directory), enabled: !directory.isEmpty, icon: .folder, feature: .newFolder)
        }
        if c.enabled.contains(.fromClipboard) {
            groups[.clipboard] = MenuEntry("剪贴板存为文件", children: [
                MenuEntry("文本存为 TXT…", action: ActionRequest(action: .pasteText, paths: directory)),
                MenuEntry("图片存为 PNG…", action: ActionRequest(action: .pasteImage, paths: directory), icon: .image)
            ], enabled: !directory.isEmpty, icon: .clipboard, feature: .fromClipboard)
        }
        if c.enabled.contains(.copyPath) {
            groups[.copyPath] = MenuEntry("复制路径", action: ActionRequest(action: .copyPath, paths: paths), enabled: validSelection, icon: .path, feature: .copyPath)
        }
        let formats: [(Feature, Action, MenuIcon)] = [
            (.copyName, .copyName, .name), (.copyStem, .copyStem, .name), (.copyExtension, .copyExtension, .name),
            (.copyParent, .copyParent, .folder), (.shellPath, .copyShellPath, .shell),
            (.fileURL, .copyFileURL, .link), (.markdownLink, .markdownLink, .link)
        ]
        var copies: [MenuEntry] = []
        for (feature, action, icon) in formats where c.enabled.contains(feature) {
            if feature == .copyExtension && (!onlyFiles || paths.contains(where: { ($0 as NSString).pathExtension.isEmpty })) { continue }
            if feature == .copyStem && context.files.isEmpty { continue }
            copies.append(MenuEntry(feature.title, action: ActionRequest(action: action, paths: paths), enabled: validSelection, icon: icon, feature: feature))
        }
        if !copies.isEmpty { groups[.moreCopies] = MenuEntry("更多复制", children: copies, enabled: validSelection, icon: .copyTo) }
        if c.enabled.contains(.terminal) {
            groups[.terminal] = MenuEntry("在 \(c.terminal.title) 打开", action: ActionRequest(action: .terminal, paths: directory), enabled: !directory.isEmpty, icon: .terminal, feature: .terminal)
        }
        if c.enabled.contains(.editor) {
            let children = editors.filter { $0 != .textEdit || onlyFiles }.map {
                MenuEntry($0.title, action: ActionRequest(action: .editor, paths: paths, editor: $0), icon: .editor)
            }
            if !children.isEmpty { groups[.editor] = MenuEntry("用编辑器打开", children: children, enabled: validSelection, icon: .editor, feature: .editor) }
        }
        if c.enabled.contains(.favorites) {
            var children = c.favorites.map { MenuEntry($0.name, action: ActionRequest(action: .favorite, favoriteID: $0.id), icon: .favorite) }
            children.append(MenuEntry("将此目录加入常用…", action: ActionRequest(action: .addFavorite, paths: directory), enabled: !directory.isEmpty, icon: .addFavorite))
            groups[.favorites] = MenuEntry("常用目录", children: children, icon: .favorite, feature: .favorites)
        }
        var tools: [MenuEntry] = []
        if !context.background {
            if c.enabled.contains(.copyTo) {
                tools.append(MenuEntry("复制到目录…", action: ActionRequest(action: .copyTo, paths: paths), enabled: validSelection, icon: .copyTo, feature: .copyTo))
                if c.enabled.contains(.favorites), !c.favorites.isEmpty {
                    let destinations = c.favorites.map { MenuEntry($0.name + "…", action: ActionRequest(action: .copyFavorite, paths: paths, favoriteID: $0.id), icon: .favorite) }
                    tools.append(MenuEntry("复制到常用目录", children: destinations, enabled: validSelection, icon: .favorite, feature: .copyTo))
                }
            }
            if c.enabled.contains(.duplicate) {
                tools.append(MenuEntry("在原处创建副本…", action: ActionRequest(action: .duplicate, paths: paths), enabled: validSelection, icon: .copyTo, feature: .duplicate))
            }
            if c.enabled.contains(.fileInfo) {
                tools.append(MenuEntry("查看文件信息", action: ActionRequest(action: .fileInfo, paths: paths), enabled: validSelection, icon: .info, feature: .fileInfo))
            }
            if c.enabled.contains(.checksum), onlyFiles {
                tools.append(MenuEntry("复制 SHA-256", action: ActionRequest(action: .sha256, paths: paths), enabled: validSelection, icon: .checksum, feature: .checksum))
            }
        }
        if c.enabled.contains(.visibility) {
            if !context.background {
                tools.append(MenuEntry("隐藏所选项目…", action: ActionRequest(action: .hideItems, paths: paths), enabled: validSelection, icon: .hide, feature: .visibility))
                tools.append(MenuEntry("取消隐藏所选项目…", action: ActionRequest(action: .showItems, paths: paths), enabled: validSelection, icon: .show, feature: .visibility))
            }
            if context.background || (paths.count == 1 && paths.first == context.directory) {
                tools.append(MenuEntry("隐藏当前目录中的项目…", action: ActionRequest(action: .hideContents, paths: directory), enabled: !directory.isEmpty, icon: .hide, feature: .visibility))
                tools.append(MenuEntry("取消隐藏当前目录中的项目…", action: ActionRequest(action: .showContents, paths: directory), enabled: !directory.isEmpty, icon: .show, feature: .visibility))
            }
        }
        if !tools.isEmpty { groups[.tools] = MenuEntry("文件操作", children: tools, icon: .tools) }
        let extensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "bmp", "gif", "webp"]
        if c.enabled.contains(.imageConversion), onlyFiles, paths.allSatisfy({ extensions.contains(($0 as NSString).pathExtension.lowercased()) }) {
            let formats: [(String, Action)] = [
                ("转换为 PNG", .convertPNG), ("转换为 JPEG（白色背景）", .convertJPEG), ("转换为 HEIC", .convertHEIC),
                ("压缩 JPEG（最长边 1920）", .compactJPEG), ("生成 PNG 缩略图（最长边 512）", .thumbnailPNG),
                (paths.count > 1 ? "合并为一个 PDF…" : "另存为 PDF…", .imagesPDF)
            ]
            let children = formats.map { MenuEntry($0.0, action: ActionRequest(action: $0.1, paths: paths), icon: .image) }
            groups[.images] = MenuEntry("图片转换", children: children, enabled: validSelection, icon: .image, feature: .imageConversion)
        }
        var entries = c.menuOrder.compactMap { groups[$0] }
        if !withinLimit { entries.insert(MenuEntry("一次最多选择 100 项，请分批操作", enabled: false, icon: .info), at: 0) }
        if tooLong { entries.insert(MenuEntry("所选路径过长，请分批操作", enabled: false, icon: .info), at: 0) }
        if !entries.isEmpty { entries.append(MenuEntry("")) }
        entries.append(MenuEntry("RightPilot 设置…", action: ActionRequest(action: .settings), icon: .settings))
        return entries
    }

    private static func templates(in directory: [String], configuration: Configuration) -> [MenuEntry] {
        let enabled = Template.allCases.filter { configuration.templates.contains($0) }
        func entry(_ template: Template) -> MenuEntry {
            let label = template.title + (template.suffix.isEmpty ? "" : " (.\(template.suffix))")
            return MenuEntry(label, action: ActionRequest(action: .createFile, paths: directory, template: template))
        }
        var entries = enabled.filter { !$0.isDeveloper }.map(entry)
        let developer = enabled.filter(\.isDeveloper).map(entry)
        if developer.count > 4 {
            entries.append(MenuEntry("代码与配置", children: developer, icon: .shell))
        } else { entries += developer }
        let custom = configuration.customTemplates.filter(\.enabled)
        if !entries.isEmpty && !custom.isEmpty { entries.append(MenuEntry("")) }
        entries += custom.map { MenuEntry($0.name + " (.\($0.suffix))", action: ActionRequest(action: .createCustomFile, paths: directory, customTemplateID: $0.id)) }
        return entries
    }
}
