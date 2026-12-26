import AppKit

final class FormFieldEditor: NSTextView {
    var editingFilename = false

    override func readSelection(from board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        // AppKit may negotiate the legacy string UTI for a plain field editor.
        guard let input = board.string(forType: .string) else {
            return super.readSelection(from: board, type: type)
        }
        let value = input.trimmingCharacters(in: .newlines)
        guard !value.isEmpty else { return false }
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

final class EditingPanel: NSPanel {
    weak var submitButton: NSButton?
    weak var cancelButton: NSButton?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, let text = firstResponder as? NSTextView {
            let key = event.charactersIgnoringModifiers
            // Allow the input method to confirm or cancel marked text before
            // Return / Escape can activate the panel's default buttons.
            if text.hasMarkedText(), key == "\r" || key == "\u{3}" || key == "\u{1b}" { return false }
            let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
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
