import SwiftUI
import AppKit

struct TasksView: View {
    @ObservedObject var tasks: OperationCoordinator
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) { Text("任务与结果").font(.title2.weight(.semibold)); Text("保留本次运行最近 10 个任务").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if tasks.queued > 0 { Text("\(tasks.queued) 项排队中").foregroundStyle(.secondary) }
            }.padding(22)
            Divider()
            if let current = tasks.current {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text(current.title).font(.headline); Spacer(); Text("\(tasks.completed) / \(tasks.total)").monospacedDigit() }
                    if let fraction = tasks.fraction { ProgressView(value: (Double(tasks.completed) + fraction) / Double(max(1, tasks.total))) }
                    else { ProgressView(value: Double(tasks.completed), total: Double(max(1, tasks.total))) }
                    Text(tasks.currentName.isEmpty ? "准备处理…" : tasks.currentName).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    HStack { Text(tasks.stopping ? "正在停止，等待当前文件处理返回；已完成的结果会保留。" : (current.title.contains("SHA-256") ? "停止后会等待当前读取返回。" : "停止会等待当前项目完成。" )).font(.caption).foregroundStyle(.secondary); Spacer(); Button(tasks.stopping ? "正在停止…" : "停止任务") { tasks.cancel() }.disabled(tasks.stopping) }
                }.padding(22)
                Divider()
            }
            if !tasks.history.isEmpty {
                HStack {
                    Picker("已完成任务", selection: $tasks.selectedReport) {
                        ForEach(tasks.history) { report in Text(report.title + " · " + report.started.formatted(date: .omitted, time: .standard)).tag(Optional(report.id)) }
                    }.labelsHidden().accessibilityLabel("已完成任务")
                    Spacer()
                    if let message = tasks.reportCopyMessage { Text(message).font(.caption).foregroundStyle(.secondary) }
                    Button("复制报告", action: tasks.copyReport)
                }.padding(.horizontal, 22).padding(.vertical, 14)
                if let report = tasks.displayedReport {
                    HStack {
                        Image(systemName: report.cancelled ? "stop.circle" : (report.failed > 0 ? "exclamationmark.circle" : "checkmark.circle.fill")).foregroundStyle(report.failed > 0 ? Color.orange : (report.cancelled ? Color.secondary : Color.green))
                        Text(report.summary).fontWeight(.medium)
                        Spacer()
                        if report.clipboardCopied { Text("哈希已自动复制").font(.caption).foregroundStyle(.secondary) }
                    }.padding(.horizontal, 22).padding(.bottom, 10)
                    if let note = report.note { Text(note).foregroundStyle(.orange).padding(.horizontal, 22) }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(report.items) { item in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: item.status == .succeeded ? "checkmark.circle" : (item.status == .failed ? "exclamationmark.triangle" : "minus.circle"))
                                        .foregroundStyle(item.status == .succeeded ? Color.green : (item.status == .failed ? Color.orange : Color.secondary)).padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(URL(fileURLWithPath: item.source).lastPathComponent).fontWeight(.medium)
                                        Text(item.destination ?? item.source).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                        if !item.message.isEmpty { Text(item.message).font(.system(size: 11, design: report.title.contains("SHA-256") ? .monospaced : .default)).foregroundStyle(.secondary).textSelection(.enabled) }
                                    }
                                    Spacer(minLength: 8)
                                    if item.status == .succeeded { iconButton("在 Finder 中显示", symbol: "arrow.up.forward.square") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.destination ?? item.source)]) } }
                                }.padding(.vertical, 12)
                                Divider()
                            }
                        }.padding(.horizontal, 22)
                    }
                }
            } else if tasks.current == nil {
                VStack(spacing: 12) { Image(systemName: "checklist").font(.system(size: 36)).foregroundStyle(.tertiary); Text("还没有任务记录").font(.headline); Text("复制文件、转换图片或计算 SHA-256 后，可在这里查看结果。").foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(24)
            } else { Spacer() }
        }.frame(minWidth: 560, minHeight: 380)
    }
}
