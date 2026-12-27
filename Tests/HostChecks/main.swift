import AppKit
import SwiftUI

var passed = 0; var failed = 0
func check(_ name: String, _ body: () throws -> Bool) {
    do { if try body() { passed += 1; print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") } }
    catch { failed += 1; print("FAIL \(name): \(error)") }
}
@discardableResult func wait(_ condition: () -> Bool, seconds: TimeInterval = 8) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    return condition()
}
let root = FileManager.default.temporaryDirectory.appendingPathComponent("RightPilot-host-" + UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

check("queue waits for config readiness and de-duplicates requests") {
    let coordinator = OperationCoordinator(); var calls = 0
    coordinator.handler = { _ in calls += 1; coordinator.finish() }
    let request = ActionRequest(action: .settings)
    coordinator.enqueue(request); coordinator.enqueue(request)
    guard calls == 0, coordinator.queued == 1 else { return false }
    coordinator.ready = true
    return wait { calls == 1 && !coordinator.busy } && coordinator.queued == 0
}
check("batch cancellation preserves completed items and advances queued operation") {
    let coordinator = OperationCoordinator(); let gate = DispatchSemaphore(value: 0)
    let started = DispatchSemaphore(value: 0); var dispatched = 0
    coordinator.handler = { _ in
        dispatched += 1
        if dispatched == 1 {
            coordinator.run(title: "copy", paths: ["/a", "/b", "/c"]) { path, _, _ in
                started.signal(); _ = gate.wait(timeout: .now() + 3)
                return ItemResult(source: path, destination: path + ".copy", status: .succeeded)
            }
        } else { coordinator.finish() }
    }
    coordinator.ready = true
    coordinator.enqueue(ActionRequest(action: .settings)); coordinator.enqueue(ActionRequest(action: .settings))
    guard wait({ coordinator.current != nil }), started.wait(timeout: .now() + 3) == .success else { return false }
    coordinator.cancel(); gate.signal()
    guard wait({ !coordinator.busy && dispatched == 2 }), let result = coordinator.history.first else { return false }
    return result.cancelled && result.succeeded == 1 && result.items.filter { $0.status == .cancelled }.count == 2
}
check("partial failures remain structured and bounded history evicts old records") {
    let coordinator = OperationCoordinator(); coordinator.ready = true
    coordinator.handler = { _ in coordinator.run(title: "batch", paths: ["/ok", "/bad"]) { path, _, _ in
        if path == "/bad" { throw PilotError.invalid("denied") }
        return ItemResult(source: path, status: .succeeded)
    } }
    for _ in 0..<12 { coordinator.enqueue(ActionRequest(action: .settings)) }
    guard wait({ !coordinator.busy && coordinator.queued == 0 }) else { return false }
    return coordinator.history.count == 10 && coordinator.history.allSatisfy { $0.succeeded == 1 && $0.failed == 1 && $0.items.last?.message == "denied" }
}
check("configuration serial saves retain rapid independent changes") {
    let url = root.appendingPathComponent("serial.json"); let model = AppModel(configURL: url)
    guard wait({ !model.loading }) else { return false }
    model.change { $0.enabled.remove(.terminal) }; model.change { $0.enabled.remove(.copyPath) }; model.change { $0.revealCreated = false }
    guard wait({ model.pendingSaves == 0 }) else { return false }
    let stored = try ConfigurationStore.read(url, fallback: Configuration())
    return !stored.enabled.contains(.terminal) && !stored.enabled.contains(.copyPath) && !stored.revealCreated && stored == model.configuration
}
check("save failure keeps corrupted file and rolls UI back to confirmed settings") {
    let url = root.appendingPathComponent("failed-save.json"); try ConfigurationStore.save(Configuration(), to: url)
    let model = AppModel(configURL: url); guard wait({ !model.loading }) else { return false }
    let bytes = Data("externally broken".utf8); try bytes.write(to: url)
    var completionFailed = false
    model.change(afterSave: { if case .failure = $0 { completionFailed = true } }) { $0.revealCreated = false }
    guard wait({ model.pendingSaves == 0 }) else { return false }
    return try model.readOnly && completionFailed && model.configuration.revealCreated && Data(contentsOf: url) == bytes
}
check("favorite remove and undo retain ordering and identity") {
    let model = AppModel(configURL: root.appendingPathComponent("undo.json")); guard wait({ !model.loading }) else { return false }
    let original = model.configuration.favorites
    model.removeFavorite(original[1]); model.undoRemoveFavorite()
    return wait({ model.pendingSaves == 0 }) && model.configuration.favorites == original
}
check("template edit save callback reports persisted data") {
    let url = root.appendingPathComponent("template.json"); let model = AppModel(configURL: url); guard wait({ !model.loading }) else { return false }
    var saved = false
    model.change(afterSave: { if case .success = $0 { saved = true } }) { $0.customTemplates = [CustomTemplate(name: "note", suffix: "md", body: "# Note")] }
    guard wait({ saved }) else { return false }
    return try ConfigurationStore.read(url, fallback: Configuration()).customTemplates.first?.body == "# Note"
}
check("cancelled checksum never changes clipboard") {
    let coordinator = OperationCoordinator(); coordinator.ready = true; var writes = 0
    coordinator.writeClipboard = { _ in writes += 1; return true }
    coordinator.handler = { _ in coordinator.run(title: "SHA-256", paths: ["/a", "/b"], hashClipboard: true) { path, token, _ in
        token.cancel(); throw OperationCancelled()
    } }
    coordinator.enqueue(ActionRequest(action: .settings))
    return wait({ !coordinator.busy }) && writes == 0 && coordinator.history.first?.cancelled == true
}
check("checksum clipboard failures are visible in result") {
    let coordinator = OperationCoordinator(); coordinator.ready = true
    coordinator.writeClipboard = { _ in false }
    coordinator.handler = { _ in coordinator.run(title: "SHA-256", paths: ["/a"], hashClipboard: true) { path, _, _ in ItemResult(source: path, status: .succeeded, message: "digest") } }
    coordinator.enqueue(ActionRequest(action: .settings))
    guard wait({ !coordinator.busy }), let report = coordinator.history.first else { return false }
    return !report.clipboardCopied && report.note != nil && report.succeeded == 1
}
check("queued clipboard action cannot save a newer clipboard item") {
    let coordinator = OperationCoordinator()
    var revision = 1, errors = 0
    var handled: [Action] = []
    coordinator.clipboardRevision = { revision }
    coordinator.handler = { request in handled.append(request.action); coordinator.finish() }
    coordinator.showError = { _ in errors += 1 }
    coordinator.enqueue(ActionRequest(action: .pasteText, paths: [root.path]))
    revision += 1
    coordinator.enqueue(ActionRequest(action: .pasteImage, paths: [root.path]))
    coordinator.ready = true
    return wait { !coordinator.busy } && errors == 1 && handled == [.pasteImage]
}
check("hash completion does not replace a subsequent user copy") {
    let coordinator = OperationCoordinator()
    var revision = 1, writes = 0
    coordinator.clipboardRevision = { revision }
    coordinator.writeClipboard = { _ in writes += 1; return true }
    coordinator.handler = { _ in
        coordinator.run(title: "SHA-256", paths: ["/a"], hashClipboard: true) { path, _, _ in
            ItemResult(source: path, status: .succeeded, message: "digest")
        }
        revision += 1
    }
    coordinator.ready = true
    coordinator.enqueue(ActionRequest(action: .settings))
    return wait { !coordinator.busy } && coordinator.history.first?.note != nil && writes == 0
}
check("report copying uses the selected result and clears feedback when switching reports") {
    let coordinator = OperationCoordinator()
    var text = ""
    coordinator.writeClipboard = { text = $0; return true }
    coordinator.ready = true
    coordinator.handler = { _ in coordinator.run(title: "任务", paths: ["/test"]) { path, _, _ in
        ItemResult(source: path, status: .succeeded)
    } }
    for _ in 0..<2 { coordinator.enqueue(ActionRequest(action: .settings)) }
    guard wait({ coordinator.history.count == 2 }) else { return false }
    coordinator.copyReport()
    guard coordinator.reportCopyMessage == "报告已复制", text == coordinator.history[0].text else { return false }
    coordinator.selectedReport = coordinator.history[1].id
    guard coordinator.reportCopyMessage == nil else { return false }
    coordinator.writeClipboard = { _ in false }
    coordinator.copyReport()
    return coordinator.reportCopyMessage?.contains("失败") == true
}
check("settings search finds app version and running location") {
    ["版本", " 显示当前应用 ", "rightpilot"].allSatisfy { SettingsPage.matches($0, customTemplates: []).first?.1 == .general }
}
check("settings search handles empty text, custom suffixes and pin controls") {
    let templates = [CustomTemplate(name: "示例", suffix: "report", body: "private body")]
    return SettingsPage.matches("  ", customTemplates: templates).isEmpty
        && SettingsPage.matches("private body", customTemplates: templates).isEmpty
        && SettingsPage.matches(".REPORT", customTemplates: templates).first?.1 == .templates
        && SettingsPage.matches("图钉", customTemplates: templates).first?.1 == .menu
}
try FileManager.default.removeItem(at: root)
print("Host checks: \(passed) passed, \(failed) failed (no Finder UI assertions)")
exit(failed == 0 ? 0 : 1)
