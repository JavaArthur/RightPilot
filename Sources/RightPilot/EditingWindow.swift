import AppKit

final class FormFieldEditor: NSTextView {
    var editingFilename = false
    var acceptsFileNames = false
    var namePasteboard: () -> NSPasteboard = { .general }
    var onPasteError: ((String) -> Void)?

    override func paste(_ sender: Any?) {
        guard acceptsFileNames else { super.paste(sender); return }
        guard isEditable else { return }
        let board = namePasteboard()
        guard board.pasteboardItems?.count == 1, readSelection(from: board) else {
            onPasteError?("请先复制单行名称或在 Finder 中复制一个项目。")
            return
        }
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        acceptsFileNames ? [.fileURL] + super.readablePasteboardTypes : super.readablePasteboardTypes
    }

    override func readSelection(from board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let value: String
        if acceptsFileNames, board.availableType(from: [.fileURL]) != nil {
            // Finder publishes both the file URL and a display string. Use just
            // the name, never a full path or the contents of the file.
            guard board.pasteboardItems?.count == 1,
                  let raw = board.string(forType: .fileURL), let url = URL(string: raw),
                  url.isFileURL, url.lastPathComponent != "/" else { return false }
            value = url.lastPathComponent
        } else if let input = board.string(forType: .string) {
            value = input.trimmingCharacters(in: .newlines)
        } else {
            return super.readSelection(from: board, type: type)
        }
        // A single-line NSTextField silently flattens pasted line breaks into spaces.
        guard !value.isEmpty, !acceptsFileNames || value.rangeOfCharacter(from: .newlines) == nil else { return false }
        var range = selectedRange()
        let name = string as NSString
        // Only replace the unselected suffix when pasting a complete filename
        // over the entire stem. Partial selections remain normal text edits.
        if editingFilename, !name.pathExtension.isEmpty,
           range == NSRange(location: 0, length: (name.deletingPathExtension as NSString).length),
           (value as NSString).pathExtension.caseInsensitiveCompare(name.pathExtension) == .orderedSame {
            range.length = name.length
        }
        insertText(value, replacementRange: range)
        return true
    }
}

// Finder can launch the accessory app with just a panel. Dispatch directly to
// that window's field editor when the main Edit menu isn't handling events.
private extension NSWindow {
    func handleTextShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, let text = firstResponder as? NSTextView,
              text.isSelectable, !text.hasMarkedText() else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option, .function])
        switch (modifiers, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "a"): text.selectAll(nil)
        case (.command, "c"): text.copy(nil)
        case (.command, "x") where text.isEditable: text.cut(nil)
        case (.command, "v") where text.isEditable: text.paste(nil)
        case (.command, "z") where text.isEditable && text.undoManager?.canUndo == true:
            text.undoManager?.undo()
        case ([.command, .shift], "z") where text.isEditable && text.undoManager?.canRedo == true:
            text.undoManager?.redo()
        default: return false
        }
        return true
    }
}

final class EditingWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleTextShortcut(event) || super.performKeyEquivalent(with: event)
    }
}

// AppKit may route a backtab straight to the multiline text view instead
// of consulting the window's key equivalents. Plain Tab still indents text.
final class TemplateBodyView: NSTextView {
    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if event.keyCode == 48, flags == .shift, !hasMarkedText(),
           (window as? EditingPanel)?.moveBetweenFields?(true) == true { return }
        super.keyDown(with: event)
    }
}

final class EditingPanel: NSPanel {
    var moveBetweenFields: ((Bool) -> Bool)?
    weak var submitButton: NSButton?
    weak var cancelButton: NSButton?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, let text = firstResponder as? NSTextView {
            let key = event.charactersIgnoringModifiers
            // Allow the input method to confirm or cancel marked text before
            // Return / Escape can activate the panel's default buttons.
            if text.hasMarkedText(), key == "\r" || key == "\u{3}" || key == "\u{1b}" { return false }
            let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
            if event.keyCode == 48, !text.hasMarkedText(), flags.isEmpty || flags == .shift,
               moveBetweenFields?(flags == .shift) == true { return true }
            if key == "\u{1b}", flags.isEmpty, let cancelButton {
                cancelButton.performClick(nil)
                return true
            }
            if key == "\r" || key == "\u{3}" {
                // Attached sheets do not always resolve the default button via
                // AppKit's key-equivalent lookup. Never submit multiline Return.
                if (flags == .command || (text.isFieldEditor && flags.isEmpty)), let submitButton {
                    submitButton.performClick(nil)
                    return true
                }
                return false
            }
        }
        return handleTextShortcut(event) || super.performKeyEquivalent(with: event)
    }
}
