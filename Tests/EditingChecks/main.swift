import AppKit

private var passed = 0
private func check(_ name: String, _ result: Bool) {
    guard result else { print("FAIL \(name)"); exit(1) }
    passed += 1; print("PASS \(name)")
}
private func event(_ window: NSWindow, _ characters: String, _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
                     context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)!
}
private func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }

// Keep the user's clipboard and active app untouched. Exercise the same shortcut
// dispatch against an editor that directs its actions to a private pasteboard.
private let board = NSPasteboard(name: .init("RightPilot.editing.\(UUID().uuidString)"))
private func put(_ value: String) {
    board.clearContents()
    precondition(board.setString(value, forType: .string))
}
private final class PrivateEditor: NSTextView {
    override func paste(_ sender: Any?) { _ = readSelection(from: board) }
    override func copy(_ sender: Any?) { _ = writeSelection(to: board, types: writablePasteboardTypes) }
    override func cut(_ sender: Any?) { copy(sender); delete(sender) }
}
private final class PrivateEditorDelegate: NSObject, NSWindowDelegate {
    let editor = PrivateEditor(frame: .zero)
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor.isFieldEditor = true; editor.isRichText = false; editor.allowsUndo = true
        return editor
    }
}

NSApplication.shared.setActivationPolicy(.accessory)
private let filename = FormField(label: "文件名称", value: "未命名📝.txt")
private let form = FormPanel(title: "新建 TXT", message: "测试", fields: [filename])
private let window = form.panel
private let delegate = PrivateEditorDelegate()
window.delegate = delegate
form.focusFirstField(selectStem: true)
private let text = delegate.editor
check("only the filename stem is selected in UTF-16", window.firstResponder === text && text.selectedRange() == NSRange(location: 0, length: 5))
private func shortcut(_ characters: String, _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = .command) -> Bool {
    window.performKeyEquivalent(with: event(window, characters, keyCode, modifiers))
}
put("中文 ' -- 🐱")
check("Command-V pastes once without an Edit menu", shortcut("v", 9) && text.string == "中文 ' -- 🐱.txt")
check("Command-Z undoes paste", shortcut("z", 6) && text.string == filename.value)
check("Command-Shift-Z redoes paste", shortcut("Z", 6, [.command, .shift]) && text.string == "中文 ' -- 🐱.txt")
check("Command-A selects the entire filename", shortcut("a", 0) && text.selectedRange().length == (text.string as NSString).length)
check("Command-C copies selection", shortcut("c", 8) && board.string(forType: .string) == text.string)
board.clearContents()
check("Command-X cuts selection", shortcut("x", 7) && text.string.isEmpty && board.string(forType: .string) == "中文 ' -- 🐱.txt")
check("ordinary typing is left to the field editor", !shortcut("v", 9, []))
check("switching away to copy text does not hide the panel", !window.hidesOnDeactivate)

private let create = FormPanel(title: "新建 TXT", message: "测试", fields: [filename])
create.focusFirstField(selectStem: true)
private let panel = create.panel
private let editor = panel.firstResponder as! FormFieldEditor
put("\n本周 报告.TXT\r\n")
check("pasting a full filename over the stem replaces the suffix once", editor.readSelection(from: board) && editor.string == "本周 报告.TXT")
editor.setSelectedRange(NSRange(location: 0, length: 2))
put("本月.txt")
check("partial filename edits do not consume the suffix", editor.readSelection(from: board) && editor.string == "本月.txt 报告.TXT")
private var submissions = [String]()
private var closed = false
create.onSubmit = { values, done in submissions = values; done(.failure(NSError(domain: "test", code: 1))) }
create.onClose = { closed = true }
create.suggestion = { "建议 2.txt" }
editor.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0), replacementRange: editor.selectedRange())
check("Return during composition bypasses submit", editor.hasMarkedText() && !panel.performKeyEquivalent(with: event(panel, "\r", 36)) && submissions.isEmpty)
check("Escape during composition bypasses cancel", !panel.performKeyEquivalent(with: event(panel, "\u{1b}", 53)) && !closed)
editor.unmarkText()
let current = editor.string
check("Return submits visible text and a failure preserves it", panel.performKeyEquivalent(with: event(panel, "\r", 36)) && submissions == [current] && editor.string == current && !closed)
let suggestion = descendants(panel.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "使用建议名称" }!
suggestion.performClick(nil)
check("suggestion restores stem selection", editor.string == "建议 2.txt" && editor.selectedRange() == NSRange(location: 0, length: 4))
check("Escape dismisses without resubmitting", panel.performKeyEquivalent(with: event(panel, "\u{1b}", 53)) && closed && submissions == [current])

