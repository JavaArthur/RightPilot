import Foundation
import Darwin
import RightPilotCore

var passed = 0
var failed = 0
func check(_ name: String, _ body: () throws -> Bool) {
    do { if try body() { passed += 1; print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") } }
    catch { failed += 1; print("FAIL \(name): \(error)") }
}
func rejects(_ body: () throws -> Void) -> Bool { do { try body(); return false } catch { return true } }
let root = FileManager.default.temporaryDirectory.appendingPathComponent("RightPilot-checks-" + UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

for template in Template.allCases {
    check("create \(template.rawValue) with exact template bytes") {
        let url = try FileCreator.create(in: root, name: "sample." + template.suffix, template: template)
        return try Data(contentsOf: url) == template.contents
    }
}
check("JSON template parses") { let data = try Data(contentsOf: root.appendingPathComponent("sample.json")); return (try JSONSerialization.jsonObject(with: data)) is [String: Any] }
check("create folder") { let url = try FileCreator.create(in: root, name: "folder", template: nil); return try Paths.directory(url.path).path == url.path }
check("file collision preserves original") {
    let url = root.appendingPathComponent("sample.txt"); try Data("original".utf8).write(to: url)
    let rejected = rejects { _ = try FileCreator.create(in: root, name: "sample.txt", template: .json) }
    let contents = try String(contentsOf: url); return rejected && contents == "original"
}
check("folder collision preserves original") { rejects { _ = try FileCreator.create(in: root, name: "folder", template: nil) } }
check("dangling symlink is not followed") {
    let link = root.appendingPathComponent("link"); let target = root.appendingPathComponent("must-not-exist")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    return rejects { _ = try FileCreator.create(in: root, name: "link", template: .text) } && !FileManager.default.fileExists(atPath: target.path)
}
for name in ["", "  ", ".", "..", "../escape", "a/b", "a:b", "line\nname", String(repeating: "a", count: 256)] {
    check("reject invalid filename \(String(reflecting: name.prefix(20)))") { rejects { try FileCreator.validateName(name) } }
}
check("unicode and shell punctuation preserved literally") {
    let name = "中文 ' $(touch bad);.txt"
    let url = try FileCreator.create(in: root, name: name, template: .text)
    return FileManager.default.fileExists(atPath: url.path) && !FileManager.default.fileExists(atPath: root.appendingPathComponent("bad").path)
}
check("collision suggestion numbers filenames") { FileCreator.suggestedName(in: root, stem: "sample", suffix: "txt") == "sample 2.txt" }
check("reject nonexistent directory") { rejects { _ = try Paths.directory(root.appendingPathComponent("absent").path) } }
check("reject file used as directory") { rejects { _ = try Paths.directory(root.appendingPathComponent("sample.txt").path) } }
for path in ["relative/path", "/a/../b", "/nul\0value", "file:///tmp/x"] {
    check("reject invalid path \(String(reflecting: path))") { rejects { try Paths.validate(path) } }
}
check("shell escaping protects apostrophes and dollar expressions") { Paths.shellQuote("/tmp/a'b $(id)") == "'/tmp/a'\\''b $(id)'" }
check("multiselect raw paths preserve order") { try ClipboardText.render(["/a", "/b"], as: .path) == "/a\n/b" }
check("multiselect shell paths are separate arguments") { try ClipboardText.render(["/a b", "/c"], as: .shell) == "'/a b' '/c'" }
check("file URL percent encodes special characters") { try ClipboardText.render(["/tmp/a #中.txt"], as: .fileURL) == URL(fileURLWithPath: "/tmp/a #中.txt").absoluteString }
check("copy names") { try ClipboardText.render(["/a/中.txt", "/b/x"], as: .name) == "中.txt\nx" }
check("copy parent paths preserves order and repeated parents") {
    try ClipboardText.render(["/a/文 件.txt", "/a/x", "/root.txt", "/b/c"], as: .parent) == "/a\n/a\n/\n/b"
}
check("copy only the last extension with original case") {
    try ClipboardText.render(["/a/archive.tar.gz", "/b/封面.PNG"], as: .fileExtension) == "gz\nPNG"
}
check("copy extension rejects mixed extensionless files and dotted directories") {
    ["/a/README", "/a/.gitignore", "/a/folder.txt"].allSatisfy { path in
        rejects { _ = try ClipboardText.render(["/a/a.txt", path], as: .fileExtension, isDirectory: { $0 == "/a/folder.txt" }) }
    }
}
check("Markdown links escape brackets, backslashes and line breaks and retain file URLs") {
    let paths = ["/a/中 [#]\\x\n().md", "/b/file ?.txt"]
    let expected = "[中 \\[#\\]\\\\x ().md](<file:///a/%E4%B8%AD%20%5B%23%5D%5Cx%0A().md>)\n[file ?.txt](<file:///b/file%20%3F.txt>)"
    return try ClipboardText.render(paths, as: .markdownLink) == expected
}
check("empty copy rejected") { rejects { _ = try ClipboardText.render([], as: .path) } }
check("URL roundtrip preserves ID and unusual filename") {
    let request = ActionRequest(action: .copyPath, paths: ["/tmp/空 格?#'\n.txt"])
    return try ActionRequest.decode(request.url()) == request
}
check("request IDs do not share a mailbox slot") { ActionRequest(action: .settings).id != ActionRequest(action: .settings).id }
for url in ["https://action?payload=abc", "rightpilot://wrong", "rightpilot://action?payload=bad", "rightpilot://action?payload=e30=&payload=e30=", "rightpilot://user@action?payload=e30="] {
    check("reject malformed action URL \(url)") { rejects { _ = try ActionRequest.decode(URL(string: url)!) } }
}
check("missing template rejected") { rejects { try ActionRequest(action: .createFile, paths: [root.path]).validate() } }
check("empty terminal context rejected") { rejects { try ActionRequest(action: .terminal).validate() } }
check("extraneous template rejected") { rejects { try ActionRequest(action: .settings, template: .text).validate() } }
check("oversized selection rejected") { rejects { try ActionRequest(action: .copyPath, paths: Array(repeating: "/tmp/x", count: 101)).validate() } }
check("oversized serialized paths rejected") { rejects { _ = try ActionRequest(action: .copyPath, paths: Array(repeating: "/" + String(repeating: "a", count: 400), count: 100)).url() } }
check("future action version rejected") { var r = ActionRequest(action: .settings); r.version = 2; return rejects { try r.validate() } }
// Exercise the inbound boundary without passing through the sender's validation.
func inboundRequest(_ fields: [String: Any]) throws -> ActionRequest {
    let base: [String: Any] = ["version": 1, "id": UUID().uuidString, "paths": ["/tmp/sample.txt"]]
    let data = try JSONSerialization.data(withJSONObject: base.merging(fields) { _, value in value })
    let url = URL(string: "rightpilot://action?payload=" + data.base64EncodedString())!
    return try ActionRequest.decode(url)
}
check("editor payload requires a known app, a selection and no unrelated IDs") {
    let editor = EditorChoice.vscode.rawValue
    guard try inboundRequest(["action": "editor", "editor": editor]).editor == .vscode else { return false }
    let invalid: [[String: Any]] = [
        ["action": "editor"], ["action": "editor", "editor": "com.example.OtherApp"],
        ["action": "editor", "editor": editor, "paths": []],
        ["action": "editor", "editor": editor, "favoriteID": UUID().uuidString],
        ["action": "copyPath", "editor": editor]
    ]
    return invalid.allSatisfy { fields in rejects { _ = try inboundRequest(fields) } }
}
check("favorite and clipboard requests reject missing or extra paths and identifiers") {
    let id = UUID().uuidString
    let invalid: [[String: Any]] = [
        ["action": "favorite", "favoriteID": id],
        ["action": "copyFavorite"], ["action": "copyFavorite", "favoriteID": id, "paths": []],
        ["action": "copyFavorite", "favoriteID": "not-a-uuid"],
        ["action": "copyTo", "favoriteID": id], ["action": "pasteText", "paths": []],
        ["action": "pasteImage", "paths": ["/a", "/b"]], ["action": "pasteText", "template": "text"],
        ["action": "duplicate", "paths": ["/a/../b"]], ["action": "unknown"]
    ]
    return invalid.allSatisfy { fields in rejects { _ = try inboundRequest(fields) } }
}
let store = root.appendingPathComponent("config.json")
check("configuration roundtrip and IPC") {
    var config = Configuration.initial(home: root); config.terminal = .iterm; config.enabled.remove(.fileURL)
    try ConfigurationStore.save(config, to: store)
    return try ConfigurationStore.read(store, fallback: Configuration()) == config && PilotIPC.decode(PilotIPC.encode(config)) == config
}
check("corrupt config is preserved") {
    let data = Data("{broken".utf8); try data.write(to: store)
    let rejected = rejects { _ = try ConfigurationStore.read(store, fallback: Configuration()) }
    let current = try Data(contentsOf: store); return rejected && current == data
}
check("future config is rejected without changing file") {
    var config = Configuration(); config.version = Configuration.currentVersion + 1
    let data = try JSONEncoder().encode(config); try data.write(to: store)
    let rejected = rejects { _ = try ConfigurationStore.read(store, fallback: Configuration()) }
    let saveRejected = rejects { try ConfigurationStore.save(Configuration(), to: store) }
    let current = try Data(contentsOf: store); return rejected && saveRejected && current == data
}
check("missing config uses fallback") { let fallback = Configuration.initial(home: root); return try ConfigurationStore.read(root.appendingPathComponent("missing.json"), fallback: fallback) == fallback }
check("duplicate favorite IDs rejected") { var c = Configuration(); let f = Favorite(name: "x", path: root.path); c.favorites = [f, f]; return rejects { try c.validate() } }
check("favorite count limit enforced") { var c = Configuration(); c.favorites = (1...31).map { Favorite(name: "\($0)", path: root.path) }; return rejects { try c.validate() } }
let folder = root.appendingPathComponent("folder")
let file = root.appendingPathComponent("sample.txt")
let isDir: (URL) -> Bool = { $0 == root || $0 == folder }
check("background ignores stale selection") { let c = MenuContext(target: root, selected: [file], background: true, isDirectory: isDir); return c.paths == [root.path] && c.directory == root.path }
check("single folder targets that folder") { let c = MenuContext(target: root, selected: [folder], background: false, isDirectory: isDir); return c.directory == folder.path }
check("single file targets containing folder") { let c = MenuContext(target: file, selected: [file], background: false, isDirectory: isDir); return c.directory == root.path }
check("mixed parent context disables directory actions") { let c = MenuContext(target: nil, selected: [file, URL(fileURLWithPath: "/other/x")], background: false, isDirectory: isDir); return c.directory == nil }
check("disabled features omitted from menu") { var c = Configuration(); c.enabled = []; let ctx = MenuContext(target: root, selected: [], background: true, isDirectory: isDir); let entries = MenuPolicy.entries(context: ctx, configuration: c); return entries.count == 1 && entries[0].action?.action == .settings }
check("no context disables file actions but leaves settings") {
    let entries = MenuPolicy.entries(context: MenuContext(target: nil, selected: [], background: true, isDirectory: isDir), configuration: Configuration())
    return entries.first(where: { $0.action?.action == .terminal })?.enabled == false && entries.last?.enabled == true
}
check("templates respect selected set") { var c = Configuration(); c.templates = [.json]; let items = MenuPolicy.entries(context: MenuContext(target: root, selected: [], background: true, isDirectory: isDir), configuration: c); return items.first?.children.count == 1 && items.first?.children.first?.action?.template == .json }
check("favorites requests use ID not an injected path") { var c = Configuration(); let f = Favorite(name: "常用", path: root.path); c.favorites = [f]; let items = MenuPolicy.entries(context: MenuContext(target: root, selected: [], background: true, isDirectory: isDir), configuration: c); let r = items.first(where: { $0.title == "常用目录" })?.children.first?.action; return r?.favoriteID == f.id && r?.paths.isEmpty == true }

func enabledActions(_ items: [MenuEntry]) -> [ActionRequest] {
    items.filter(\.enabled).flatMap { item in
        if let action = item.action { return [action] }
        return enabledActions(item.children)
    }
}
func menuActions(_ selection: [URL], background: Bool = false, config: Configuration = Configuration(),
                 editors: [EditorChoice] = EditorChoice.allCases) -> [ActionRequest] {
    let context = MenuContext(target: root, selected: selection, background: background, isDirectory: isDir)
    return enabledActions(MenuPolicy.entries(context: context, configuration: config, editors: editors))
}
let images = ["a.PNG", "b.Jpeg"].map { root.appendingPathComponent($0) }
check("Finder puts the brand first and moves copy path out exactly once") {
    for selection in [[], [root], images] {
        let context = MenuContext(target: root, selected: selection, background: selection.isEmpty, isDirectory: isDir)
        let menu = MenuPolicy.finderEntries(context: context, configuration: Configuration())
        guard menu.map(\.title) == ["RightPilot", "复制路径"], menu[0].icon == .brand,
              menu[1].action?.action == .copyPath, menu[1].action?.paths == context.paths,
              enabledActions(menu).filter({ $0.action == .copyPath }).count == 1 else { return false }
    }
    return true
}
check("unpinning everything preserves menu order and an empty pin list through IPC") {
    var c = Configuration()
    c.pinnedFeatures = []; c.menuOrder.reverse()
    let decoded = try PilotIPC.decode(PilotIPC.encode(c))
    let ctx = MenuContext(target: root, selected: images, background: false, isDirectory: isDir)
    let menu = MenuPolicy.finderEntries(context: ctx, configuration: decoded)
    return decoded.pinnedFeatures.isEmpty && menu.count == 1
        && menu[0].children.map(\.title) == MenuPolicy.entries(context: ctx, configuration: c).map(\.title)
}
check("all 20 features can move to Finder without losing or duplicating actions") {
    var c = Configuration.initial(home: root)
    c.customTemplates = [CustomTemplate(name: "周报", suffix: "txt", body: "正文")]
    let ctx = MenuContext(target: root, selected: images, background: false, isDirectory: isDir)
    let editors = EditorChoice.allCases
    let baseline = MenuPolicy.entries(context: ctx, configuration: c, editors: editors)
    for feature in Feature.allCases {
        c.pinnedFeatures = [feature]
        let menu = MenuPolicy.finderEntries(context: ctx, configuration: c, editors: editors)
        guard menu.count > 1, menu.dropFirst().allSatisfy({ $0.enabled && !$0.isSeparator }),
              enabledActions(menu).count == enabledActions(baseline).count else { return false }
    }
    c.pinnedFeatures = Feature.allCases.reversed()
    let menu = MenuPolicy.finderEntries(context: ctx, configuration: c, editors: editors)
    let actions = enabledActions(menu)
    return menu[0].children.count == 1 && menu[0].children.first?.action?.action == .settings
        && actions.map(\.action.rawValue).sorted() == enabledActions(baseline).map(\.action.rawValue).sorted()
        && actions.compactMap(\.template) == Template.allCases
}
check("pinned order respects scope, disabled switches and original group boundaries") {
    var c = Configuration()
    c.pinnedFeatures = [.copyName, .imageConversion, .checksum, .copyPath, .copyStem, .newFolder]
    c.enabled.remove(.copyPath)
    let background = MenuContext(target: root, selected: [], background: true, isDirectory: isDir)
    let first = MenuPolicy.finderEntries(context: background, configuration: c)
    guard first.dropFirst().compactMap({ $0.action?.action }) == [.copyName, .createFolder], first.count == 3,
          !enabledActions(first).contains(where: { $0.action == .copyPath }) else { return false }
    let other = root.appendingPathComponent("sub/image.jpg")
    let mixed = MenuContext(target: root, selected: [images[0], other], background: false, isDirectory: isDir)
    let second = MenuPolicy.finderEntries(context: mixed, configuration: c)
    return second.dropFirst().map(\.title) == ["复制文件名", "图片转换", "复制 SHA-256", "复制文件名（不含扩展名）"]
        && !enabledActions(second).contains { $0.action == .createFolder }
}
check("v4 settings migrate without overwriting user choices and retain a byte-exact backup") {
    var original = Configuration.initial(home: root)
    original.enabled.remove(.terminal); original.menuOrder.reverse()
    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as! [String: Any]
    object["version"] = 4; object.removeValue(forKey: "pinnedFeatures")
    let data = try JSONSerialization.data(withJSONObject: object)
    let file = root.appendingPathComponent("v4-preferences.json")
    try data.write(to: file)
    var c = try ConfigurationStore.read(file, fallback: Configuration())
    guard c == original, c.pinnedFeatures == [.copyPath], try Data(contentsOf: file) == data else { return false }
    c.pinnedFeatures = [.newFolder, .copyName, .copyPath]
    try ConfigurationStore.save(c, to: file)
    return try ConfigurationStore.read(file, fallback: Configuration()) == c
        && PilotIPC.decode(PilotIPC.encode(c)) == c && Data(contentsOf: file.appendingPathExtension("v4.backup")) == data
}
check("previous snapshots default to copy path and duplicate pins are rejected") {
    var old = MenuSnapshot(Configuration())
    old.pinnedFeatures = nil
    guard try old.configuration().pinnedFeatures == [.copyPath] else { return false }
    old.pinnedFeatures = [.copyName, .copyName]
    return rejects { _ = try old.configuration() }
}
check("all menu actions, templates and editor choices survive URL dispatch") {
    var c = Configuration.initial(home: root)
    c.customTemplates = [CustomTemplate(name: "示例", suffix: "md", body: "private")]
    let requests = menuActions(images, config: c) + menuActions([], background: true, config: c)
    for request in requests {
        guard try ActionRequest.decode(request.url()) == request else { return false }
    }
    return Set(requests.map(\.action)) == Set(Action.allCases)
        && Set(requests.compactMap(\.template)) == Set(Template.allCases)
        && Set(requests.compactMap(\.editor)) == Set(EditorChoice.allCases)
        && Set(requests.map(\.id)).count == requests.count
}
check("background and selectionless toolbar exclude stale selection-only operations") {
    for actions in [menuActions([file], background: true), menuActions([])] {
        let kinds = Set(actions.map(\.action))
        guard kinds.isSuperset(of: [.pasteText, .pasteImage, .copyPath, .hideContents, .showContents]),
              kinds.isDisjoint(with: [.sha256, .duplicate, .fileInfo, .copyTo, .copyExtension, .hideItems]),
              !actions.contains(where: { $0.editor == .textEdit }),
              actions.allSatisfy({ $0.paths.isEmpty || $0.paths == [root.path] }) else { return false }
    }
    return true
}
check("single folder targets itself, mixed folders do not implicitly process only the files") {
    let directory = menuActions([folder])
    let mixed = menuActions([folder, file])
    return directory.first(where: { $0.action == .pasteText })?.paths == [folder.path]
        && directory.first(where: { $0.action == .showContents })?.paths == [folder.path]
        && Set(mixed.map(\.action)).isDisjoint(with: [.sha256, .copyExtension, .hideContents, .showContents])
        && !mixed.contains(where: { $0.editor == .textEdit })
        && mixed.first(where: { $0.action == .fileInfo })?.paths == [folder.path, file.path]
}
check("cross-directory Finder search results never use the search target as a destination") {
    let selection = [file, folder.appendingPathComponent("other.txt")]
    let actions = menuActions(selection)
    return Set(actions.map(\.action)).isDisjoint(with: [.createFile, .createFolder, .pasteText, .pasteImage, .terminal, .addFavorite])
        && actions.first(where: { $0.action == .copyPath })?.paths == selection.map(\.path)
}
check("editor list only offers available, compatible applications") {
    let editors: [EditorChoice] = [.cursor, .textEdit]
    return menuActions([file], editors: []).compactMap(\.editor).isEmpty
        && menuActions([file], editors: editors).compactMap(\.editor) == editors
        && menuActions([folder], editors: editors).compactMap(\.editor) == [.cursor]
}
check("copy to favorite binds the chosen ID and selection, never the destination path") {
    var config = Configuration.initial(home: root)
    let destinations = menuActions(images, config: config).filter { $0.action == .copyFavorite }
    guard destinations.compactMap(\.favoriteID) == config.favorites.map(\.id),
          destinations.allSatisfy({ $0.paths == images.map(\.path) }) else { return false }
    for feature in [Feature.favorites, .copyTo] {
        config.enabled.remove(feature)
        guard !menuActions(images, config: config).contains(where: { $0.action == .copyFavorite }) else { return false }
        config.enabled.insert(feature)
    }
    return true
}
check("100 images support batch operations, 101 never dispatch partial selections") {
    let selection = (0..<100).map { URL(fileURLWithPath: "/sample/图\($0).png") }
    let actions = menuActions(selection)
    let batch: Set<Action> = [.copyPath, .fileInfo, .duplicate, .convertHEIC, .compactJPEG, .thumbnailPNG, .sha256]
    for kind in batch {
        guard let request = actions.first(where: { $0.action == kind }), request.paths == selection.map(\.path),
              try ActionRequest.decode(request.url()) == request else { return false }
    }
    let excessive = MenuContext(target: root, selected: selection + images.prefix(1), background: false, isDirectory: isDir)
    let entries = MenuPolicy.entries(context: excessive, configuration: Configuration(), editors: [.vscode])
    return entries.first?.enabled == false && entries.first?.title.contains("100") == true
        && enabledActions(entries).map(\.action) == [.settings]
}
check("exclusive creation permits one concurrent winner") {
    let lock = NSLock(); var wins = 0
    DispatchQueue.concurrentPerform(iterations: 20) { _ in
        if (try? FileCreator.create(in: root, name: "race.json", template: .json)) != nil { lock.lock(); wins += 1; lock.unlock() }
    }
    let data = try Data(contentsOf: root.appendingPathComponent("race.json")); return wins == 1 && data == Template.json.contents
}
check("v1 settings migration preserves disabled features and favorites") {
    var c = Configuration(); c.enabled = [.terminal, .favorites]; c.templates = [.json]
    c.favorites = [Favorite(name: "mine", path: root.path)]
    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]; object["version"] = 1
    object.removeValue(forKey: "customTemplates"); object.removeValue(forKey: "menuOrder")
    let migrated = try JSONDecoder().decode(Configuration.self, from: JSONSerialization.data(withJSONObject: object))
    return migrated.version == Configuration.currentVersion && !migrated.enabled.contains(.copyPath) && migrated.enabled.contains(.visibility) && migrated.templates.contains(.rtf) && !migrated.templates.contains(.shell) && migrated.favorites == c.favorites
}
check("RTF has a real format header") { String(decoding: Template.rtf.contents, as: UTF8.self).hasPrefix("{\\rtf1") }
check("new operation protocol roundtrip") {
    for action in [Action.hideItems, .showItems, .hideContents, .showContents, .copyTo, .convertPNG, .convertJPEG, .sha256] {
        let r = ActionRequest(action: action, paths: [root.path]); if try ActionRequest.decode(r.url()) != r { return false }
    }; return true
}
check("SHA256 matches published abc test vector") {
    let url = try FileCreator.write(Data("abc".utf8), in: root, name: "abc")
    return try FileOperations.sha256(url.path) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
}
check("SHA256 rejects folders and symlinks") {
    let link = root.appendingPathComponent("hash-link"); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    return rejects { _ = try FileOperations.sha256(root.path) } && rejects { _ = try FileOperations.sha256(link.path) }
}
check("hidden flag roundtrip preserves content and unrelated flags") {
    let url = try FileCreator.write(Data("keep".utf8), in: root, name: "visibility.txt")
    var before = stat(); lstat(url.path, &before)
    let hide = FileOperations.setHidden([url.path], hidden: true)
    var hidden = stat(); lstat(url.path, &hidden)
    let show = FileOperations.setHidden([url.path], hidden: false)
    var after = stat(); lstat(url.path, &after)
    let content = try String(contentsOf: url)
    return hide.succeeded.count == 1 && show.succeeded.count == 1 && hidden.st_flags & UInt32(UF_HIDDEN) != 0 && after.st_flags == before.st_flags && content == "keep"
}
check("visibility skips symlinks and dotfiles") {
    let dot = try FileCreator.write(Data(), in: root, name: ".keep")
    let link = root.appendingPathComponent("hash-link")
    let result = FileOperations.setHidden([dot.path, link.path], hidden: true)
    return result.succeeded.isEmpty && result.failures.count == 2
}
check("directory visibility lists direct children only") {
    let nested = try FileCreator.create(in: folder, name: "nested", template: .text)
    let children = try FileOperations.immediateChildren(of: root.path)
    let canonical = Set(children.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path })
    return canonical.contains(folder.resolvingSymlinksInPath().path) && !canonical.contains(nested.resolvingSymlinksInPath().path)
}
check("copy preserves source and refuses collision") {
    let source = root.appendingPathComponent("abc")
    let first = FileOperations.copy([source.path], to: folder)
    let second = FileOperations.copy([source.path], to: folder)
    let sourceData = try Data(contentsOf: source); let targetData = try Data(contentsOf: folder.appendingPathComponent("abc"))
    return first.succeeded.count == 1 && second.failures.count == 1 && sourceData == targetData
}
check("copy refuses directory into itself") { FileOperations.copy([root.path], to: folder).failures.count == 1 }
check("mixed copy success reports partial failure") { let r = FileOperations.copy([root.appendingPathComponent("sample.json").path, root.appendingPathComponent("nonexistent").path], to: folder); return r.succeeded.count == 1 && r.failures.count == 1 }
check("image menu rejects mixed nonimage selection") {
    let ctx = MenuContext(target: root, selected: [root.appendingPathComponent("a.png"), file], background: false, isDirectory: isDir)
    return !MenuPolicy.entries(context: ctx, configuration: Configuration()).contains { $0.icon == .image }
}
check("background visibility targets directory not stale selection") {
    let ctx = MenuContext(target: root, selected: [file], background: true, isDirectory: isDir)
    let tools = MenuPolicy.entries(context: ctx, configuration: Configuration()).first(where: { $0.title == "文件操作" })!.children
    return tools.first(where: { $0.action?.action == .hideItems }) == nil && tools.first(where: { $0.action?.action == .showContents })?.action?.paths == [root.path]
}
check("v2 migration and backup preserve exact original bytes") {
    let url = root.appendingPathComponent("legacy.json")
    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Configuration())) as! [String: Any]
    object["version"] = 2; object.removeValue(forKey: "customTemplates"); object["enabled"] = ["copyPath"]
    object.removeValue(forKey: "menuOrder")
    let old = try JSONSerialization.data(withJSONObject: object); try old.write(to: url)
    var migrated = try ConfigurationStore.read(url, fallback: Configuration())
    let expected: Set<Feature> = [.copyPath, .copyStem, .fromClipboard, .copyParent, .copyExtension, .markdownLink, .editor, .duplicate, .fileInfo]
    guard migrated.version == Configuration.currentVersion, migrated.enabled == expected, migrated.customTemplates.isEmpty else { return false }
    migrated.revealCreated = false; try ConfigurationStore.save(migrated, to: url)
    return try Data(contentsOf: url.appendingPathExtension("v2.backup")) == old && ConfigurationStore.read(url, fallback: Configuration()) == migrated
}
check("v3 upgrades without mutating old settings and backs up the original on first save") {
    let url = root.appendingPathComponent("legacy-v3.json")
    let backup = url.appendingPathExtension("v3.backup")
    var original = Configuration.initial(home: root)
    original.enabled = [.newFile, .copyPath, .favorites]
    original.templates = [.json, .text]
    original.customTemplates = [CustomTemplate(name: "周报", suffix: "md", body: "# 周报\n", enabled: false)]
    original.terminal = .iterm; original.revealCreated = false
    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as! [String: Any]
    object["version"] = 3; object.removeValue(forKey: "menuOrder")
    let bytes = try JSONSerialization.data(withJSONObject: object, options: .prettyPrinted)
    try bytes.write(to: url)
    var migrated = try ConfigurationStore.read(url, fallback: Configuration())
    guard migrated.version == Configuration.currentVersion, migrated.menuOrder == MenuSection.allCases,
          migrated.favorites == original.favorites, migrated.customTemplates == original.customTemplates,
          migrated.terminal == .iterm, !migrated.revealCreated,
          migrated.enabled.isSuperset(of: original.enabled.union([.fromClipboard, .editor, .duplicate])),
          migrated.enabled.isDisjoint(with: [.copyStem, .copyTo, .terminal]),
          migrated.templates.isSuperset(of: [.text, .json, .docx, .xlsx, .pptx, .empty]),
          migrated.templates.isDisjoint(with: [.shell, .html, .markdown]),
          try Data(contentsOf: url) == bytes, !FileManager.default.fileExists(atPath: backup.path) else { return false }
    migrated.enabled.remove(.editor); migrated.templates.remove(.xlsx)
    try ConfigurationStore.save(migrated, to: url)
    let saved = try ConfigurationStore.read(url, fallback: Configuration())
    // Restoring an older configuration must not replace the first migration backup.
    try JSONSerialization.data(withJSONObject: object).write(to: url)
    try ConfigurationStore.save(migrated, to: url)
    return try saved == migrated && Data(contentsOf: backup) == bytes
}
check("menu order survives save, IPC and rendering while settings stays last") {
    var c = Configuration(); c.enabled = [.terminal, .newFolder, .copyPath]
    c.menuOrder.reverse()
    let url = root.appendingPathComponent("order.json")
    try ConfigurationStore.save(c, to: url)
    let saved = try ConfigurationStore.read(url, fallback: Configuration())
    let revision = UUID()
    let snapshot = try PilotIPC.snapshot(PilotIPC.encode(saved, revision: revision))
    let decoded = try snapshot.configuration()
    let ctx = MenuContext(target: root, selected: [], background: true, isDirectory: isDir)
    let entries = MenuPolicy.entries(context: ctx, configuration: decoded)
    return snapshot.revision == revision && decoded == c && saved == c
        && entries.compactMap { $0.action?.action } == [.terminal, .copyPath, .createFolder, .settings]
        && entries.last?.action?.action == .settings
}
check("current configuration rejects and preserves malformed configuration fields") {
    let c = Configuration()
    let url = root.appendingPathComponent("broken-v4.json")
    let order = c.menuOrder.map(\.rawValue)
    var repeated = order; repeated[0] = repeated[1]
    let badFields: [(String, Any?)] = [
        ("pinnedFeatures", nil), ("pinnedFeatures", ["copyPath", "copyPath"]), ("pinnedFeatures", ["unknown"]),
        ("menuOrder", nil), ("menuOrder", Array(order.dropFirst())), ("menuOrder", repeated),
        ("menuOrder", ["unknown"] + Array(order.dropFirst())), ("customTemplates", nil)
    ]
    for (field, value) in badFields {
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]
        object[field] = value
        let bytes = try JSONSerialization.data(withJSONObject: object); try bytes.write(to: url)
        guard rejects({ _ = try ConfigurationStore.read(url, fallback: c) }),
              rejects({ try ConfigurationStore.save(c, to: url) }), try Data(contentsOf: url) == bytes else { return false }
    }
    return true
}
check("old IPC snapshots use default order, invalid and future snapshots are rejected") {
    var snapshot = MenuSnapshot(Configuration())
    func decode() throws -> Configuration { try PilotIPC.decode(String(decoding: JSONEncoder().encode(snapshot), as: UTF8.self)) }
    snapshot.menuOrder = nil
    guard try decode().menuOrder == MenuSection.allCases else { return false }
    snapshot.menuOrder = Array(repeating: .editor, count: MenuSection.allCases.count)
    guard rejects({ _ = try decode() }) else { return false }
    snapshot.menuOrder = MenuSection.allCases; snapshot.version += 1
    return rejects { _ = try decode() }
}
check("saving over externally damaged configuration is rejected") {
    let url = root.appendingPathComponent("damaged.json"); let bytes = Data("broken".utf8); try bytes.write(to: url)
    let rejected = rejects { try ConfigurationStore.save(Configuration(), to: url) }
    return try rejected && Data(contentsOf: url) == bytes
}
check("custom template body roundtrip and metadata-only IPC") {
    var c = Configuration(); let template = CustomTemplate(name: "会议记录", suffix: "md", body: "# 私有正文\n")
    c.customTemplates = [template]
    let text = try PilotIPC.encode(c); let decoded = try PilotIPC.decode(text)
    let roundtrip = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(c))
    return roundtrip == c && !text.contains("私有正文") && decoded.customTemplates.first?.id == template.id && decoded.customTemplates.first?.body == ""
}
check("custom template limits and invalid suffixes rejected") {
    let invalid = ["../txt", ".txt", "", "a/b", "txt\n"]
    for suffix in invalid { if !rejects({ try CustomTemplate(name: "x", suffix: suffix, body: "").validate() }) { return false } }
    return rejects { try CustomTemplate(name: "x", suffix: "txt", body: String(repeating: "a", count: 65537)).validate() }
        && rejects { try CustomTemplate(name: "x", suffix: "txt", body: "a\0b").validate() }
}
check("custom template total size and ID limits") {
    var c = Configuration(); let t = CustomTemplate(name: "x", suffix: "txt", body: "")
    c.customTemplates = [t, t]; guard rejects({ try c.validate() }) else { return false }
    c.customTemplates = (0..<31).map { CustomTemplate(name: "\($0)", suffix: "txt", body: "") }; guard rejects({ try c.validate() }) else { return false }
    c.customTemplates = (0..<17).map { CustomTemplate(name: "\($0)", suffix: "txt", body: String(repeating: "a", count: 65536)) }
    return rejects { try c.validate() }
}
check("custom action validates identifiers and does not carry body") {
    let id = UUID(); let request = ActionRequest(action: .createCustomFile, paths: [root.path], customTemplateID: id)
    return try ActionRequest.decode(request.url()) == request
        && rejects { try ActionRequest(action: .createCustomFile, paths: [root.path]).validate() }
        && rejects { try ActionRequest(action: .copyName, paths: [root.path], customTemplateID: id).validate() }
}
check("custom menu honors enabled order and uses stable IDs") {
    var c = Configuration(); c.templates = []
    let a = CustomTemplate(name: "A", suffix: "md", body: "secret")
    let b = CustomTemplate(name: "B", suffix: "txt", body: "", enabled: false)
    let d = CustomTemplate(name: "D", suffix: "json", body: "{}")
    c.customTemplates = [a, b, d]
    let ctx = MenuContext(target: root, selected: [], background: true, isDirectory: { _ in true })
    let entries = MenuPolicy.entries(context: ctx, configuration: c)
    return entries.first?.children.map { $0.action?.customTemplateID } == [a.id, d.id]
}
check("copy stem preserves directory dotfiles and removes only last extension") {
    try ClipboardText.render(["/a/archive.tar.gz", "/a/.gitignore", "/a/plain", "/a/folder.txt", "/a/中文 空格.md"], as: .stem, isDirectory: { $0 == "/a/folder.txt" }) == "archive.tar\n.gitignore\nplain\nfolder.txt\n中文 空格"
}
check("copy stem request roundtrip") { let r = ActionRequest(action: .copyStem, paths: ["/a/x.tar.gz"]); return try ActionRequest.decode(r.url()) == r }
check("name suggestion skips dangling symlink") {
    let link = root.appendingPathComponent("suggest.txt"); try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: root.appendingPathComponent("no-target").path)
    return FileCreator.suggestedName(in: root, stem: "suggest", suffix: "txt") == "suggest 2.txt"
}
check("hash cancellation happens between bounded reads") {
    let url = try FileCreator.write(Data(repeating: 7, count: 3 * 1024 * 1024), in: root, name: "cancel.bin")
    let token = CancellationToken(); var read: Int64 = 0
    do { _ = try FileOperations.sha256(url.path, cancellation: token) { value, _ in read = value; token.cancel() }; return false }
    catch is OperationCancelled { return read == 1024 * 1024 }
}
check("directory enumeration stops above 1000 direct children") {
    let directory = root.appendingPathComponent("many"); try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    for n in 0...1000 { try Data().write(to: directory.appendingPathComponent("\(n)")) }
    return rejects { _ = try FileOperations.immediateChildren(of: directory.path) }
}
check("snapshot revision is echoed without exposing template content") {
    let id = UUID(); let snapshot = try PilotIPC.snapshot(PilotIPC.encode(Configuration(), revision: id))
    return snapshot.revision == id
}
check("structured report retains all failures and destinations") {
    var report = TaskReport(title: "复制")
    report.items = (0..<15).map { ItemResult(source: "/source/\($0)", status: .failed, message: "错误 \($0)") }
    report.items.append(ItemResult(source: "/a", destination: "/b", status: .succeeded))
    return report.failed == 15 && report.succeeded == 1 && report.text.contains("错误 14") && report.text.contains("/a → /b")
}
check("incomplete file cleanup never removes a replaced pathname") {
    let url = root.appendingPathComponent("incomplete.bin")
    let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL, mode_t(0o600)); guard fd >= 0 else { return false }
    defer { Darwin.close(fd) }
    try FileManager.default.moveItem(at: url, to: root.appendingPathComponent("original-incomplete.bin"))
    try Data("replacement".utf8).write(to: url)
    FileCreator.removeIncompleteFile(url, descriptor: fd)
    return try Data(contentsOf: url) == Data("replacement".utf8)
}
check("oversized Finder selection bounds retained paths and metadata lookups") {
    var reads = 0
    let urls = (0..<10_000).map { root.appendingPathComponent("selection-\($0).txt") }
    let context = MenuContext(target: nil, selected: urls, background: false) { _ in reads += 1; return false }
    let entries = MenuPolicy.entries(context: context, configuration: Configuration())
    let hash = entries.flatMap(\.children).first { $0.action?.action == .sha256 }
    return context.paths.count == 101 && context.directory == nil && reads <= 101 && hash?.enabled == false
}
check("pasting a bare filename restores the suffix without changing explicit names") {
    try FileCreator.completedName("测试", suffix: "txt") == "测试.txt"
        && FileCreator.completedName("周报.TXT", suffix: "txt") == "周报.TXT"
        && FileCreator.completedName(".env", suffix: "txt") == ".env"
        && FileCreator.completedName("Makefile", suffix: nil) == "Makefile"
        && FileCreator.completedName("日志.yaml", suffix: "txt") == "日志.yaml"
        && rejects { _ = try FileCreator.completedName("..", suffix: "json") }
        && rejects { _ = try FileCreator.completedName(String(repeating: "a", count: 255), suffix: "txt") }
}
check("collision suggestion fits byte budget and preserves extension") {
    let stem = String(repeating: "文", count: 83) + "a"
    _ = try FileCreator.write(Data(), in: root, name: stem + ".txt")
    let next = FileCreator.suggestedName(in: root, stem: stem, suffix: "txt")
    try FileCreator.validateName(next)
    return next.hasSuffix(" 2.txt") && FileCreator.suggestedName(in: root, stem: "Makefile", suffix: "") == "Makefile"
}
check("copies use numbered names without overwriting earlier copies") {
    let source = try FileCreator.write(Data("original".utf8), in: root, name: "报告.tar.gz")
    let one = try FileOperations.duplicate(source.path)
    let two = try FileOperations.duplicate(source.path)
    return try one.lastPathComponent == "报告.tar 副本.gz" && two.lastPathComponent == "报告.tar 副本 2.gz"
        && [one, two, source].allSatisfy { try Data(contentsOf: $0) == Data("original".utf8) }
}
check("directory copies retain children and symlinks are not followed") {
    let source = try FileCreator.create(in: root, name: "v1.0", template: nil)
    _ = try FileCreator.write(Data("notes".utf8), in: source, name: "README")
    let copy = try FileOperations.duplicate(source.path)
    let link = root.appendingPathComponent("shortcut")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
    return try copy.lastPathComponent == "v1.0 副本"
        && Data(contentsOf: copy.appendingPathComponent("README")) == Data("notes".utf8)
        && FileOperations.details(link.path).contains("符号链接")
        && FileOperations.details(copy.appendingPathComponent("README").path).hasPrefix("普通文件 · 5 字节 · 权限 ")
        && rejects { _ = try FileOperations.duplicate(link.path) }
}
check("Finder requests focus for form actions and keeps it for clipboard-only actions") {
    [Action.createFile, .createFolder, .createCustomFile, .pasteText, .pasteImage, .imagesPDF, .copyTo, .settings].allSatisfy(\.activatesHost)
        && [Action.copyName, .copyPath, .copyParent, .copyExtension, .markdownLink, .favorite, .terminal].allSatisfy { !$0.activatesHost }
}
check("binary template names always end in the actual format") {
    try FileCreator.completedName("2026.12", suffix: "docx", requireSuffix: true) == "2026.12.docx"
        && FileCreator.completedName("截图.PNG", suffix: "png", requireSuffix: true) == "截图.PNG"
        && rejects { _ = try FileCreator.completedName(".txt", suffix: "txt") }
}
check("default folder IDs survive a fresh launch without saved preferences") {
    let old = Configuration.initial(home: root)
    let fresh = Configuration.initial(home: root)
    try fresh.validate()
    return old.favorites == fresh.favorites && fresh.favorites.count == 3
}
check("long paths cannot trigger oversized menu actions") {
    let items = (0..<100).map { root.appendingPathComponent(String(repeating: "a", count: 230) + "\($0).png") }
    let context = MenuContext(target: root, selected: items, background: false, isDirectory: isDir)
    let menu = MenuPolicy.entries(context: context, configuration: Configuration())
    return menu.first?.title.contains("路径过长") == true && !enabledActions(menu).contains { $0.paths.count == items.count }
}
// exit() bypasses top-level defer blocks, including on a successful run.
try FileManager.default.removeItem(at: root)
print("Core checks: \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
