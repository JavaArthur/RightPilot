import Foundation

public final class CancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    public init() {}
    public var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    public func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    public func check() throws { if isCancelled { throw OperationCancelled() } }
}
public struct OperationCancelled: Error {}
public enum ItemStatus: String { case succeeded, failed, cancelled }
public struct ItemResult: Identifiable {
    public let id = UUID()
    public var source: String
    public var destination: String?
    public var status: ItemStatus
    public var message: String
    public init(source: String, destination: String? = nil, status: ItemStatus, message: String = "") {
        self.source = source; self.destination = destination; self.status = status; self.message = message
    }
}
public struct TaskReport: Identifiable {
    public let id: UUID
    public var title: String
    public var started: Date
    public var finished: Date?
    public var items: [ItemResult]
    public var clipboardCopied = false
    public var note: String?
    public var cancelled: Bool
    public init(id: UUID = UUID(), title: String, started: Date = Date(), items: [ItemResult] = [], cancelled: Bool = false) {
        self.id = id; self.title = title; self.started = started; self.items = items; self.cancelled = cancelled
    }
    public var succeeded: Int { items.filter { $0.status == .succeeded }.count }
    public var failed: Int { items.filter { $0.status == .failed }.count }
    public var summary: String { "成功 \(succeeded) 项，失败 \(failed) 项" + (cancelled ? "，已停止" : "") }
    public var retainedTextBytes: Int { items.reduce(0) { $0 + $1.source.utf8.count + ($1.destination?.utf8.count ?? 0) + $1.message.utf8.count } }
    public var text: String {
        title + "\n" + summary + (note.map { "\n" + $0 } ?? "") + "\n\n" + items.map {
            let status = $0.status == .succeeded ? "成功" : ($0.status == .failed ? "失败" : "未完成")
            return "[\(status)] \($0.source)" + ($0.destination.map { " → " + $0 } ?? "") + ($0.message.isEmpty ? "" : "\n" + $0.message)
        }.joined(separator: "\n\n")
    }
}
