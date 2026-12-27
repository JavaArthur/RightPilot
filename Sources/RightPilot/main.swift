import AppKit
import SwiftUI
import FinderSync
import Darwin

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let model: AppModel
    let tasks = OperationCoordinator()
    let state = SettingsState()
    let dialogs = DialogPresenter()
    lazy var settingsController = SettingsController(model: model, dialogs: dialogs)
    var statusItem: NSStatusItem!
    var settingsWindow: NSWindow?
    var tasksWindow: NSWindow?
    let registry = MenuRequestRegistry()
    private var forceQuit = false
    init(configURL: URL) { model = AppModel(configURL: configURL); super.init() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        installApplicationMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = PilotArtwork.statusIcon
        statusItem.button?.toolTip = model.versionLabel
        statusItem.button?.setAccessibilityLabel("RightPilot 菜单")
        let menu = NSMenu(); menu.delegate = self; statusItem.menu = menu
        dialogs.owner = { [weak self] in self?.settingsWindow?.isVisible == true ? self?.settingsWindow : nil }
        tasks.handler = { [weak self] in self?.perform($0) }
        tasks.showError = { [weak self] in self?.dialogs.error($0) }
        tasks.onPresentation = { [weak self] in self?.showTasks() }
        model.onReady = { [weak self] in self?.tasks.ready = true }
        tasks.ready = !model.loading
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(syncRequested(_:)), name: Notification.Name(PilotIPC.requestConfig), object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(syncAcknowledged(_:)), name: Notification.Name(PilotIPC.acknowledge), object: nil, suspensionBehavior: .deliverImmediately)
        if !model.loading { model.broadcast() }
        if CommandLine.arguments.contains("--settings") || !model.extensionEnabled { showSettings() }
    }
    func applicationDidBecomeActive(_ notification: Notification) { model.refreshStatus() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return true }
    @objc func syncRequested(_ note: Notification) { model.broadcast() }
    @objc func syncAcknowledged(_ note: Notification) { model.acknowledge(note.object as? String) }
    private func installApplicationMenu() {
        // Accessory apps still need an Edit menu for standard text editing keys.
        let bar = NSMenu()
        let appItem = NSMenuItem(); let appMenu = NSMenu(title: "RightPilot")
        appMenu.addItem(withTitle: "RightPilot 设置…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 RightPilot", action: #selector(quit), keyEquivalent: "q").target = self
        appItem.submenu = appMenu; bar.addItem(appItem)
        let editItem = NSMenuItem(); let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "z"); redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        for (title, action, key) in [("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        editItem.submenu = edit; bar.addItem(editItem)
        let windowItem = NSMenuItem(); let windows = NSMenu(title: "窗口")
        windows.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windows.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windows; bar.addItem(windowItem)
        NSApp.mainMenu = bar; NSApp.windowsMenu = windows
    }
    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = NSMenuItem(title: model.versionLabel, action: nil, keyEquivalent: "")
        status.image = PilotArtwork.brand(size: 18)
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        func add(_ title: String, _ action: Selector, _ icon: String, key: String = "") {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            item.target = self
        }
        add("RightPilot 设置…", #selector(showSettings), "gearshape", key: ",")
        add("自定义右键菜单…", #selector(customizeMenu), "pin")
        menu.addItem(.separator())
        add("选择目录进行操作…", #selector(chooseDirectory), "folder")
        add("选择文件进行操作…", #selector(chooseFiles), "doc")
        let queue = tasks.queued > 0 ? " · \(tasks.queued) 项排队" : ""
        let progress = tasks.current == nil ? "" : " · \(tasks.completed)/\(tasks.total)"
        add("任务与结果\(progress)\(queue)…", #selector(showTasks), "checklist")
        menu.addItem(.separator())
        add("退出 RightPilot", #selector(quit), "power", key: "q")
    }
    @objc func customizeMenu() {
        state.search = ""
        state.page = .menu
        showSettings()
    }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !forceQuit else { return .terminateNow }
        if model.pendingSaves > 0 { dialogs.error(PilotError.invalid("设置正在保存，请保存完成后再退出。")); return .terminateCancel }
        if tasks.busy {
            dialogs.confirm("仍有任务未完成", message: "退出会中断当前操作，复制中的文件可能留下不完整副本。建议先停止任务，等当前项目完成后退出。", accept: "仍然退出") { yes in
                if yes { self.forceQuit = true; NSApp.terminate(nil) }
            }; return .terminateCancel
        }
        return .terminateNow
    }
    @objc func showSettings() {
        if settingsWindow == nil {
            let window = EditingWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "RightPilot"; window.isReleasedWhenClosed = false; window.delegate = self
            window.minSize = NSSize(width: 800, height: 582)
            let frameName = CommandLine.arguments.contains("--config") ? "RightPilot.Verification.Settings" : "RightPilot.Settings.v1.2"
            window.setFrameAutosaveName(frameName)
            window.contentView = NSHostingView(rootView: SettingsView(model: model, state: state, tasks: tasks, controller: settingsController, chooseDirectory: { [weak self] in self?.chooseDirectory() }, chooseFiles: { [weak self] in self?.chooseFiles() }, showTasks: { [weak self] in self?.showTasks() }))
            if CommandLine.arguments.contains("--config") && CommandLine.arguments.contains("--verify-lifecycle") { print("verification: settings created"); fflush(stdout) }
            if CommandLine.arguments.contains("--config") && CommandLine.arguments.contains("--compact") { window.setContentSize(NSSize(width: 800, height: 560)); window.center() }
            else if !window.setFrameUsingName(frameName) { window.center() }; settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true); settingsWindow?.makeKeyAndOrderFront(nil)
    }
    @objc func showTasks() {
        if tasksWindow == nil {
            let window = EditingWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 520), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "RightPilot · 任务与结果"; window.isReleasedWhenClosed = false; window.delegate = self
            window.minSize = NSSize(width: 560, height: 402)
            window.contentView = NSHostingView(rootView: TasksView(tasks: tasks)); window.center(); tasksWindow = window
        }
        NSApp.activate(ignoringOtherApps: true); tasksWindow?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === settingsWindow {
            window.contentView = nil; settingsWindow = nil
            if CommandLine.arguments.contains("--config") && CommandLine.arguments.contains("--verify-lifecycle") { print("verification: settings released"); fflush(stdout) }
        }
        if window === tasksWindow { window.contentView = nil; tasksWindow = nil }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
    }
    @objc func chooseDirectory() { chooseItems(directory: true) }
    @objc func chooseFiles() { chooseItems(directory: false) }
    private func chooseItems(directory: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory; panel.canChooseFiles = !directory
        panel.allowsMultipleSelection = !directory; panel.prompt = "打开操作菜单"
        panel.begin { response in
            guard response == .OK, let first = panel.urls.first else { return }
            let context = MenuRenderer.context(target: first, selected: directory ? [] : panel.urls, background: directory)
            let entries = MenuPolicy.finderEntries(context: context, configuration: self.model.configuration, editors: MenuRenderer.installedEditors)
            let menu = MenuRenderer.make(entries, target: self, selector: #selector(self.menuAction(_:)), registry: self.registry)
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }
    @objc func menuAction(_ sender: NSMenuItem) { if let request = registry.request(for: sender.tag) { tasks.enqueue(request) } }
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { do { tasks.enqueue(try ActionRequest.decode(url)) } catch { dialogs.error(error) } }
    }
    func perform(_ request: ActionRequest) {
        do {
            try request.validate()
            switch request.action {
            case .settings: showSettings(); tasks.finish()
            case .copyPath, .copyShellPath, .copyFileURL, .copyName, .copyStem, .copyParent, .copyExtension, .markdownLink:
                let formats: [Action: CopyFormat] = [.copyPath: .path, .copyShellPath: .shell, .copyFileURL: .fileURL, .copyName: .name,
                                                    .copyStem: .stem, .copyParent: .parent, .copyExtension: .fileExtension, .markdownLink: .markdownLink]
                guard let format = formats[request.action] else { throw PilotError.invalid("不支持的复制格式。") }
                tasks.worker.async {
                    let result = Result { try ClipboardText.render(request.paths, as: format) }
                    DispatchQueue.main.async {
                        switch result {
                        case .success(let text): if !self.tasks.writeClipboard(text) { self.dialogs.error(PilotError.invalid("无法写入剪贴板。")) }; self.tasks.finish()
                        case .failure(let error): self.tasks.fail(error)
                        }
                    }
                }
            case .editor:
                guard let editor = request.editor,
                      let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: editor.rawValue) else {
                    throw PilotError.invalid("找不到此编辑器。请打开设置刷新菜单。")
                }
                let urls = request.paths.map { URL(fileURLWithPath: $0) }
                NSWorkspace.shared.open(urls, withApplicationAt: application, configuration: .init()) { _, error in
                    DispatchQueue.main.async { if let error { self.dialogs.error(error) }; self.tasks.finish() }
                }
            case .terminal:
                let terminal = model.configuration.terminal
                tasks.worker.async {
                    do {
                        let value = try NativeActions.terminalRequest(path: request.paths[0], terminal: terminal)
                        DispatchQueue.main.async {
                            NSWorkspace.shared.open([value.directory], withApplicationAt: value.application, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                                DispatchQueue.main.async { if let error { self.dialogs.error(error) }; self.tasks.finish() }
                            }
                        }
                    } catch { DispatchQueue.main.async { self.tasks.fail(error) } }
                }
            case .favorite:
                guard let favorite = model.configuration.favorites.first(where: { $0.id == request.favoriteID }) else { throw PilotError.invalid("这个常用目录已移除，请重新打开右键菜单。") }
                tasks.worker.async {
                    let result = Result { try Paths.directory(favorite.path) }
                    DispatchQueue.main.async {
                        switch result { case .success(let folder): if !NSWorkspace.shared.open(folder) { self.dialogs.error(PilotError.invalid("Finder 无法打开此目录。")) }; self.tasks.finish(); case .failure(let error): self.tasks.fail(error) }
                    }
                }
            case .addFavorite: model.addFavorite(request.paths[0]); state.search = ""; state.favoriteSearch = ""; state.page = .favorites; showSettings(); tasks.finish()
            case .pasteImage, .pasteText:
                let image = request.action == .pasteImage
                let snapshot = try NativeActions.clipboardData(image: image)
                if image {
                    tasks.worker.async {
                        let result = Result { try ImageConverter.clipboardPNG(snapshot) }
                        DispatchQueue.main.async {
                            switch result {
                            case .success(let png): self.create(path: request.paths[0], content: png, suffix: "png", title: "剪贴板图片存为 PNG", requireSuffix: true)
                            case .failure(let error): self.tasks.fail(error)
                            }
                        }
                    }
                } else {
                    create(path: request.paths[0], content: snapshot, suffix: "txt", title: "剪贴板文本存为 TXT")
                }
            case .createFile, .createFolder, .createCustomFile:
                var content: Data? = request.template?.contents
                var suffix = request.template.flatMap { $0.suffix.isEmpty ? nil : $0.suffix }
                var title = request.template.map { "新建 \($0.title)" } ?? "新建文件夹"
                if request.action == .createCustomFile {
                    guard let template = model.configuration.customTemplates.first(where: { $0.id == request.customTemplateID && $0.enabled }) else { throw PilotError.invalid("这个模板已移除，请重新打开右键菜单。") }
                    content = Data(template.body.utf8); suffix = template.suffix; title = "新建 \(template.name)"
                }
                let requireSuffix = request.template.map { [Template.docx, .xlsx, .pptx, .rtf].contains($0) } ?? false
                create(path: request.paths[0], content: content, suffix: suffix, title: title, requireSuffix: requireSuffix)
            case .hideItems, .showItems, .hideContents, .showContents:
                let contents = request.action == .hideContents || request.action == .showContents
                let hidden = request.action == .hideItems || request.action == .hideContents
                tasks.worker.async {
                    let result = Result { try contents ? FileOperations.immediateChildren(of: request.paths[0]) : request.paths }
                    DispatchQueue.main.async {
                        switch result {
                        case .failure(let error): self.tasks.fail(error)
                        case .success(let paths):
                            guard !paths.isEmpty else { self.tasks.fail(PilotError.invalid("没有可处理的项目。")); return }
                            let scope = contents ? "范围：\(request.paths[0]) 的直接子项，不递归。" : "范围：所选项目。"
                            self.dialogs.confirm("\(hidden ? "隐藏" : "取消隐藏") \(paths.count) 个项目？", message: scope + "\n\n" + paths.prefix(5).map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "\n") + (paths.count > 5 ? "\n以及其他 \(paths.count - 5) 项" : "") + "\n\n不删除或重命名文件，跳过符号链接与点号文件。可通过“取消隐藏当前目录中的项目”恢复。", accept: hidden ? "隐藏" : "取消隐藏") { yes in
                                guard yes else { self.tasks.finish(); return }
                                self.tasks.run(title: hidden ? "隐藏项目" : "取消隐藏", paths: paths) { path, _, _ in
                                    let result = FileOperations.setHidden([path], hidden: hidden)
                                    return ItemResult(source: path, status: result.failures.isEmpty ? .succeeded : .failed, message: result.failures.first ?? "")
                                }
                            }
                        }
                    }
                }
            case .copyTo:
                let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
                panel.prompt = "复制到这里"; panel.message = "复制 \(request.paths.count) 个项目，同名项会跳过，原件保持不变。"
                let paste = DirectoryPasteView(panel: panel)
                panel.accessoryView = paste
                panel.isAccessoryViewDisclosed = true
                NSApp.activate(ignoringOtherApps: true)
                panel.begin { response in
                    if let path = paste.pastedPath {
                        self.tasks.worker.async {
                            let result = Result { try Paths.directory(path) }
                            DispatchQueue.main.async {
                                switch result {
                                case .failure(let error): self.tasks.fail(error)
                                case .success(let destination):
                                    self.dialogs.confirm("复制 \(request.paths.count) 项到“\(destination.lastPathComponent)”？",
                                                         message: destination.path + "\n\n同名项会跳过，原件保持不变。", accept: "复制到这里") { yes in
                                        if yes { self.copy(request.paths, to: destination) }
                                        else { self.tasks.finish() }
                                    }
                                }
                            }
                        }
                    } else if response == .OK, let destination = panel.url {
                        self.copy(request.paths, to: destination)
                    } else { self.tasks.finish() }
                }
            case .copyFavorite:
                guard let folder = model.configuration.favorites.first(where: { $0.id == request.favoriteID }) else {
                    throw PilotError.invalid("这个常用目录已移除，请重新打开右键菜单。")
                }
                dialogs.confirm("复制 \(request.paths.count) 项到“\(folder.name)”？", message: folder.path + "\n\n同名项会跳过，原件保持不变。", accept: "复制") { yes in
                    if yes { self.copy(request.paths, to: URL(fileURLWithPath: folder.path, isDirectory: true)) }
                    else { self.tasks.finish() }
                }
            case .duplicate:
                dialogs.confirm("在原处创建 \(request.paths.count) 个副本？", message: "副本保存在各自的原目录，重名时自动编号。文件夹会连同内容一起复制。", accept: "创建副本") { yes in
                    guard yes else { self.tasks.finish(); return }
                    self.tasks.run(title: "创建副本", paths: request.paths) { path, _, _ in
                        ItemResult(source: path, destination: try FileOperations.duplicate(path).path, status: .succeeded)
                    }
                }
            case .fileInfo:
                tasks.run(title: "文件信息", paths: request.paths) { path, _, _ in
                    ItemResult(source: path, status: .succeeded, message: try FileOperations.details(path))
                }
            case .convertPNG, .convertJPEG, .convertHEIC, .compactJPEG, .thumbnailPNG:
                let conversions: [Action: (ImageConverter.Format, String)] = [
                    .convertPNG: (.png, "转换为 PNG"), .convertJPEG: (.jpeg, "转换为 JPEG"),
                    .convertHEIC: (.heic, "转换为 HEIC"), .compactJPEG: (.compactJPEG, "压缩 JPEG"),
                    .thumbnailPNG: (.thumbnailPNG, "生成 PNG 缩略图")
                ]
                guard let (format, title) = conversions[request.action] else { throw PilotError.invalid("不支持的转换格式。") }
                tasks.run(title: title, paths: request.paths) { path, _, _ in
                    ItemResult(source: path, destination: try ImageConverter.convert(path, to: format).path, status: .succeeded)
                }
            case .imagesPDF:
                createPDF(request.paths)
            case .sha256:
                tasks.run(title: "计算 SHA-256", paths: request.paths, hashClipboard: true) { path, token, progress in
                    let digest = try FileOperations.sha256(path, cancellation: token) { read, total in progress(total > 0 ? Double(read) / Double(total) : 1) }
                    return ItemResult(source: path, status: .succeeded, message: digest)
                }
            }
        } catch { tasks.fail(error) }
    }
}

let configArgument = CommandLine.arguments.firstIndex(of: "--config").flatMap { index -> String? in index + 1 < CommandLine.arguments.count ? CommandLine.arguments[index + 1] : nil }
let configURL = configArgument.map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/RightPilot/config.json")
let app = NSApplication.shared
let delegate = AppDelegate(configURL: configURL)
if configArgument != nil, CommandLine.arguments.contains("--light") { app.appearance = NSAppearance(named: .aqua) }
app.setActivationPolicy(.accessory); app.delegate = delegate; app.run()
