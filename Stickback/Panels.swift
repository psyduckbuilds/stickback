import AppKit
import SwiftUI

/// A floating panel that takes typing without pulling you out of the app you are in.
final class FloatingPanel: NSPanel {
    var onCancel: () -> Void = {}
    /// Sticky notes leave this off, so clicking one never takes the keyboard from your app.
    var takesKeyboard = true

    /// Two-finger swipes: 1 for the next note, -1 for the one before.
    var onSwipe: ((Int) -> Void)?
    private var swiped = CGSize.zero
    private var hasSwiped = false

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let onSwipe = onSwipe {
            if event.phase.contains(.began) {
                swiped = .zero
                hasSwiped = false
            }
            if event.phase.contains(.began) || event.phase.contains(.changed) {
                swiped.width += event.scrollingDeltaX
                swiped.height += event.scrollingDeltaY
                // One note per swipe, and only for a clearly sideways one.
                if !hasSwiped && abs(swiped.width) > 36 && abs(swiped.width) > abs(swiped.height) * 2 {
                    hasSwiped = true
                    onSwipe(swiped.width < 0 ? 1 : -1)
                }
            }
        }
        super.sendEvent(event)
    }

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false  // the glass and paper draw their own
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { takesKeyboard }

    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// Puts the cursor in the panel's text field once SwiftUI has built it.
    func focusTextField() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let content = self.contentView,
                  let field = FloatingPanel.textField(in: content) else { return }
            self.makeFirstResponder(field)
        }
    }

    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for child in view.subviews {
            if let field = textField(in: child) { return field }
        }
        return nil
    }

    func setContent<Content: View>(_ view: Content) {
        contentView = FirstClickHostingView(rootView: view)
    }
}

/// Lets buttons respond to the first click, even while another app is active.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension NSScreen {
    static var underMouse: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(mouse) } ?? main
    }
}
