import AppKit
import SwiftUI
import Darwin

final class OperationCoordinator: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var queued = 0
    @Published private(set) var current: TaskReport?
    @Published private(set) var history: [TaskReport] = []
    @Published private(set) var completed = 0
    @Published private(set) var total = 0
    @Published private(set) var currentName = ""
    @Published private(set) var fraction: Double?
    @Published private(set) var stopping = false
    @Published private(set) var reportCopyMessage: String?
    @Published var selectedReport: UUID? {
        didSet { if oldValue != selectedReport { reportCopyMessage = nil } }
    }
    let worker = DispatchQueue(label: "cn.aichanning.RightPilot.operations", qos: .userInitiated)
    var handler: ((ActionRequest) -> Void)?
    var showError: ((Error) -> Void)?
    var onPresentation: (() -> Void)?
    var clipboardRevision: () -> Int = { NSPasteboard.general.changeCount }
    var writeClipboard: (String) -> Bool = { text in
        NSPasteboard.general.clearContents(); return NSPasteboard.general.setString(text, forType: .string)
    }
    var ready = false { didSet { pump() } }
    private var requests: [(ActionRequest, Int?)] = []
    private var seen: [UUID] = []
    private var token: CancellationToken?

    func enqueue(_ request: ActionRequest) {
        do { try request.validate() } catch { showError?(error); return }
        guard !seen.contains(request.id) else { return }
        guard requests.count < 100 else { showError?(PilotError.invalid("待处理操作过多，请稍后再试。")); return }
        seen.append(request.id); if seen.count > 512 { seen.removeFirst() }
        let readsClipboard = request.action == .pasteImage || request.action == .pasteText
        requests.append((request, readsClipboard ? clipboardRevision() : nil)); queued = requests.count; pump()
    }
    private func pump() {
        guard ready, !busy, !requests.isEmpty, let handler else { return }
        busy = true
        let (request, revision) = requests.removeFirst(); queued = requests.count
        DispatchQueue.main.async {
            if let revision, revision != self.clipboardRevision() {
                self.fail(PilotError.invalid("排队期间剪贴板内容已变化，请重新选择“剪贴板存为文件”。"))
                return
            }
            handler(request)
        }
    }
    func finish() { busy = false; pump() }
    func fail(_ error: Error) { showError?(error); finish() }
    func cancel() { token?.cancel(); stopping = true }
    func run(title: String, paths: [String], hashClipboard: Bool = false,
             action: @escaping (String, CancellationToken, @escaping (Double) -> Void) throws -> ItemResult) {
        let report = TaskReport(title: title)
        let hashRevision = hashClipboard ? clipboardRevision() : nil
        let cancellation = CancellationToken(); token = cancellation
        current = report; currentName = ""; completed = 0; total = paths.count; fraction = nil; stopping = false
        onPresentation?()
        worker.async {
            var result = report
            var lastUpdate = Date.distantPast
            for (index, path) in paths.enumerated() {
                if cancellation.isCancelled {
                    result.cancelled = true
                    result.items += paths[index...].map { ItemResult(source: $0, status: .cancelled, message: "停止后未处理") }
                    break
                }
                if Date().timeIntervalSince(lastUpdate) >= 0.1 {
                    lastUpdate = Date()
                    DispatchQueue.main.async { self.currentName = URL(fileURLWithPath: path).lastPathComponent; self.completed = index; self.fraction = nil }
                }
                let item: ItemResult = autoreleasepool {
                    do {
                        return try action(path, cancellation) { value in
                            let now = Date()
                            guard now.timeIntervalSince(lastUpdate) >= 0.1 else { return }; lastUpdate = now
                            DispatchQueue.main.async { self.fraction = value; self.completed = index; self.currentName = URL(fileURLWithPath: path).lastPathComponent }
                        }
                    } catch is OperationCancelled { return ItemResult(source: path, status: .cancelled, message: "已停止") }
                    catch { return ItemResult(source: path, status: .failed, message: error.localizedDescription) }
                }
                result.items.append(item)

            }
            malloc_zone_pressure_relief(nil, 0)
            result.cancelled = result.cancelled || cancellation.isCancelled || result.items.contains { $0.status == .cancelled }
            result.finished = Date()
            let finished = result
            DispatchQueue.main.async {
                var delivered = finished
                if hashClipboard && !finished.cancelled && finished.failed == 0 {
                    let text = finished.items.map { paths.count == 1 ? $0.message : $0.message + "  " + $0.source }.joined(separator: "\n")
                    if hashRevision != self.clipboardRevision() {
                        delivered.note = "计算期间剪贴板已变化，哈希未自动复制。可从下方结果中复制。"
                    } else if !text.isEmpty {
                        delivered.clipboardCopied = self.writeClipboard(text)
                        if !delivered.clipboardCopied { delivered.note = "无法写入剪贴板，请从结果中复制哈希。" }
                    }
                }
                self.history.insert(delivered, at: 0); self.selectedReport = delivered.id
                if self.history.count > 10 { self.history.removeLast(self.history.count - 10) }
                while self.history.count > 1 && self.history.reduce(0, { $0 + $1.retainedTextBytes }) > 8 * 1024 * 1024 { self.history.removeLast() }
                self.completed = finished.items.count; self.current = nil; self.token = nil; self.stopping = false; self.fraction = nil
                self.finish()
            }
        }
    }
    var displayedReport: TaskReport? {
        history.first(where: { $0.id == selectedReport }) ?? history.first
    }
    func copyReport() {
        guard let report = displayedReport else { return }
        reportCopyMessage = writeClipboard(report.text) ? "报告已复制" : "复制失败，请重试"
    }
}
