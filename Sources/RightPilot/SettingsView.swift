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
    let chooseFiles: () -> Void
    let showTasks: () -> Void
    @FocusState private var searchFocused: Bool
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 188)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(state.search.isEmpty ? state.page.rawValue : "搜索设置").font(.system(size: 25, weight: .semibold))
                        Text(state.search.isEmpty ? state.page.subtitle : "查找操作、模板与设置选项").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.pendingSaves > 0 { ProgressView().controlSize(.small); Text("正在保存").font(.caption).foregroundStyle(.secondary) }
                }.padding(.horizontal, 26).padding(.vertical, 21)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if !state.search.isEmpty { searchResults }
                        else {
                            switch state.page { case .overview: overview; case .menu: menu; case .templates: templates; case .favorites: favorites; case .general: general }
                        }
                    }.padding(.horizontal, 26).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(state.search.isEmpty ? state.page.rawValue : "search")
                if let error = model.configurationError { banner(error, persistent: true) }
                if let problem = model.problem { banner(problem, persistent: false) }
            }.background(Color(nsColor: .windowBackgroundColor))
        }.frame(minWidth: 800, minHeight: 560)
        .onAppear { model.refreshStatus(); model.checkFavorites() }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                Image(nsImage: PilotArtwork.brand(size: 44)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("RightPilot").font(.system(size: 16, weight: .semibold))
                    Text("Finder 右键工具").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.top, 19)
            HStack(spacing: 6) {
                Button { searchFocused = true } label: {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                }.buttonStyle(.plain).keyboardShortcut("f", modifiers: .command)
                    .help("搜索设置（⌘F）").accessibilityLabel("聚焦搜索设置")
                TextField("搜索设置", text: $state.search).textFieldStyle(.plain).accessibilityLabel("搜索设置")
                    .focused($searchFocused)
                    .onSubmit { if let first = matches.first { openSearchResult(first.1) } }
                    .onExitCommand { state.search = ""; searchFocused = false }
                if state.search.isEmpty && !searchFocused {
                    Text("⌘F").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                if !state.search.isEmpty { Button { state.search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("清除搜索") }
            }.padding(8).background(Color(nsColor: .textBackgroundColor).opacity(0.7)).cornerRadius(7)
            VStack(spacing: 4) {
                ForEach(SettingsPage.allCases) { page in
                    Button { state.page = page; state.search = "" } label: {
                        HStack(spacing: 10) { Image(systemName: page.symbol).frame(width: 20); Text(page.rawValue); Spacer() }
                            .font(.system(size: 13, weight: state.page == page ? .medium : .regular))
                            .padding(.horizontal, 10).padding(.vertical, 10)
                            .foregroundStyle(state.page == page && state.search.isEmpty ? Color.white : Color.primary)
                            .background(state.page == page && state.search.isEmpty ? Color.accentColor : Color.clear).cornerRadius(7)
                    }.buttonStyle(.plain).keyboardShortcut(page.shortcut, modifiers: .command).accessibilityAddTraits(state.page == page && state.search.isEmpty ? .isSelected : [])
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
            Text("RightPilot  \(model.version)").font(.caption).foregroundStyle(.secondary).padding(.bottom, 16)
        }.padding(.horizontal, 13).background(.regularMaterial)
    }
    private var overview: some View {
        let ready = model.extensionEnabled && model.lastSync != nil && !model.readOnly
        let count = model.configuration.templates.count + model.configuration.customTemplates.filter(\.enabled).count
        return VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: ready ? "checkmark.circle.fill" : "puzzlepiece.extension.fill")
                    .font(.system(size: 31, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(ready ? Color.green : Color.accentColor)
                    .frame(width: 54, height: 54)
                    .background(.background.opacity(0.75), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(!model.extensionEnabled ? "开启 Finder 扩展" : (ready ? "Finder 菜单已就绪" : "检查菜单同步"))
                        .font(.title3.weight(.semibold))
                    HStack(spacing: 6) {
                        if ready, let date = model.lastSync {
                            Text("上次同步于 \(date.formatted(date: .omitted, time: .standard))")
                        } else {
                            Text(model.extensionEnabled ? model.syncState : "在系统设置中允许 RightPilot 扩展")
                        }
                    }.font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if model.extensionEnabled {
                    Button { model.refreshStatus(); model.broadcast() } label: {
                        Label("重新同步", systemImage: "arrow.clockwise")
                    }.disabled(model.loading || model.pendingSaves > 0)
                } else {
                    Button("打开扩展设置") { FIFinderSyncController.showExtensionManagementInterface() }
                        .buttonStyle(.borderedProminent)
                }
            }.padding(14).background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 15))
            SettingsGroup("自定义 Finder") {
                actionRow("右键菜单", detail: "已开启 \(model.configuration.enabled.count) 项功能 · 设置第一层和菜单顺序", symbol: "cursorarrow.click.2") { state.page = .menu }
                Divider()
                actionRow("新建模板", detail: "\(count) 个已选模板 · 管理文档和代码格式", symbol: "doc.badge.plus") { state.page = .templates }
                Divider()
                actionRow("常用目录", detail: "\(model.configuration.favorites.count) 个目录 · 快速打开或复制到指定位置", symbol: "folder") { state.page = .favorites }
            }
            HStack(spacing: 12) {
                Text("试用菜单").font(.callout).foregroundStyle(.secondary)
                Button(action: chooseDirectory) { Label("选择目录…", systemImage: "folder") }
                Button(action: chooseFiles) { Label("选择文件…", systemImage: "doc") }
                Spacer()
                if model.extensionEnabled {
                    Button("扩展设置…") { FIFinderSyncController.showExtensionManagementInterface() }
                        .buttonStyle(.link)
                }
            }
        }
    }
    private var menu: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 7) {
                    Image(systemName: "pin.fill").foregroundStyle(Color.accentColor)
                    Text("点图钉，放到右键第一层").font(.callout.weight(.medium))
                }
                featureGroup("新建", features: [.newFile, .newFolder, .fromClipboard])
                featureGroup("复制", features: [.copyPath, .copyName, .copyStem, .copyExtension, .copyParent, .shellPath, .fileURL, .markdownLink])
                featureGroup("快捷打开", features: [.terminal, .editor, .favorites])
                featureGroup("文件处理", features: [.copyTo, .duplicate, .fileInfo, .visibility, .imageConversion, .checksum])
                Button("恢复默认菜单…", action: controller.restoreMenu).disabled(model.readOnly)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 12) {
                Text("Finder 右键预览").font(.headline)
                Picker("场景", selection: $state.preview) { ForEach(["文件", "文件夹", "图片", "空白处"], id: \.self) { Text($0) } }.labelsHidden().pickerStyle(.segmented).accessibilityLabel("菜单预览场景")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(previewEntries.enumerated()), id: \.offset) { _, entry in MenuPreviewRow(entry: entry) }
                }.padding(4).background(Color(nsColor: .controlBackgroundColor)).cornerRadius(9).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.08)))
                Text("RightPilot 在本组最上方。整组位置由 Finder 决定，预览会随选择变化。").font(.caption).foregroundStyle(.secondary)
                Divider().padding(.vertical, 6)
                Text("第一层顺序").font(.headline)
                pinnedOrder
                Divider().padding(.vertical, 6)
                Text("子菜单顺序").font(.headline)
                Text("固定到第一层的操作不再重复显示。取消固定后回到原位。").font(.caption).foregroundStyle(.secondary)
                menuOrder
            }.frame(width: 260)
        }
    }
    @ViewBuilder private var pinnedOrder: some View {
        let order = model.configuration.pinnedFeatures
        if order.isEmpty {
            Text("尚未固定操作。点左侧图钉即可添加。").font(.caption).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(order, id: \.self) { feature in
                    HStack(spacing: 6) {
                        Text(feature.title + (model.configuration.enabled.contains(feature) ? "" : "（已关闭）"))
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 2)
                        iconButton("上移第一层的\(feature.title)", symbol: "chevron.up") { controller.movePin(feature, by: -1) }
                            .disabled(feature == order.first)
                        iconButton("下移第一层的\(feature.title)", symbol: "chevron.down") { controller.movePin(feature, by: 1) }
                            .disabled(feature == order.last)
                        iconButton("取消固定\(feature.title)", symbol: "pin.slash") { controller.togglePin(feature) }
                    }
                }
            }.disabled(model.readOnly)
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
        return MenuPolicy.finderEntries(context: context, configuration: model.configuration, editors: MenuRenderer.installedEditors)
    }
    private var templates: some View {
        VStack(alignment: .leading, spacing: 22) {
            templateControls
            if !model.configuration.customTemplates.isEmpty {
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
            ForEach([false, true], id: \.self) { developer in
                SettingsGroup(developer ? "代码与配置" : "常用文档") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 14) {
                        ForEach(Template.allCases.filter { $0.isDeveloper == developer }, id: \.self) { type in
                            Toggle(isOn: Binding(get: { model.configuration.templates.contains(type) }, set: { yes in model.change { if yes { $0.templates.insert(type) } else { $0.templates.remove(type) } } })) {
                                HStack { Text(type.title); Spacer(); Text(type.suffix.isEmpty ? "" : ".\(type.suffix)").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary) }.padding(.trailing, 8)
                            }
                        }
                    }.disabled(model.readOnly)
                }
            }
            if !model.configuration.enabled.contains(.newFile) {
                Label("“新建文件”菜单已关闭。可在右键菜单设置中启用。", systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    private var templateControls: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) { Text("自定义模板").font(.headline); Text("\(model.configuration.customTemplates.count) / 30 个 · UTF-8 文本").font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Button("导入…", action: controller.importTemplate).disabled(model.readOnly || model.configuration.customTemplates.count >= 30)
            Button { controller.editTemplate() } label: { Label("添加模板", systemImage: "plus") }.buttonStyle(.borderedProminent).disabled(model.readOnly || model.configuration.customTemplates.count >= 30)
        }
    }
    private var filteredFavorites: [Favorite] { model.configuration.favorites.filter { state.favoriteSearch.isEmpty || ($0.name + $0.path).localizedCaseInsensitiveContains(state.favoriteSearch) } }
    private var favorites: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                TextField("搜索名称或路径", text: $state.favoriteSearch).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                    .onExitCommand { state.favoriteSearch = "" }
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
            Text(state.favoriteSearch.isEmpty ? "拖动目录行调整顺序，也可使用上下移动按钮。移除仅删除菜单入口。" : "清除搜索后可调整常用目录顺序。").font(.caption).foregroundStyle(.secondary)
        }
    }
    private var canReorderFavorites: Bool { !model.readOnly && state.favoriteSearch.isEmpty }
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
            iconButton("上移 \(favorite.name)", symbol: "chevron.up") { model.moveFavorite(favorite.id, by: -1) }.disabled(!canReorderFavorites || index == 0)
            iconButton("下移 \(favorite.name)", symbol: "chevron.down") { model.moveFavorite(favorite.id, by: 1) }.disabled(!canReorderFavorites || index == model.configuration.favorites.count - 1)
        }.padding(14)
        .onDrag { NSItemProvider(object: (canReorderFavorites ? favorite.id.uuidString : "") as NSString) }
        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
            guard canReorderFavorites, let item = providers.first else { return false }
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
                statusRow("配置文件", value: model.loading ? "正在读取" : (model.readOnly ? "只读" : "正常"), good: !model.readOnly)
                Text(model.configURL.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                HStack { Button("在 Finder 中显示", action: model.revealConfiguration); Button("重新读取配置", action: model.reload).disabled(model.pendingSaves > 0 || model.loading) }
                Divider()
                HStack { VStack(alignment: .leading, spacing: 4) { Text("恢复默认菜单"); Text("保留常用目录、自定义模板及通用设置。").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button("恢复…", action: controller.restoreMenu).disabled(model.readOnly) }
            }
            SettingsGroup("关于 RightPilot") {
                HStack(spacing: 12) {
                    Image(nsImage: PilotArtwork.brand(size: 48)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.versionLabel).fontWeight(.semibold).textSelection(.enabled)
                        Text(Bundle.main.bundlePath).lineLimit(1).truncationMode(.middle)
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            .help(Bundle.main.bundlePath)
                    }
                    Spacer()
                    Button("显示当前应用") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }.help("在 Finder 中定位正在运行的 RightPilot")
                }
                Text("新建文件不覆盖原件；隐藏仅修改标记；图片转换保留原图。所有处理均在本机完成。").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    private func openSearchResult(_ page: SettingsPage) {
        searchFocused = false
        state.page = page
        state.search = ""
    }
    private var matches: [(String, SettingsPage)] {
        SettingsPage.matches(state.search, customTemplates: model.configuration.customTemplates)
    }
    private var searchResults: some View {
        let results = matches
        return VStack(alignment: .leading, spacing: 12) {
            if results.isEmpty { Text("没有匹配的设置，试试“模板”“终端”或“复制”。").foregroundStyle(.secondary) }
            ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                Button { openSearchResult(item.1) } label: { HStack { Image(systemName: item.1.symbol); Text(item.0); Spacer(); Text(item.1.rawValue).foregroundStyle(.secondary); Image(systemName: "chevron.right") }.padding(12) }.buttonStyle(.plain)
                Divider()
            }
        }
    }
    private func featureGroup(_ title: String, features: [Feature]) -> some View {
        SettingsGroup(title) {
            ForEach(features, id: \.self) { feature in
                let enabled = model.configuration.enabled.contains(feature)
                let pinned = model.configuration.pinnedFeatures.contains(feature)
                let hint = pinned ? "取消固定，放回 RightPilot" : (enabled ? "固定到右键第一层" : "请先开启此功能")
                HStack(spacing: 6) {
                    Toggle(feature.title, isOn: Binding(get: { model.configuration.enabled.contains(feature) }, set: { yes in
                        model.change { if yes { $0.enabled.insert(feature) } else { $0.enabled.remove(feature) } }
                    })).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 2)
                    Button { controller.togglePin(feature) } label: {
                        Image(systemName: pinned ? "pin.fill" : "pin")
                            .foregroundStyle(pinned ? Color.accentColor : Color.secondary)
                            .frame(width: 26, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(!enabled && !pinned)
                    .help(hint).accessibilityLabel("\(feature.title)，\(hint)")
                    .accessibilityAddTraits(pinned ? .isSelected : [])
                }
            }
        }.disabled(model.readOnly)
    }
    private func statusRow(_ title: String, value: String, good: Bool) -> some View {
        HStack { Text(title); Spacer(); Image(systemName: good ? "checkmark.circle.fill" : "clock").foregroundStyle(good ? Color.green : Color.orange); Text(value).foregroundStyle(.secondary).font(.callout) }
    }
    private func actionRow(_ title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 12) { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Color.accentColor).frame(width: 34, height: 34).background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 9)); VStack(alignment: .leading, spacing: 5) { Text(title).fontWeight(.medium); Text(detail).font(.caption).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }.padding(.vertical, 4).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    private func banner(_ text: String, persistent: Bool) -> some View {
        HStack(alignment: .top) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange); Text(text).font(.callout).textSelection(.enabled); Spacer(); if persistent { Button("重新读取", action: model.reload).disabled(model.pendingSaves > 0 || model.loading) } else { Button("关闭") { model.problem = nil } } }.padding(14).background(Color.orange.opacity(0.08))
    }
}
struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }
    var body: some View { VStack(alignment: .leading, spacing: 12) { Text(title).font(.headline); VStack(alignment: .leading, spacing: 14, content: content).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.07))) } }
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
