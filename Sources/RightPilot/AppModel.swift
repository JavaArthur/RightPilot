import SwiftUI
import AppKit
import FinderSync
import ServiceManagement

final class AppModel: ObservableObject {
    @Published private(set) var configuration: Configuration
    @Published var problem: String?
    @Published private(set) var configurationError: String?
    @Published var extensionEnabled = false
    @Published var lastSync: Date?
    @Published var syncState = "等待同步"
    @Published var loginEnabled = false
    @Published var loginNeedsApproval = false
    @Published private(set) var loading = true
    @Published private(set) var pendingSaves = 0
    @Published var notice: String?
    @Published var unavailableFavorites: Set<UUID> = []
    @Published var terminals: Set<TerminalChoice> = []
    @Published var removedFavorite: (Favorite, Int)?
    let configURL: URL
    var onReady: (() -> Void)?
    let io = DispatchQueue(label: "cn.aichanning.RightPilot.preferences", qos: .utility)
    let directoryIO = DispatchQueue(label: "cn.aichanning.RightPilot.directories", qos: .utility)
    private var persistenceFailed = false // accessed only on io
    private var confirmed: Configuration
    private var syncRevision: UUID?
    private var syncTimeout: DispatchWorkItem?
    private var checkingFavorites = false
    var readOnly: Bool { loading || configurationError != nil }
    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.5.1" }
    var versionLabel: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return "RightPilot " + version + (build.map { " (\($0))" } ?? "")
    }

    init(configURL: URL) {
        self.configURL = configURL
        let initial = Configuration.initial(home: FileManager.default.homeDirectoryForCurrentUser)
        configuration = initial; confirmed = initial
        refreshStatus(); reload()
    }
    func reload() {
        guard pendingSaves == 0 else { return }
        loading = true
        io.async {
            let result = Result { try ConfigurationStore.read(self.configURL, fallback: Configuration.initial(home: FileManager.default.homeDirectoryForCurrentUser)) }
            self.persistenceFailed = false
            DispatchQueue.main.async {
                switch result {
                case .success(let c): self.configuration = c; self.confirmed = c; self.configurationError = nil
                case .failure(let error): self.configurationError = "无法读取配置：\(error.localizedDescription) 原文件已保留，保存已暂停。"
                }
                self.loading = false; self.broadcast(); self.checkFavorites(); self.onReady?()
            }
        }
    }
    @discardableResult func change(afterSave: ((Result<Void, Error>) -> Void)? = nil, _ body: (inout Configuration) -> Void) -> Bool {
        guard !readOnly else { afterSave?(.failure(PilotError.invalid("配置当前只读，请处理配置错误后重试。"))); return false }
        var next = configuration; body(&next)
        do { try next.validate() } catch { problem = error.localizedDescription; afterSave?(.failure(error)); return false }
        guard next != configuration else { afterSave?(.success(())); return true }
        configuration = next; pendingSaves += 1; lastSync = nil; syncState = "等待保存"
        let snapshot = next
        io.async {
            guard !self.persistenceFailed else { DispatchQueue.main.async { self.pendingSaves -= 1; afterSave?(.failure(PilotError.invalid("先前的保存失败，保存已暂停。"))) }; return }
            do {
                try ConfigurationStore.save(snapshot, to: self.configURL)
                DispatchQueue.main.async {
                    self.confirmed = snapshot; self.pendingSaves -= 1; afterSave?(.success(()))
                    if self.pendingSaves == 0 { self.broadcast(); self.checkFavorites() }
                }
            } catch {
                self.persistenceFailed = true
                DispatchQueue.main.async {
                    self.configuration = self.confirmed; self.pendingSaves -= 1; afterSave?(.failure(error))
                    self.configurationError = "保存失败：\(error.localizedDescription) 已恢复到上次保存的设置。请处理后重新读取配置。"
                }
            }
        }
        return true
    }
    func refreshStatus() {
        extensionEnabled = FIFinderSyncController.isExtensionEnabled
        loginEnabled = SMAppService.mainApp.status == .enabled
        loginNeedsApproval = SMAppService.mainApp.status == .requiresApproval
        terminals = Set(TerminalChoice.allCases.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil })
    }
    func broadcast() {
        if CommandLine.arguments.contains("--config") { syncState = "隔离配置 · 不同步到 Finder"; return }
        guard !loading, pendingSaves == 0 else { return }
        guard configurationError == nil else { lastSync = nil; syncState = "配置只读，未同步"; return }
        let revision = UUID(); syncRevision = revision; lastSync = nil; syncState = "等待同步"
        syncTimeout?.cancel()
        guard let text = try? PilotIPC.encode(confirmed, revision: revision) else { syncState = "同步异常"; return }
        DistributedNotificationCenter.default().postNotificationName(Notification.Name(PilotIPC.config), object: text, userInfo: nil, deliverImmediately: true)
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.syncRevision == revision, self.lastSync == nil else { return }
            self.syncState = "尚未收到回执，请打开 Finder 后重试"
        }
        syncTimeout = timeout; DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: timeout)
    }
    func acknowledge(_ text: String?) {
        guard let text, text == syncRevision?.uuidString else { return }
        syncTimeout?.cancel(); syncTimeout = nil; lastSync = Date(); syncState = "已同步"
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { problem = "登录启动设置失败：\(error.localizedDescription)" }
        refreshStatus()
    }
    func checkFavorites() {
        guard !checkingFavorites else { return }; checkingFavorites = true
        let favorites = configuration.favorites
        directoryIO.async {
            let missing = Set(favorites.filter { (try? Paths.directory($0.path)) == nil }.map(\.id))
            DispatchQueue.main.async {
                self.checkingFavorites = false
                if self.configuration.favorites == favorites { self.unavailableFavorites = missing }
                else { self.checkFavorites() }
            }
        }
    }
    func addFavorite(_ path: String, name: String? = nil) {
        guard !readOnly else { return }
        directoryIO.async {
            let result = Result { try Paths.directory(path) }
            DispatchQueue.main.async {
                switch result {
                case .success(let folder):
                    guard !self.configuration.favorites.contains(where: { $0.path == folder.path }) else { self.problem = "这个目录已经在常用目录中。"; return }
                    let title = name ?? (folder.lastPathComponent.isEmpty ? folder.path : folder.lastPathComponent)
                    self.change { $0.favorites.append(Favorite(name: title, path: folder.path)) }
                case .failure(let error): self.problem = error.localizedDescription
                }
            }
        }
    }
    func chooseFavorite(replacing id: UUID? = nil) {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true
        panel.prompt = id == nil ? "加入常用" : "选择目录"
        let completion: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            if let id {
                guard !self.configuration.favorites.contains(where: { $0.id != id && $0.path == url.path }) else { self.problem = "这个目录已经在常用目录中。"; return }
                self.change { c in if let i = c.favorites.firstIndex(where: { $0.id == id }) { c.favorites[i].path = url.path } }
            } else { self.addFavorite(url.path) }
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: completion) }
        else { panel.begin(completionHandler: completion) }
    }
    func moveFavorite(_ id: UUID, by offset: Int) {
        change { c in
            guard let from = c.favorites.firstIndex(where: { $0.id == id }), c.favorites.indices.contains(from + offset) else { return }
            c.favorites.swapAt(from, from + offset)
        }
    }
    func dropFavorite(_ id: UUID, before target: UUID) {
        change { c in
            guard id != target, let from = c.favorites.firstIndex(where: { $0.id == id }), let to = c.favorites.firstIndex(where: { $0.id == target }) else { return }
            let favorite = c.favorites.remove(at: from); c.favorites.insert(favorite, at: to)
        }
    }
    func removeFavorite(_ favorite: Favorite) {
        guard let index = configuration.favorites.firstIndex(where: { $0.id == favorite.id }) else { return }
        if change({ $0.favorites.removeAll { $0.id == favorite.id } }) { removedFavorite = (favorite, index) }
    }
    func undoRemoveFavorite() {
        guard let (favorite, index) = removedFavorite else { return }
        if change({ c in if !c.favorites.contains(where: { $0.id == favorite.id || $0.path == favorite.path }) { c.favorites.insert(favorite, at: min(index, c.favorites.count)) } }) { removedFavorite = nil }
    }
    func openFavorite(_ favorite: Favorite) {
        directoryIO.async {
            let result = Result { try Paths.directory(favorite.path) }
            DispatchQueue.main.async {
                switch result {
                case .success(let url): if !NSWorkspace.shared.open(url) { self.problem = "Finder 无法打开这个目录。" }
                case .failure(let error): self.problem = error.localizedDescription; self.checkFavorites()
                }
            }
        }
    }
    func revealConfiguration() { NSWorkspace.shared.activateFileViewerSelecting([configURL]) }
}
