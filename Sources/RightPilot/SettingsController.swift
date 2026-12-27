import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum SettingsPage: String, CaseIterable, Identifiable {
    case overview = "概览", menu = "右键菜单", templates = "新建模板", favorites = "常用目录", general = "通用设置"
    var id: String { rawValue }
    static func matches(_ input: String, customTemplates: [CustomTemplate]) -> [(String, SettingsPage)] {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        var items = allCases.map { ($0.rawValue, $0) }
        items += Feature.allCases.map { ($0.title, .menu) }
        items += Template.allCases.map { ($0.title + ($0.suffix.isEmpty ? "" : " ." + $0.suffix), .templates) }
        items += customTemplates.map { ($0.name + " ." + $0.suffix, .templates) }
        items += [("右键第一层 · 固定操作 · 图钉", .menu), ("主菜单顺序 · 子菜单顺序", .menu),
                  ("图片合并 PDF · HEIC · 缩略图", .menu), ("剪贴板文本或图片存为文件", .menu),
                  ("登录启动", .general), ("默认终端", .general), ("配置恢复", .general),
                  ("同步状态", .overview), ("关于 RightPilot · 版本 · 显示当前应用", .general)]
        return items.filter { $0.0.localizedCaseInsensitiveContains(query) }
    }
    var shortcut: KeyEquivalent {
        switch self { case .overview: return "1"; case .menu: return "2"; case .templates: return "3"; case .favorites: return "4"; case .general: return "5" }
    }
    var symbol: String {
        switch self { case .overview: return "square.grid.2x2"; case .menu: return "cursorarrow.click.2"; case .templates: return "doc.badge.plus"; case .favorites: return "folder"; case .general: return "slider.horizontal.3" }
    }
    var subtitle: String {
        switch self {
        case .overview: return "在 Finder 中右键点按文件或空白处，选择 RightPilot。"
        case .menu: return "把常用操作放在手边，菜单随你的习惯调整。"
        case .templates: return "勾选右键菜单中的文件类型，或添加自己的模板。"
        case .favorites: return "从右键菜单打开目录，或直接把文件复制过去。"
        case .general: return "启动方式、默认应用与配置管理。"
        }
    }
}
final class SettingsState: ObservableObject {
    @Published var page: SettingsPage = .overview
    @Published var search = ""
    @Published var favoriteSearch = ""
    @Published var preview = "文件"
}
final class SettingsController {
    let model: AppModel
    let dialogs: DialogPresenter
    init(model: AppModel, dialogs: DialogPresenter) { self.model = model; self.dialogs = dialogs }
    func editFavorite(_ favorite: Favorite) {
        let form = FormPanel(title: "编辑目录名称", message: favorite.path, fields: [FormField(label: "菜单中的名称", value: favorite.name)])
        form.onSubmit = { [weak self] values, done in
            guard let self else { return }
            var next = self.model.configuration
            guard let i = next.favorites.firstIndex(where: { $0.id == favorite.id }) else { done(.failure(PilotError.invalid("这个目录已移除。"))); return }
            next.favorites[i].name = values[0].trimmingCharacters(in: .whitespacesAndNewlines)
            do { try next.validate(); self.model.change(afterSave: done) { $0 = next } } catch { done(.failure(error)) }
        }; dialogs.form(form)
    }
    func editTemplate(_ template: CustomTemplate? = nil, imported: Bool = false) {
        guard !model.readOnly else { return }
        if template == nil && model.configuration.customTemplates.count >= 30 { model.problem = "自定义模板已达到 30 个，请先移除不需要的模板。"; return }
        let form = FormPanel(title: imported ? "导入文本模板" : (template == nil ? "添加文本模板" : "编辑文本模板"), message: "UTF-8 文本，最多 64 KiB。正文中按回车换行，⌘回车保存。", fields: [FormField(label: "模板名称", value: template?.name ?? ""), FormField(label: "扩展名（不含点号）", value: template?.suffix ?? "txt"), FormField(label: "正文", value: template?.body ?? "", multiline: true)])
        form.onSubmit = { [weak self] values, done in
            guard let self else { return }
            let value = CustomTemplate(id: template?.id ?? UUID(), name: values[0].trimmingCharacters(in: .whitespacesAndNewlines), suffix: values[1].trimmingCharacters(in: .whitespacesAndNewlines), body: values[2], enabled: template?.enabled ?? true)
            var next = self.model.configuration
            if let i = next.customTemplates.firstIndex(where: { $0.id == value.id }) { next.customTemplates[i] = value }
            else { next.customTemplates.append(value) }
            do { try next.validate(); self.model.change(afterSave: done) { $0 = next } } catch { done(.failure(error)) }
        }; dialogs.form(form)
    }
    func importTemplate() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false; panel.prompt = "导入文本"
        panel.message = "选择 64 KiB 以内的 UTF-8 文本文件，导入后可编辑名称和正文。"
        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.model.directoryIO.async {
                let result = Result { () throws -> CustomTemplate in
                    let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                    guard values.isRegularFile == true, (values.fileSize ?? Int.max) <= 64 * 1024 else { throw PilotError.invalid("请选择 64 KiB 以内的普通文本文件。") }
                    let data = try Data(contentsOf: url)
                    guard let body = String(data: data, encoding: .utf8), !body.utf8.contains(0) else { throw PilotError.invalid("这个文件不是 UTF-8 纯文本。") }
                    return CustomTemplate(name: url.deletingPathExtension().lastPathComponent, suffix: url.pathExtension.isEmpty ? "txt" : url.pathExtension, body: body)
                }
                DispatchQueue.main.async {
                    switch result { case .success(let value): self.editTemplate(value, imported: true); case .failure(let error): self.model.problem = error.localizedDescription }
                }
            }
        }
        if let owner = dialogs.owner?() { panel.beginSheetModal(for: owner, completionHandler: completion) } else { panel.begin(completionHandler: completion) }
    }
    func deleteTemplate(_ template: CustomTemplate) {
        dialogs.confirm("移除“\(template.name)”？", message: "只移除模板，已创建的文件保持不变。", accept: "移除模板") { yes in
            if yes { self.model.change { $0.customTemplates.removeAll { $0.id == template.id } } }
        }
    }
    func moveTemplate(_ id: UUID, by offset: Int) {
        model.change { c in
            guard let i = c.customTemplates.firstIndex(where: { $0.id == id }), c.customTemplates.indices.contains(i + offset) else { return }
            c.customTemplates.swapAt(i, i + offset)
        }
    }
    func moveSection(_ section: MenuSection, by offset: Int) {
        model.change { c in
            guard let i = c.menuOrder.firstIndex(of: section), c.menuOrder.indices.contains(i + offset) else { return }
            c.menuOrder.swapAt(i, i + offset)
        }
    }
    func togglePin(_ feature: Feature) {
        model.change { c in
            if let i = c.pinnedFeatures.firstIndex(of: feature) { c.pinnedFeatures.remove(at: i) }
            else { c.pinnedFeatures.append(feature) }
        }
    }
    func movePin(_ feature: Feature, by offset: Int) {
        model.change { c in
            guard let i = c.pinnedFeatures.firstIndex(of: feature), c.pinnedFeatures.indices.contains(i + offset) else { return }
            c.pinnedFeatures.swapAt(i, i + offset)
        }
    }
    func restoreMenu() {
        dialogs.confirm("恢复默认菜单？", message: "恢复菜单顺序、内置操作与文件类型的开关，第一层仅固定“复制路径”。常用目录、自定义模板、终端和登录启动设置保持不变。", accept: "恢复默认") { yes in
            if yes { self.model.change { $0.enabled = Set(Feature.allCases); $0.templates = Set(Template.allCases); $0.menuOrder = MenuSection.allCases; $0.pinnedFeatures = Configuration().pinnedFeatures } }
        }
    }
}