private let template = FormPanel(title: "模板", message: "测试", fields: [
    FormField(label: "名称", value: "示例"), FormField(label: "扩展名", value: "txt"), FormField(label: "正文", value: "Hello", multiline: true)
])
private let sheet = template.panel
private var saved = [String]()
template.onSubmit = { values, done in saved = values; done(.success(())) }
template.focusFirstField(selectStem: false)
put("新名称")
let titleEditor = sheet.firstResponder as! NSTextView
check("template name accepts plain text paste", titleEditor.readSelection(from: board) && titleEditor.string == "新名称")
sheet.firstResponder?.keyDown(with: event(sheet, "\t", 48))
check("Tab focuses the suffix field", (sheet.firstResponder as? NSTextView)?.string == "txt")
_ = sheet.performKeyEquivalent(with: event(sheet, "z", 6, .command))
check("undo cannot replay a title edit over the suffix", (sheet.firstResponder as? NSTextView)?.string == "txt")
sheet.firstResponder?.keyDown(with: event(sheet, "\t", 48))
private let body = sheet.firstResponder as! NSTextView
check("Tab enters the multiline editor with undo enabled", !body.isFieldEditor && body.allowsUndo)
check("Shift-Tab returns from the template body to its suffix", sheet.performKeyEquivalent(with: event(sheet, "\t", 48, .shift)) && (sheet.firstResponder as? NSTextView)?.string == "txt")
check("Tab navigates back to the body in an attached panel", sheet.performKeyEquivalent(with: event(sheet, "\t", 48)) && sheet.firstResponder === body)
body.keyDown(with: event(sheet, "\u{19}", 48, .shift))
check("direct backtab in a text view focuses the suffix without changing the body",
      (sheet.firstResponder as? NSTextView)?.string == "txt" && body.string == "Hello")
sheet.firstResponder?.keyDown(with: event(sheet, "\t", 48))
check("returning from the suffix restores the multiline editor", sheet.firstResponder === body)
body.selectAll(nil)
put("正文 📝\n第二行")
check("multiline paste after two Tabs preserves line breaks", body.readSelection(from: board) && body.string == "正文 📝\n第二行")
body.setSelectedRange(NSRange(location: (body.string as NSString).length, length: 0))
private let enter = event(sheet, "\r", 36)
if !sheet.performKeyEquivalent(with: enter) { body.keyDown(with: enter) }
check("Return inserts a newline instead of submitting", saved.isEmpty && body.string == "正文 📝\n第二行\n")
check("Command-Return submits the entire template", sheet.performKeyEquivalent(with: event(sheet, "\r", 36, .command)) && saved == ["新名称", "txt", "正文 📝\n第二行\n"])
private let attached = FormPanel(title: "新建文档", message: "测试", fields: [filename])
private var confirmed = false
attached.onSubmit = { values, done in confirmed = values == [filename.value]; done(.success(())) }
attached.focusFirstField(selectStem: true)
// Reproduce a sheet for which the system has no default key equivalent.
attached.panel.submitButton?.keyEquivalent = ""
check("Return submits when the default button lookup is unavailable",
      attached.panel.performKeyEquivalent(with: event(attached.panel, "\r", 36)) && confirmed)
private let fromFinder = FormPanel(title: "新建", message: "", fields: [
    FormField(label: "名称", value: "未命名.txt", acceptsFileNames: true)
], namePasteboard: { board })
fromFinder.focusFirstField(selectStem: true)
private let finderEditor = fromFinder.panel.firstResponder as! FormFieldEditor
private let copied = URL(fileURLWithPath: "/tmp/中文 📝.txt")
board.clearContents()
precondition(board.writeObjects([copied as NSURL]))
check("Finder URL paste takes the last component without reading a file",
      finderEditor.readSelection(from: board) && finderEditor.string == "中文 📝.txt")
check("pasting a Finder name can be undone", finderEditor.undoManager?.canUndo == true)
finderEditor.undoManager?.undo()
check("undo restores the name and its original extension", finderEditor.string == "未命名.txt")
board.clearContents()
precondition(board.writeObjects([copied as NSURL, URL(fileURLWithPath: "/tmp/2.txt") as NSURL]))
check("multiple Finder items never silently choose the first name",
      !finderEditor.readSelection(from: board) && finderEditor.string == "未命名.txt")
