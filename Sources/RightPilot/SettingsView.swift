import SwiftUI
import FinderSync
import UniformTypeIdentifiers
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: SettingsState
    @ObservedObject var tasks: OperationCoordinator
    let controller: SettingsController
    let chooseDirectory: () -> Void
    let showTasks: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 194)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(state.search.isEmpty ? state.page.rawValue : "搜索设置").font(.system(size: 25, weight: .semibold))
                        Text(state.search.isEmpty ? state.page.subtitle : "查找操作、模板与设置选项").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.pendingSaves > 0 { ProgressView().controlSize(.small); Text("正在保存").font(.caption).foregroundStyle(.secondary) }
                }.padding(28)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if !state.search.isEmpty { searchResults }
                        else {
                            switch state.page { case .overview: overview; case .menu: menu; case .templates: templates; case .favorites: favorites; case .general: general }
                        }
                    }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
                }
                if let error = model.configurationError { banner(error, persistent: true) }
                if let problem = model.problem { banner(problem, persistent: false) }
            }.background(Color(nsColor: .windowBackgroundColor))
        }.frame(minWidth: 800, minHeight: 560)
        .onAppear { model.refreshStatus(); model.checkFavorites() }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                Image(nsImage: PilotArtwork.brand(size: 36)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("RightPilot").font(.system(size: 16, weight: .semibold))
                    Text("Finder 效率工具").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.top, 24)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索设置", text: $state.search).textFieldStyle(.plain).accessibilityLabel("搜索设置")
                if !state.search.isEmpty { Button { state.search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("清除搜索") }
            }.padding(8).background(Color(nsColor: .textBackgroundColor).opacity(0.7)).cornerRadius(7)
            VStack(spacing: 4) {
                ForEach(SettingsPage.allCases) { page in
                    Button { state.page = page; state.search = "" } label: {
                        HStack(spacing: 10) { Image(systemName: page.symbol).frame(width: 20); Text(page.rawValue); Spacer() }
                            .font(.system(size: 13, weight: state.page == page ? .medium : .regular))
                            .padding(.horizontal, 10).padding(.vertical, 10)
                            .foregroundStyle(state.page == page ? Color.accentColor : Color.primary)
                            .background(state.page == page ? Color.accentColor.opacity(0.12) : Color.clear).cornerRadius(7)
                    }.buttonStyle(.plain).keyboardShortcut(page.shortcut, modifiers: .command).accessibilityAddTraits(state.page == page ? .isSelected : [])
                }
            }
            Spacer()
            Button(action: showTasks) {
                HStack { Image(systemName: tasks.current == nil ? "clock" : "arrow.triangle.2.circlepath"); Text(tasks.current == nil ? "最近任务" : "查看进行中的任务"); Spacer() }
            }.buttonStyle(.plain).font(.callout)
            Divider()
            HStack(spacing: 7) {
                Circle().fill(model.extensionEnabled ? Color.green : Color.orange).frame(width: 6, height: 6)
                Text(model.extensionEnabled ? "Finder 扩展已启用" : "Finder 扩展未启用").font(.caption).foregroundStyle(.secondary)
            }
            Text("版本 \(model.version)").font(.caption2).foregroundStyle(.tertiary).padding(.bottom, 16)
        }.padding(.horizontal, 16).background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }
    private var overview: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: model.extensionEnabled ? "checkmark.circle.fill" : "puzzlepiece.extension")
                    .font(.system(size: 30)).foregroundStyle(model.extensionEnabled ? Color.green : Color.accentColor)
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.extensionEnabled ? "准备就绪" : "先启用 Finder 扩展").font(.title2.weight(.semibold))
                    Text(model.extensionEnabled ? "在文件、文件夹或空白处右键，打开 RightPilot。" : "在系统设置中启用 RightPilot，然后打开一个 Finder 窗口。").foregroundStyle(.secondary)
                    HStack { Button("打开扩展设置") { FIFinderSyncController.showExtensionManagementInterface() }; Button("刷新并同步") { model.refreshStatus(); model.broadcast() } }
                }
                Spacer()
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(Color.accentColor.opacity(0.045)).cornerRadius(12)
            SettingsGroup("运行状态") {
                statusRow("Finder 扩展", value: model.extensionEnabled ? "已启用" : "未启用", good: model.extensionEnabled)
                Divider()
                statusRow("菜单设置", value: model.syncState, good: model.lastSync != nil)
                if let date = model.lastSync { Text("当前设置同步于 \(date.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary) }
                Divider()
                statusRow("配置文件", value: model.loading ? "正在读取" : (model.readOnly ? "只读 · 需要处理" : "正常"), good: !model.readOnly)
            }
            SettingsGroup("开始使用") {
                actionRow("选择目录进行操作", detail: "通过系统目录选择器打开 RightPilot 操作菜单。", symbol: "folder.badge.gearshape", action: chooseDirectory)
                Divider()
                actionRow("整理你的右键菜单", detail: "选择常用操作，并预览不同文件场景。", symbol: "cursorarrow.click.2") { state.page = .menu }
                Divider()
                actionRow("创建自己的文本模板", detail: "会议记录、项目说明、配置文件，都可从模板开始。", symbol: "doc.badge.plus") { state.page = .templates }
            }
            HStack(spacing: 8) { Image(systemName: "lock.shield"); Text("所有操作在本机完成。新建和转换始终保留已有文件。") }.font(.caption).foregroundStyle(.secondary)
        }
    }
    private var menu: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 22) {
                featureGroup("新建", features: [.newFile, .newFolder, .fromClipboard])
                featureGroup("复制", features: [.copyPath, .copyName, .copyStem, .copyExtension, .copyParent, .shellPath, .fileURL, .markdownLink])
                featureGroup("快捷打开", features: [.terminal, .editor, .favorites])
                featureGroup("文件处理", features: [.copyTo, .duplicate, .fileInfo, .visibility, .imageConversion, .checksum])
                Button("恢复默认菜单…", action: controller.restoreMenu).disabled(model.readOnly)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 12) {
                Text("菜单预览").font(.headline)
                Picker("场景", selection: $state.preview) { ForEach(["文件", "文件夹", "图片", "空白处"], id: \.self) { Text($0) } }.labelsHidden().accessibilityLabel("菜单预览场景")
                VStack(alignment: .leading, spacing: 0) {
                    HStack { Image(nsImage: PilotArtwork.brand(size: 16)); Text("RightPilot").fontWeight(.medium); Spacer() }.padding(10)
                    Divider()
                    ForEach(Array(previewEntries.enumerated()), id: \.offset) { _, entry in MenuPreviewRow(entry: entry) }
                }.padding(4).background(Color(nsColor: .controlBackgroundColor)).cornerRadius(9).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.08)))
                Text("展开分组查看子项。仅显示适用于当前选择的操作和已安装的编辑器。").font(.caption).foregroundStyle(.secondary)
                Divider().padding(.vertical, 6)
                Text("主菜单顺序").font(.headline)
                Text("顺序对所有场景生效，已关闭的操作会自动跳过。").font(.caption).foregroundStyle(.secondary)
                menuOrder
            }.frame(width: 260)
        }
    }
    private var menuOrder: some View {
        let order = model.configuration.menuOrder
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(order, id: \.self) { section in
                HStack(spacing: 6) {
                    Text(section.title).font(.callout)
                    Spacer()
                    iconButton("上移\(section.title)", symbol: "chevron.up") { controller.moveSection(section, by: -1) }
                        .disabled(section == order.first)
                    iconButton("下移\(section.title)", symbol: "chevron.down") { controller.moveSection(section, by: 1) }
                        .disabled(section == order.last)
                }
            }
        }.disabled(model.readOnly)
    }
    private var previewEntries: [MenuEntry] {
        let root = URL(fileURLWithPath: "/RightPilot 示例", isDirectory: true)
        let selected: [URL] = state.preview == "空白处" ? [] : [state.preview == "文件夹" ? root.appendingPathComponent("项目", isDirectory: true) : root.appendingPathComponent(state.preview == "图片" ? "照片.png" : "说明.md")]
        let context = MenuContext(target: root, selected: selected, background: state.preview == "空白处") { $0 == root || $0.lastPathComponent == "项目" }
        return MenuPolicy.entries(context: context, configuration: model.configuration, editors: MenuRenderer.installedEditors)
    }
    private var templates: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsGroup("内置模板") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 14) {
                    ForEach(Template.allCases, id: \.self) { type in
                        Toggle(isOn: Binding(get: { model.configuration.templates.contains(type) }, set: { yes in model.change { if yes { $0.templates.insert(type) } else { $0.templates.remove(type) } } })) {
                            VStack(alignment: .leading, spacing: 2) { Text(type.title); Text(type.suffix.isEmpty ? "任意文件名" : ".\(type.suffix)").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }.disabled(model.readOnly)
            }
            HStack {
                VStack(alignment: .leading, spacing: 4) { Text("自定义文本模板").font(.headline); Text("\(model.configuration.customTemplates.count) / 30 个 · 按列表顺序显示在新建菜单中").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("导入…", action: controller.importTemplate).disabled(model.readOnly || model.configuration.customTemplates.count >= 30)
                Button { controller.editTemplate() } label: { Label("添加模板", systemImage: "plus") }.disabled(model.readOnly || model.configuration.customTemplates.count >= 30)
            }
            if model.configuration.customTemplates.isEmpty {
                EmptyState(symbol: "doc.text", title: "把常用格式存为模板", detail: "添加一份正文，下次在 Finder 当前目录直接创建。") { controller.editTemplate() }.disabled(model.readOnly)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.configuration.customTemplates.enumerated()), id: \.element.id) { index, template in
                        HStack(spacing: 12) {
                            Toggle("启用 \(template.name)", isOn: Binding(get: { template.enabled }, set: { yes in model.change { c in if let i = c.customTemplates.firstIndex(where: { $0.id == template.id }) { c.customTemplates[i].enabled = yes } } })).labelsHidden().accessibilityLabel("启用 \(template.name)")
                            Image(systemName: "doc.text").foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 4) { Text(template.name).fontWeight(.medium); Text(".\(template.suffix) · \(template.body.utf8.count) 字节").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Button("编辑") { controller.editTemplate(template) }
                            iconButton("上移", symbol: "chevron.up") { controller.moveTemplate(template.id, by: -1) }.disabled(index == 0)
                            iconButton("下移", symbol: "chevron.down") { controller.moveTemplate(template.id, by: 1) }.disabled(index == model.configuration.customTemplates.count - 1)
                            iconButton("移除模板", symbol: "trash") { controller.deleteTemplate(template) }
                        }.padding(12)
                        if index < model.configuration.customTemplates.count - 1 { Divider() }
                    }
                }.background(Color(nsColor: .controlBackgroundColor)).cornerRadius(10).disabled(model.readOnly)
            }
            if !model.configuration.enabled.contains(.newFile) {
                Label("“新建文件”菜单已关闭。可在右键菜单设置中启用。", systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    private var filteredFavorites: [Favorite] { model.configuration.favorites.filter { state.favoriteSearch.isEmpty || ($0.name + $0.path).localizedCaseInsensitiveContains(state.favoriteSearch) } }
    private var favorites: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                TextField("搜索名称或路径", text: $state.favoriteSearch).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                Spacer(); Text("\(model.configuration.favorites.count) / 30").font(.caption).foregroundStyle(.secondary)
                Button { model.chooseFavorite() } label: { Label("添加目录", systemImage: "plus") }.disabled(model.readOnly || model.configuration.favorites.count >= 30)
            }
            if let removed = model.removedFavorite {
                HStack { Text("已移除“\(removed.0.name)”"); Spacer(); Button("撤销", action: model.undoRemoveFavorite).disabled(model.readOnly) }.font(.callout).padding(12).background(Color.accentColor.opacity(0.06)).cornerRadius(8)
            }
            if filteredFavorites.isEmpty {
                EmptyState(symbol: "folder", title: state.favoriteSearch.isEmpty ? "添加第一个常用目录" : "没有匹配的目录", detail: state.favoriteSearch.isEmpty ? "只保存入口，不移动或删除目录。" : "试试其他名称，或清除搜索。", button: state.favoriteSearch.isEmpty ? "添加目录" : "清除搜索") { if state.favoriteSearch.isEmpty { model.chooseFavorite() } else { state.favoriteSearch = "" } }
            } else {
                VStack(spacing: 0) {
                    ForEach(filteredFavorites) { favorite in
                        favoriteRow(favorite)
                        if favorite.id != filteredFavorites.last?.id { Divider().padding(.leading, 44) }
                    }
                }.background(Color(nsColor: .controlBackgroundColor)).cornerRadius(10)
            }
            Text("拖动目录行调整顺序，也可使用上下移动按钮。移除仅删除菜单入口。").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func favoriteRow(_ favorite: Favorite) -> some View {
        let index = model.configuration.favorites.firstIndex(where: { $0.id == favorite.id }) ?? 0
        return HStack(spacing: 12) {
            Image(systemName: model.unavailableFavorites.contains(favorite.id) ? "folder.badge.questionmark" : "folder.fill").font(.title2).foregroundStyle(model.unavailableFavorites.contains(favorite.id) ? Color.orange : Color.accentColor)
            VStack(alignment: .leading, spacing: 5) {
                Text(favorite.name).fontWeight(.medium)
                Text(favorite.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(favorite.path)
                if model.unavailableFavorites.contains(favorite.id) { Text("目录不可访问，请检查磁盘连接或重新选择路径。").font(.caption).foregroundStyle(.orange) }
            }
            Spacer(minLength: 4)
            iconButton("在 Finder 中打开", symbol: "arrow.up.forward.square") { model.openFavorite(favorite) }
            Menu {
                Button("编辑名称…") { controller.editFavorite(favorite) }
                Button("重新选择路径…") { model.chooseFavorite(replacing: favorite.id) }
                Divider(); Button("移出常用目录") { model.removeFavorite(favorite) }
            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize().disabled(model.readOnly).accessibilityLabel("管理 \(favorite.name)")
            iconButton("上移 \(favorite.name)", symbol: "chevron.up") { model.moveFavorite(favorite.id, by: -1) }.disabled(model.readOnly || index == 0)
            iconButton("下移 \(favorite.name)", symbol: "chevron.down") { model.moveFavorite(favorite.id, by: 1) }.disabled(model.readOnly || index == model.configuration.favorites.count - 1)
        }.padding(14)
        .onDrag { NSItemProvider(object: (model.readOnly ? "" : favorite.id.uuidString) as NSString) }
        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
            guard !model.readOnly, let item = providers.first else { return false }
            _ = item.loadObject(ofClass: NSString.self) { value, _ in
                guard let text = value as? String, let id = UUID(uuidString: text) else { return }
                DispatchQueue.main.async { model.dropFavorite(id, before: favorite.id) }
            }; return true
        }
    }
    private var general: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsGroup("启动与行为") {
                Toggle("登录后启动 RightPilot", isOn: Binding(get: { model.loginEnabled }, set: model.setLogin))
                if model.loginNeedsApproval { HStack { Text("需要在系统设置中批准登录启动。").font(.caption).foregroundStyle(.orange); Button("打开设置") { SMAppService.openSystemSettingsLoginItems() } } }
                Divider()
                Toggle("新建后在 Finder 中选中文件", isOn: Binding(get: { model.configuration.revealCreated }, set: { value in model.change { $0.revealCreated = value } })).disabled(model.readOnly)
                Divider()
                HStack {
                    Text("默认终端"); Spacer()
                    Picker("默认终端", selection: Binding(get: { model.configuration.terminal }, set: { value in model.change { $0.terminal = value } })) {
                        ForEach(TerminalChoice.allCases, id: \.self) { terminal in Text(terminal.title + (model.terminals.contains(terminal) ? "" : "（未安装）")).tag(terminal).disabled(!model.terminals.contains(terminal)) }
                    }.labelsHidden().frame(width: 190).disabled(model.readOnly)
                }
                Text("打开目录时不执行脚本。编辑器菜单会识别 VS Code、Cursor、Zed、Sublime Text、BBEdit 和文本编辑。").font(.caption).foregroundStyle(.secondary)
            }
            SettingsGroup("配置与维护") {
                Text(model.configURL.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                HStack { Button("在 Finder 中显示", action: model.revealConfiguration); Button("重新读取配置", action: model.reload).disabled(model.pendingSaves > 0 || model.loading) }
                Divider()
                HStack { VStack(alignment: .leading, spacing: 4) { Text("恢复默认菜单"); Text("保留常用目录、自定义模板及通用设置。").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button("恢复…", action: controller.restoreMenu).disabled(model.readOnly) }
            }
            SettingsGroup("关于 RightPilot") {
                HStack(spacing: 12) { Image(nsImage: PilotArtwork.brand(size: 40)); VStack(alignment: .leading, spacing: 4) { Text("RightPilot \(model.version)").fontWeight(.semibold); Text("原生 Finder 工具 · macOS 13 及以上").foregroundStyle(.secondary) } }
                Text("新建文件不覆盖原件；隐藏仅修改标记；图片转换保留原图。所有处理均在本机完成。").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    private var searchResults: some View {
        let items: [(String, SettingsPage)] = SettingsPage.allCases.map { ($0.rawValue, $0) } + Feature.allCases.map { ($0.title, .menu) } + Template.allCases.map { ($0.title + ($0.suffix.isEmpty ? "" : " ." + $0.suffix), .templates) } + model.configuration.customTemplates.map { ($0.name, .templates) } + [("主菜单顺序", .menu), ("图片合并 PDF · HEIC · 缩略图", .menu), ("剪贴板文本或图片存为文件", .menu), ("登录启动", .general), ("默认终端", .general), ("配置恢复", .general), ("同步状态", .overview)]
        let matches = items.filter { $0.0.localizedCaseInsensitiveContains(state.search) }
        return VStack(alignment: .leading, spacing: 12) {
            if matches.isEmpty { Text("没有匹配的设置，试试“模板”“终端”或“复制”。").foregroundStyle(.secondary) }
            ForEach(Array(matches.enumerated()), id: \.offset) { _, item in
                Button { state.page = item.1; state.search = "" } label: { HStack { Image(systemName: item.1.symbol); Text(item.0); Spacer(); Text(item.1.rawValue).foregroundStyle(.secondary); Image(systemName: "chevron.right") }.padding(12) }.buttonStyle(.plain)
                Divider()
            }
        }
    }
    private func featureGroup(_ title: String, features: [Feature]) -> some View {
        SettingsGroup(title) { ForEach(features, id: \.self) { feature in Toggle(feature.title, isOn: Binding(get: { model.configuration.enabled.contains(feature) }, set: { yes in model.change { if yes { $0.enabled.insert(feature) } else { $0.enabled.remove(feature) } } })).font(.callout) } }.disabled(model.readOnly)
    }
    private func statusRow(_ title: String, value: String, good: Bool) -> some View {
        HStack { Text(title); Spacer(); Image(systemName: good ? "checkmark.circle.fill" : "clock").foregroundStyle(good ? Color.green : Color.orange); Text(value).foregroundStyle(.secondary).font(.callout) }
    }
    private func actionRow(_ title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 12) { Image(systemName: symbol).font(.title3).foregroundStyle(Color.accentColor).frame(width: 26); VStack(alignment: .leading, spacing: 5) { Text(title).fontWeight(.medium); Text(detail).font(.caption).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }.padding(.vertical, 3) }.buttonStyle(.plain)
    }
    private func banner(_ text: String, persistent: Bool) -> some View {
        HStack(alignment: .top) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange); Text(text).font(.callout).textSelection(.enabled); Spacer(); if persistent { Button("重新读取", action: model.reload).disabled(model.pendingSaves > 0 || model.loading) } else { Button("关闭") { model.problem = nil } } }.padding(14).background(Color.orange.opacity(0.08))
    }
}
struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }
    var body: some View { VStack(alignment: .leading, spacing: 12) { Text(title).font(.headline); VStack(alignment: .leading, spacing: 14, content: content).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color(nsColor: .controlBackgroundColor)).cornerRadius(10) } }
}
struct EmptyState: View {
    var symbol: String; var title: String; var detail: String; var button = "添加模板"; var action: () -> Void
    var body: some View { VStack(spacing: 12) { Image(systemName: symbol).font(.system(size: 32)).foregroundStyle(.tertiary); Text(title).font(.headline); Text(detail).font(.callout).foregroundStyle(.secondary); Button(button, action: action) }.frame(maxWidth: .infinity).padding(.vertical, 38) }
}
func iconButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Image(systemName: symbol).frame(width: 16, height: 18) }.help(title).accessibilityLabel(title)
}
private struct MenuPreviewRow: View {
    let entry: MenuEntry
    var body: some View {
        Group {
            if entry.isSeparator { Divider().padding(.vertical, 4) }
            else if entry.children.isEmpty { label.padding(.vertical, 5).padding(.horizontal, 6) }
            else { DisclosureGroup { ForEach(Array(entry.children.enumerated()), id: \.offset) { _, child in MenuPreviewRow(entry: child) } } label: { label }.padding(.vertical, 4).padding(.horizontal, 6) }
        }.opacity(entry.enabled ? 1 : 0.45).accessibilityLabel(entry.title + (entry.enabled ? "" : "，当前场景不可用"))
    }
    private var label: some View { HStack(spacing: 8) { Image(nsImage: PilotArtwork.menu(entry.icon)); Text(entry.title).font(.system(size: 12)); Spacer(minLength: 0) } }
}

private extension MenuSection {
    var title: String {
        switch self {
        case .newFile: return "新建文件"
        case .newFolder: return "新建文件夹"
        case .clipboard: return "剪贴板存为文件"
        case .copyPath: return "复制路径"
        case .moreCopies: return "更多复制"
        case .terminal: return "在终端打开"
        case .editor: return "用编辑器打开"
        case .favorites: return "常用目录"
        case .tools: return "文件操作"
        case .images: return "图片转换"
        }
    }
}
