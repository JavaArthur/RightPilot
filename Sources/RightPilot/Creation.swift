import AppKit

extension AppDelegate {
    func copy(_ paths: [String], to destination: URL) {
        tasks.run(title: "复制到目录", paths: paths) { path, _, _ in
            let result = FileOperations.copy([path], to: destination)
            return ItemResult(source: path, destination: result.succeeded.first ?? destination.appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent).path,
                              status: result.failures.isEmpty ? .succeeded : .failed, message: result.failures.first ?? "")
        }
    }

    func create(path: String, content: Data?, suffix: String?, title: String, requireSuffix: Bool = false) {
        let stem = content == nil ? "新建文件夹" : "未命名"
        let hint = suffix.map { requireSuffix ? "文件名将以 .\($0) 结尾" : "不填扩展名时自动补上 .\($0)" } ?? (content == nil ? "文件夹名称" : "可输入完整文件名，如 .env 或 Makefile")
        prepareName(in: path, stem: stem, suffix: suffix, title: title, label: hint) { folder, form, initialName in
            form.onSubmit = { [weak form] values, done in
                let reveal = self.model.configuration.revealCreated
                self.tasks.worker.async {
                    let created = Result { () throws -> URL in
                        let name = try FileCreator.completedName(values[0], suffix: suffix, requireSuffix: requireSuffix)
                        if let content { return try FileCreator.write(content, in: folder, name: name) }
                        return try FileCreator.create(in: folder, name: name, template: nil)
                    }
                    switch created {
                    case .success(let url):
                        DispatchQueue.main.async {
                            done(.success(()))
                            if reveal { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        }
                    case .failure(let error):
                        var suggestion = initialName
                        if let name = try? FileCreator.completedName(values[0], suffix: suffix, requireSuffix: requireSuffix) {
                            let ext = content == nil ? "" : (name as NSString).pathExtension
                            let base = ext.isEmpty ? name : (name as NSString).deletingPathExtension
                            suggestion = FileCreator.suggestedName(in: folder, stem: base, suffix: ext)
                        }
                        let alternative = suggestion
                        DispatchQueue.main.async {
                            form?.suggestion = alternative == values[0] ? nil : { alternative }
                            done(.failure(error))
                        }
                    }
                }
            }
            self.dialogs.form(form, selectStem: content != nil) { self.tasks.finish() }
        }
    }

    func createPDF(_ paths: [String]) {
        let first = URL(fileURLWithPath: paths[0])
        let stem = paths.count == 1 ? first.deletingPathExtension().lastPathComponent : "合并图片"
        let hint = "\(paths.count) 张图片按 Finder 提供的顺序排版，每页一张，保留原图。"
        prepareName(in: first.deletingLastPathComponent().path, stem: stem, suffix: "pdf", title: "图片存为 PDF", label: hint) { folder, form, _ in
            var approvedName: String?
            form.onSubmit = { [weak form] values, done in
                form?.suggestion = nil
                do {
                    let name = try FileCreator.completedName(values[0], suffix: "pdf")
                    guard (name as NSString).pathExtension.lowercased() == "pdf" else { throw PilotError.invalid("请使用 .pdf 扩展名。") }
                    self.tasks.worker.async {
                        // Preflight for an inline retry. ImagePDF still creates exclusively.
                        let alternative = FileCreator.suggestedName(in: folder, stem: (name as NSString).deletingPathExtension,
                                                                    suffix: (name as NSString).pathExtension)
                        DispatchQueue.main.async {
                            guard name == alternative else {
                                form?.suggestion = { alternative }
                                done(.failure(PilotError.invalid("“\(name)”已存在，请换一个名称。原文件没有改动。")))
                                return
                            }
                            approvedName = name
                            done(.success(()))
                        }
                    }
                } catch { done(.failure(error)) }
            }
            self.dialogs.form(form, selectStem: true) {
                guard let name = approvedName else { self.tasks.finish(); return }
                self.tasks.run(title: "图片存为 PDF · \(paths.count) 页", paths: [paths[0]]) { path, token, progress in
                    let url = try ImagePDF.combine(paths, in: folder, name: name, cancellation: token, progress: progress)
                    return ItemResult(source: path, destination: url.path, status: .succeeded, message: "已生成 \(paths.count) 页 PDF")
                }
            }
        }
    }

    private func prepareName(in path: String, stem: String, suffix: String?, title: String, label: String,
                             present: @escaping (URL, FormPanel, String) -> Void) {
        tasks.worker.async {
            let result = Result { () throws -> (URL, String) in
                let folder = try Paths.directory(path)
                return (folder, FileCreator.suggestedName(in: folder, stem: stem, suffix: suffix))
            }
            DispatchQueue.main.async {
                switch result {
                case .failure(let error): self.tasks.fail(error)
                case .success(let (folder, name)):
                    let form = FormPanel(title: title, message: "创建位置：\(folder.path)", fields: [FormField(label: label, value: name, acceptsFileNames: true)], submit: "创建")
                    present(folder, form, name)
                }
            }
        }
    }
}

// Keep the system directory picker and provide an explicit paste route even
// when its separate "Go to Folder" field does not receive the Edit shortcut.
final class DirectoryPasteView: NSStackView {
    private weak var picker: NSOpenPanel?
    private let worker: DispatchQueue
    private let pasteboard: () -> NSPasteboard
    private let button = NSButton(title: "粘贴目录路径", target: nil, action: nil)
    private let message = NSTextField(labelWithString: "支持 Finder 文件夹、绝对路径和 ~/ 路径")

    init(panel: NSOpenPanel, worker: DispatchQueue, pasteboard: @escaping () -> NSPasteboard = { .general }) {
        self.pasteboard = pasteboard
        self.picker = panel
        self.worker = worker
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 34))
        button.target = self
        button.action = #selector(pasteDirectory)
        message.font = .systemFont(ofSize: 12)
        message.textColor = .secondaryLabelColor
        message.lineBreakMode = .byTruncatingMiddle
        message.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addArrangedSubview(button)
        addArrangedSubview(message)
    }
    required init?(coder: NSCoder) { nil }

    @objc private func pasteDirectory() {
        do {
            let path = try NativeActions.directoryPath(from: pasteboard())
            button.isEnabled = false
            message.textColor = .secondaryLabelColor
            message.stringValue = "正在检查目录…"
            worker.async { [weak self] in
                let directory = try? Paths.directory(path)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.button.isEnabled = true
                    guard let directory else { self.reportError("目录不存在或无法访问。"); return }
                    self.picker?.directoryURL = directory
                    self.message.stringValue = "请确认上方目录后点击“复制到这里”。"
                }
            }
        } catch { reportError(error.localizedDescription) }
    }
    private func reportError(_ text: String) {
        message.textColor = .systemRed
        message.stringValue = text
    }
}
