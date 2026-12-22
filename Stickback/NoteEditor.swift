import AppKit
import SwiftUI

/// Edits a note's words right on the paper. Return saves, Esc cancels.
struct NoteEditor: NSViewRepresentable {
    @ObservedObject var state: StickyState
    let theme: PaperTheme
    let onSave: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> EditorScrollView {
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        editor.isRichText = false
        editor.font = NoteFont.font(state.text)
        editor.textColor = theme.ink
        editor.insertionPointColor = theme.ink
        editor.drawsBackground = false
        editor.allowsUndo = true
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = true
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        // The selection color should suit the paper, not the rest of the Mac.
        if let name = theme.appearance { editor.appearance = NSAppearance(named: name) }
        let spacing = NSMutableParagraphStyle()
        spacing.paragraphSpacing = 5
        editor.defaultParagraphStyle = spacing
        editor.typingAttributes = [.font: NoteFont.font(state.text), .foregroundColor: theme.ink, .paragraphStyle: spacing]
        editor.setAccessibilityLabel("Note")
        editor.string = state.text
        editor.textStorage?.addAttribute(.paragraphStyle, value: spacing,
                                         range: NSRange(location: 0, length: (state.text as NSString).length))
        editor.delegate = context.coordinator

        let scroll = EditorScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ view: EditorScrollView, context: Context) {
        context.coordinator.state = state
        context.coordinator.onSave = onSave
        context.coordinator.onCancel = onCancel
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var state: StickyState?
        var onSave: () -> Void = {}
        var onCancel: () -> Void = {}

        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            // Leave half-typed Japanese, Chinese or Korean alone.
            if !editor.hasMarkedText() {
                let boxed = Checklist.normalize(editor.string)
                if boxed != editor.string {
                    let shorter = (editor.string as NSString).length - (boxed as NSString).length
                    set(boxed, caret: editor.selectedRange().location - shorter, in: editor)
                    return
                }
            }
            let font = NoteFont.font(editor.string)
            if editor.font != font { editor.font = font }
            state?.text = editor.string
        }

        private func set(_ text: String, caret: Int, in editor: NSTextView) {
            let all = NSRange(location: 0, length: (editor.string as NSString).length)
            guard editor.shouldChangeText(in: all, replacementString: text) else { return }
            editor.textStorage?.replaceCharacters(
                in: all, with: NSAttributedString(string: text, attributes: editor.typingAttributes))
            editor.setSelectedRange(NSRange(location: min(max(caret, 0), (text as NSString).length), length: 0))
            editor.didChangeText()
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) {
                // Shift-Return is always a plain new line.
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    return true
                }
                switch Checklist.pressReturn(in: textView.string, caret: textView.selectedRange().location) {
                case .save: onSave()
                case .replace(let text, let caret): set(text, caret: caret, in: textView)
                }
                return true
            }
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                onCancel()
                return true
            }
            return false
        }
    }
}

final class EditorScrollView: NSScrollView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let editor = self.documentView as? NSTextView else { return }
            self.window?.makeFirstResponder(editor)
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        }
    }
}

/// Shown in place of a note's buttons while its words are being edited.
struct EditingButtons: View {
    @ObservedObject var state: StickyState
    let theme: PaperTheme
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(hint)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(theme.quietInk)
                .lineLimit(1)
                .frame(height: 20)
            HStack(spacing: 6) {
                Button("Save", action: onSave).buttonStyle(PaperButtonStyle(theme: theme, filled: true))
                Button("Cancel", action: onCancel).buttonStyle(PaperButtonStyle(theme: theme))
            }
        }
    }

    private var hint: String {
        if state.text != state.original {
            if let timer = Countdown.read(state.text) { return "Starts a \(TimerRow.clock(timer.seconds)) timer" }
            if let date = When.parse(state.text, now: Date()).date { return "Back \(date.returnLabel)" }
        }
        if Checklist.lines(state.text).contains(where: { $0.checked != nil }) { return "Return adds an item, twice saves" }
        return "Return saves, Shift-Return adds a line"
    }
}
