import AppKit

struct FormField {
    var label: String
    var value: String
    var multiline = false
    var acceptsFileNames = false
}

/// Retained until dismissal; no nested modal run loops. Errors preserve every field.
final class FormPanel: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSTextViewDelegate {
    let panel: EditingPanel
    private let editor = FormFieldEditor(frame: .zero)
    private weak var pasteButton: NSButton?
    private var fields: [NSTextField] = []
    private var textViews: [Int: NSTextView] = [:]
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private let submitButton = NSButton(title: "保存", target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消", target: nil, action: nil)
    private var busy = false
    private var completed = false
    var onSubmit: (([String], @escaping (Result<Void, Error>) -> Void) -> Void)?
    var onClose: (() -> Void)?
    var suggestion: (() -> String)?
    private let suggestionButton = NSButton(title: "使用建议名称", target: nil, action: nil)

    init(title: String, message: String, fields definitions: [FormField], submit: String = "保存", namePasteboard: @escaping () -> NSPasteboard = { .general }) {
        editor.namePasteboard = namePasteboard
        panel = EditingPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: 260), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        panel.title = title; panel.isReleasedWhenClosed = false; panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        editor.isFieldEditor = true; editor.isRichText = false
        editor.onPasteError = { [weak self] message in
            self?.errorLabel.stringValue = message
            self?.suggestionButton.isHidden = true
        }
        let content = NSView(); panel.contentView = content
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24), stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24), stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24), stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)])
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 18, weight: .semibold)
        let filename = definitions.first?.acceptsFileNames == true
        let symbol = filename ? (title.contains("文件夹") ? "folder.badge.plus" : "doc.badge.plus") : (definitions.isEmpty ? "exclamationmark.circle" : "square.and.pencil")
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 20, weight: .medium)
        icon.contentTintColor = definitions.isEmpty ? .systemOrange : .controlAccentColor
        let header = NSStackView(views: [icon, heading])
        header.spacing = 9
        stack.addArrangedSubview(header)
        let description = NSTextField(wrappingLabelWithString: message); description.textColor = .secondaryLabelColor; description.font = .systemFont(ofSize: 12); stack.addArrangedSubview(description)
        description.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        description.isSelectable = true
        description.maximumNumberOfLines = filename ? 1 : 5
        description.lineBreakMode = .byTruncatingMiddle
        description.toolTip = message
        for (index, definition) in definitions.enumerated() {
            if !filename {
                let label = NSTextField(labelWithString: definition.label)
                label.font = .systemFont(ofSize: 12, weight: .medium)
                stack.addArrangedSubview(label)
            }
            let field = NSTextField(string: definition.value); fields.append(field)
            if definition.multiline {
                let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
                let text = TemplateBodyView(frame: NSRect(x: 0, y: 0, width: 480, height: 180)); text.string = definition.value
                text.isRichText = false; text.delegate = self; configureEditor(text)
                text.font = .monospacedSystemFont(ofSize: 12, weight: .regular); text.textContainerInset = NSSize(width: 8, height: 8)
                text.autoresizingMask = [.width]; text.isVerticallyResizable = true; text.textContainer?.widthTracksTextView = true
                text.setAccessibilityLabel(definition.label); textViews[index] = text; scroll.documentView = text
                stack.addArrangedSubview(scroll); scroll.heightAnchor.constraint(equalToConstant: 180).isActive = true; scroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            } else {
                field.delegate = self; field.usesSingleLineMode = true
                field.bezelStyle = .roundedBezel
                field.controlSize = filename ? .large : .regular
                field.font = .systemFont(ofSize: filename ? 15 : 13)
                field.setAccessibilityLabel(definition.label); stack.addArrangedSubview(field)
                field.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
                if filename {
                    let hint = NSTextField(wrappingLabelWithString: definition.label)
                    hint.textColor = .secondaryLabelColor
                    hint.font = .systemFont(ofSize: 12)
                    stack.addArrangedSubview(hint)
                    hint.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
                }
            }
        }
        errorLabel.textColor = .systemRed; errorLabel.font = .systemFont(ofSize: 12); errorLabel.setAccessibilityLabel("错误提示"); stack.addArrangedSubview(errorLabel)
        errorLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        suggestionButton.target = self; suggestionButton.action = #selector(useSuggestion); suggestionButton.isHidden = true; stack.addArrangedSubview(suggestionButton)
        let buttons = NSStackView(); buttons.orientation = .horizontal; buttons.spacing = 8
        if definitions.count == 1, definitions[0].acceptsFileNames {
            editor.acceptsFileNames = true
            let paste = NSButton(title: "粘贴名称", target: self, action: #selector(pasteName))
            paste.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
            paste.imagePosition = .imageLeading
            paste.toolTip = "粘贴文本或 Finder 中复制的单个项目的名称（⌘V）"
            pasteButton = paste
            buttons.addArrangedSubview(paste)
        }
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal); buttons.addArrangedSubview(spacer)
        cancelButton.target = self; cancelButton.action = #selector(cancel); cancelButton.keyEquivalent = "\u{1b}"
        submitButton.title = submit; submitButton.target = self; submitButton.action = #selector(save); submitButton.keyEquivalent = "\r"
        panel.submitButton = submitButton; panel.cancelButton = cancelButton
        panel.initialFirstResponder = textViews[0] ?? fields.first
        buttons.addArrangedSubview(cancelButton); buttons.addArrangedSubview(submitButton); stack.addArrangedSubview(buttons); buttons.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        panel.setContentSize(NSSize(width: 540, height: CGFloat(182 + definitions.count * 60 + (textViews.isEmpty ? 0 : 160))))
        panel.moveBetweenFields = { [weak self] backwards in self?.moveBetweenFields(backwards: backwards) ?? false }
    }

    private func moveBetweenFields(backwards: Bool) -> Bool {
        guard fields.count > 1, let active = panel.firstResponder as? NSTextView,
              let current = fields.indices.first(where: { fields[$0].currentEditor() === active || textViews[$0] === active }) else { return false }
        let next = current + (backwards ? -1 : 1)
        guard fields.indices.contains(next) else { return false }
        if let body = textViews[next] { return panel.makeFirstResponder(body) }
        guard panel.makeFirstResponder(fields[next]) else { return false }
        fields[next].selectText(nil)
        return true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        if selector == #selector(NSResponder.insertTab(_:)) { return moveBetweenFields(backwards: false) }
        if selector == #selector(NSResponder.insertBacktab(_:)) { return moveBetweenFields(backwards: true) }
        return false
    }
    func present(owner: NSWindow?, selectStem: Bool = false) {
        NSApp.activate(ignoringOtherApps: true)
        if let owner, owner.isVisible, !owner.isMiniaturized, owner.attachedSheet == nil {
            owner.makeKeyAndOrderFront(nil)
            owner.beginSheet(panel)
        } else { panel.center(); panel.makeKeyAndOrderFront(nil) }
        focusFirstField(selectStem: selectStem)
    }
    func focusFirstField(selectStem: Bool) {
        // A sheet can receive focus before AppKit has calculated its key loop.
        // Build it here so Tab works on the first presentation as well.
        if fields.count > 1 { panel.recalculateKeyViewLoop() }
        editor.editingFilename = selectStem
        if let text = textViews[0] {
            panel.makeFirstResponder(text)
        } else if let first = fields.first {
            panel.makeFirstResponder(first)
            if let editor = first.currentEditor() {
                let name = first.stringValue as NSString
                let length = selectStem ? (name.deletingPathExtension as NSString).length : name.length
                editor.selectedRange = NSRange(location: 0, length: length)
            }
        }
    }
    private func configureEditor(_ text: NSTextView) {
        text.allowsUndo = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
    }
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        // Keep AppKit's field-specific undo handling in multi-field forms.
        // A shared custom editor can replay title edits into the suffix field.
        guard fields.count == 1, let field = client as? NSTextField, field === fields[0] else { return nil }
        return editor
    }
    func controlTextDidBeginEditing(_ notification: Notification) {
        if let text = (notification.object as? NSTextField)?.currentEditor() as? NSTextView {
            configureEditor(text)
        }
    }
    func controlTextDidChange(_ notification: Notification) { clearFeedback() }
    func textDidChange(_ notification: Notification) { clearFeedback() }
    private func clearFeedback() {
        guard !busy else { return }
        errorLabel.stringValue = ""
        suggestionButton.isHidden = true
    }
    @objc private func pasteName() {
        guard !busy, let field = fields.first else { return }
        if panel.firstResponder !== editor { focusFirstField(selectStem: editor.editingFilename) }
        guard field.currentEditor() === editor else { return }
        editor.paste(nil)
    }
    private func setSaving(_ saving: Bool) {
        busy = saving
        for field in fields {
            field.isEditable = !saving
            field.currentEditor()?.isEditable = !saving
        }
        for text in textViews.values { text.isEditable = !saving }
        pasteButton?.isEnabled = !saving
        submitButton.isEnabled = !saving
        cancelButton.isEnabled = !saving
    }
    @objc private func save() {
        guard !busy, !completed else { return }
        let values = fields.enumerated().map { textViews[$0.offset]?.string ?? $0.element.stringValue }
        setSaving(true)
        suggestionButton.isHidden = true
        errorLabel.stringValue = "正在保存…"
        onSubmit?(values) { [weak self] result in
            guard let self else { return }
            self.setSaving(false)
            switch result {
            case .success: self.dismiss()
            case .failure(let error):
                self.errorLabel.stringValue = error.localizedDescription
                self.suggestionButton.isHidden = self.suggestion == nil
                self.panel.makeFirstResponder(self.fields.first)
            }
        }
    }
    @objc private func useSuggestion() {
        guard !busy, let name = suggestion?() else { return }
        fields.first?.stringValue = name
        errorLabel.stringValue = ""; suggestionButton.isHidden = true
        focusFirstField(selectStem: editor.editingFilename)
    }
    @objc private func cancel() { if !busy { dismiss() } }
    private func dismiss() {
        guard !completed else { return }; completed = true
        if let owner = panel.sheetParent { owner.endSheet(panel) }
        panel.orderOut(nil); panel.close(); onClose?()
        onClose = nil; onSubmit = nil
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { if !busy { dismiss() }; return false }
}