check("explicit paste is available on creation panels only",
      descendants(fromFinder.panel.contentView!).contains { ($0 as? NSButton)?.title == "粘贴名称" }
      && !descendants(sheet.contentView!).contains { ($0 as? NSButton)?.title == "粘贴名称" })
private let pasteButton = descendants(fromFinder.panel.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "粘贴名称" }!
pasteButton.performClick(nil)
check("explicit paste rejects ambiguous selections with feedback",
      descendants(fromFinder.panel.contentView!).contains { ($0 as? NSTextField)?.stringValue.contains("请先复制") == true })
put("粘贴 📝.txt\n")
fromFinder.focusFirstField(selectStem: true)
pasteButton.performClick(nil)
check("paste button replaces the selected stem exactly once", finderEditor.string == "粘贴 📝.txt")
let fileKey = event(fromFinder.panel, "v", 9, .command)
fromFinder.focusFirstField(selectStem: true)
let oldName = finderEditor.string
put("第一行\r\n第二行")
check("Command-V rejects multiple lines without flattening or replacing the filename",
      fromFinder.panel.performKeyEquivalent(with: fileKey) && finderEditor.string == oldName)
pasteButton.performClick(nil)
check("paste button also rejects multiple lines", finderEditor.string == oldName)
put("中文.v2.TXT\n")
check("Command-V reads a complete filename using the same pasteboard as the button",
      fromFinder.panel.performKeyEquivalent(with: fileKey) && finderEditor.string == "中文.v2.TXT")
var finishSave: ((Result<Void, Error>) -> Void)?
var submittedNames: [String] = []
fromFinder.onSubmit = { values, done in submittedNames.append(values[0]); finishSave = done }
fromFinder.suggestion = { "中文.v2 2.TXT" }
fromFinder.panel.submitButton?.performClick(nil)
let nameSuggestion = descendants(fromFinder.panel.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "使用建议名称" }!
put("不应写入")
pasteButton.performClick(nil)
fromFinder.panel.submitButton?.performClick(nil)
check("pending save locks the filename and buttons and submits only once",
      !finderEditor.isEditable && !pasteButton.isEnabled && fromFinder.panel.cancelButton?.isEnabled == false &&
      submittedNames == ["中文.v2.TXT"] && finderEditor.string == submittedNames.first)
finishSave?(.failure(NSError(domain: "test", code: 2)))
check("a failed save restores editing and exposes the suggested name",
      finderEditor.isEditable && pasteButton.isEnabled && !nameSuggestion.isHidden && finderEditor.string == "中文.v2.TXT")
board.clearContents()
pasteButton.performClick(nil)
check("invalid paste dismisses a stale collision suggestion", nameSuggestion.isHidden && finderEditor.string == "中文.v2.TXT")
fromFinder.focusFirstField(selectStem: true)
board.clearContents()
precondition(board.writeObjects([copied as NSURL]))
check("Command-V accepts a Finder file after retry and preserves one suffix",
      fromFinder.panel.performKeyEquivalent(with: fileKey) && finderEditor.string == "中文 📝.txt")
fromFinder.panel.submitButton?.performClick(nil)
finishSave?(.success(()))
check("retry submits the corrected filename", submittedNames == ["中文.v2.TXT", "中文 📝.txt"])
let pending = FormPanel(title: "模板", message: "保存", fields: [
    FormField(label: "名称", value: "示例"), FormField(label: "扩展名", value: "md"), FormField(label: "正文", value: "保存前", multiline: true)
])
pending.focusFirstField(selectStem: false)
let pendingBody = descendants(pending.panel.contentView!).compactMap { $0 as? TemplateBodyView }.first!
pending.onSubmit = { _, done in finishSave = done }
pending.panel.makeFirstResponder(pendingBody)
pending.panel.submitButton?.performClick(nil)
check("template body is locked while writing settings", !pendingBody.isEditable)
finishSave?(.failure(NSError(domain: "test", code: 3)))
check("template body can be corrected after failure", pendingBody.isEditable && pendingBody.string == "保存前")
pending.panel.cancelButton?.performClick(nil)
board.releaseGlobally()
print("Editing checks: \(passed) passed, 0 failed (AppKit in-process, private pasteboard)")