final class DialogPresenter {
    var owner: (() -> NSWindow?)?
    private var forms: [UUID: FormPanel] = [:]
    func form(_ form: FormPanel, selectStem: Bool = false, completion: (() -> Void)? = nil) {
        let id = UUID(); forms[id] = form
        form.onClose = { [weak self] in self?.forms.removeValue(forKey: id); completion?() }
        form.present(owner: owner?(), selectStem: selectStem)
    }
    func confirm(_ title: String, message: String, accept: String, completion: @escaping (Bool) -> Void) {
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = message
        alert.addButton(withTitle: accept); alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        if let window = owner?(), window.isVisible, window.attachedSheet == nil {
            alert.beginSheetModal(for: window) { completion($0 == .alertFirstButtonReturn) }
        } else {
            // A standalone alert needs its own owner to use asynchronous sheet presentation.
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 1), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.title = "RightPilot"; window.center(); window.makeKeyAndOrderFront(nil)
            alert.beginSheetModal(for: window) { response in window.close(); completion(response == .alertFirstButtonReturn) }
        }
    }
    func error(_ error: Error) {
        let form = FormPanel(title: "操作未完成", message: error.localizedDescription, fields: [], submit: "好")
        form.onSubmit = { _, done in done(.success(())) }; self.form(form)
    }
}
