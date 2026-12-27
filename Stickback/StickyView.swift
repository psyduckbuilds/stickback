import AppKit
import SwiftUI

final class StickyState: ObservableObject {
    /// Returned notes that have not been turned over yet.
    @Published var faceDown: Set<UUID> = []
    /// The note being edited, and whether that is in the All notes window or on the screen.
    @Published var editing: UUID?
    @Published var editsInWindow = false
    @Published var text = "" { didSet { onType() } }
    var original = ""
    /// How the All notes window is arranged.
    @Published var byGroup = false
    /// A note that has not been saved yet. Cancelling removes it.
    var isNew = false
    var onType: () -> Void = {}
}

/// One window of notes: a single note, or a group you swipe through.
final class NoteStack: ObservableObject {
    @Published var ids: [UUID]
    @Published var current: UUID
    @Published var movesForward = true
    let panel: FloatingPanel

    init(ids: [UUID], current: UUID, panel: FloatingPanel) {
        self.ids = ids
        self.current = current
        self.panel = panel
    }

    func step(_ change: Int) {
        guard ids.count > 1, let index = ids.firstIndex(of: current) else { return }
        movesForward = change > 0
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(calm ? nil : .easeOut(duration: 0.2)) {
            current = ids[Groups.step(from: index, by: change, count: ids.count)]
        }
    }
}

struct StackView: View {
    @ObservedObject var store: Store
    @ObservedObject var state: StickyState
    @ObservedObject var stack: NoteStack
    let act: (UUID, NoteAction) -> Void
    let onStep: (Int) -> Void

    var body: some View {
        ZStack {
            // The edge of the next note shows there is more underneath.
            if stack.ids.count > 1, let next = nextItem {
                PaperNote(next, folds: false) { Color.clear }
                    .padding(.horizontal, StickyView.margin + 7)
                    .padding(.top, StickyView.margin + 20)
                    .padding(.bottom, StickyView.margin - 6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            StickyView(store: store, state: state, stack: stack, id: stack.current, act: act, onStep: onStep)
                .id(stack.current)
                .transition(.asymmetric(
                    insertion: .move(edge: stack.movesForward ? .trailing : .leading).combined(with: .opacity),
                    removal: .opacity))
        }
    }

    private var nextItem: Item? {
        guard let index = stack.ids.firstIndex(of: stack.current) else { return nil }
        return store.item(stack.ids[Groups.step(from: index, by: 1, count: stack.ids.count)])
    }
}

/// Which note of the group this is, with buttons that do the same as a swipe.
struct StackHeader: View {
    @ObservedObject var stack: NoteStack
    let item: Item
    let onStep: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Text(item.group ?? "All notes").lineLimit(1).allowsHitTesting(false)
            Spacer(minLength: 4).allowsHitTesting(false)
            if stack.ids.count > 1 {
                arrow("chevron.left", "Previous note", -1)
                Text("\((stack.ids.firstIndex(of: item.id) ?? 0) + 1) of \(stack.ids.count)")
                    .monospacedDigit().allowsHitTesting(false)
                arrow("chevron.right", "Next note", 1)
            }
        }
        .font(.system(size: 11, weight: .bold, design: .rounded))
        .foregroundColor(Paper.theme(item).quietInk)
        .frame(height: 18)
    }

    private func arrow(_ icon: String, _ label: String, _ change: Int) -> some View {
        Button { onStep(change) } label: {
            Image(systemName: icon).frame(width: 20, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// One note on the screen. Drag it by the paper, double-click to edit, pull the corner to resize.
struct StickyView: View {
    @ObservedObject var store: Store
    @ObservedObject var state: StickyState
    @ObservedObject var stack: NoteStack
    let id: UUID
    let act: (UUID, NoteAction) -> Void
    let onStep: (Int) -> Void

    static let headerHeight: CGFloat = 28
    static let minimum = NSSize(width: 264, height: 168)
    static let margin: CGFloat = 16

    /// The window size for a note: as resized by hand, or tall enough for its words.
    static func size(for item: Item, text: String? = nil, hasHeader: Bool = false) -> NSSize {
        if let size = item.size, text == nil { return NSSize(width: size.width, height: size.height) }
        let words = text ?? item.text
        let width = CGFloat(item.size?.width ?? 264)
        let font = NoteFont.font(words)
        let clear = Paper.fold(item) - 14 - (hasHeader ? headerHeight : 0)
        var height: CGFloat = 0
        for line in Checklist.lines(words) {
            let shown = text == nil ? Links.pieces(line.text).map { $0.text }.joined() : line.text
            // While editing, every line keeps clear of the fold.
            let inset = text != nil || height < clear ? Paper.inset(item) : 0
            let room = width - margin * 2 - 32 - inset - (line.checked == nil ? 0 : 26)
            let bounds = ((shown.isEmpty ? " " : shown) as NSString).boundingRect(
                with: NSSize(width: room, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font])
            height += ceil(bounds.height) + 6
        }
        if item.snoozeCount > 0 { height += 22 }
        if NoteFooter.needsDecision(item) { height += item.countdown == nil ? 8 : 36 }
        let fitted = min(max(height + 104 + margin * 2, 216) + (hasHeader ? headerHeight : 0), 640)
        return NSSize(width: width, height: max(fitted, CGFloat(item.size?.height ?? 0)))
    }

    var body: some View {
        if let item = store.item(id) {
            let hidden = state.faceDown.contains(id)
            let isEditing = state.editing == id && !state.editsInWindow
            let theme = Paper.theme(item)
            let hasHeader = item.group != nil || stack.ids.count > 1
            PaperNote(item) {
                ZStack(alignment: .topLeading) {
                    // Under the words, which let clicks through: this is what you drag.
                    Surface(onDoubleClick: { if !isEditing { act(id, hidden ? .reveal : .edit) } },
                            onMenu: { if !hidden && !isEditing { act(id, .more) } },
                            onDrop: { if !isEditing { act(id, .append($0)) } })
                    if hidden { back(theme) }
                    VStack(alignment: .leading, spacing: 10) {
                        if hasHeader {
                            StackHeader(stack: stack, item: item, onStep: onStep)
                                .padding(.trailing, Paper.inset(item))
                        }
                        if hidden {
                            Spacer(minLength: 0)
                            Button("Turn over") { act(id, .reveal) }
                                .buttonStyle(PaperButtonStyle(theme: theme, filled: true))
                        } else if isEditing {
                            NoteEditor(state: state, theme: theme,
                                       onSave: { act(id, .save) }, onCancel: { act(id, .cancel) })
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.trailing, Paper.inset(item))
                            EditingButtons(state: state, theme: theme,
                                           onSave: { act(id, .save) }, onCancel: { act(id, .cancel) })
                        } else {
                            NoteBody(item: item, top: hasHeader ? 14 + StickyView.headerHeight : 14, act: act)
                                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                                .clipped()
                            NoteFooter(item: item, act: act)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                ZStack {
                    GripShape().stroke(theme.inkColor.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .frame(width: 8, height: 8)
                    ResizeGrip()
                }
                .frame(width: 18, height: 18)
                .help("Drag to resize")
            }
            .padding(StickyView.margin)
        }
    }

    private func back(_ theme: PaperTheme) -> some View {
        Image(systemName: "arrow.uturn.backward")
            .font(.system(size: 36, weight: .medium))
            .foregroundColor(theme.inkColor.opacity(0.4))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityLabel("A note came back")
    }
}

struct GripShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for inset in [CGFloat(0), rect.width / 2] {
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY + inset))
            path.addLine(to: CGPoint(x: rect.minX + inset, y: rect.maxY))
        }
        return path
    }
}

/// Shown while something is dragged near the menu bar icon.
struct DropTray: View {
    let onDrop: (String) -> Void

    var body: some View {
        ZStack {
            Label("Drop to make a note", systemImage: "tray.and.arrow.down")
                .font(.system(size: 14, weight: .semibold))
                .allowsHitTesting(false)
            Surface(movesWindow: false, onDrop: onDrop)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassPanel(radius: 24)
        .padding(14)
    }
}

struct UndoToast: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Button("Undo", action: onUndo).buttonStyle(PillStyle(fills: false))
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .glassPanel(radius: 25)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

final class PickerState: ObservableObject {
    @Published var date = Date()
}

struct TimePicker: View {
    @ObservedObject var state: PickerState
    let onCancel: () -> Void
    let onSet: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            DatePicker("Day", selection: $state.date, in: Date()..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
            DatePicker("Time", selection: $state.date, displayedComponents: .hourAndMinute)
                .datePickerStyle(.stepperField)
            HStack(spacing: 8) {
                Button("Cancel", action: onCancel).buttonStyle(PillStyle())
                Button("Set time", action: onSet)
                    .buttonStyle(PillStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .glassPanel(radius: 26)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Mouse handling

/// An invisible layer that moves the window, and accepts dropped text and links.
struct Surface: NSViewRepresentable {
    var movesWindow = true
    var onDoubleClick: () -> Void = {}
    var onMenu: () -> Void = {}
    let onDrop: (String) -> Void

    func makeNSView(context: Context) -> SurfaceView { SurfaceView(frame: .zero) }

    func updateNSView(_ view: SurfaceView, context: Context) {
        view.movesWindow = movesWindow
        view.onDoubleClick = onDoubleClick
        view.onMenu = onMenu
        view.onDrop = onDrop
    }
}

final class SurfaceView: NSView {
    var movesWindow = true
    var onDoubleClick: () -> Void = {}
    var onMenu: () -> Void = {}
    var onDrop: (String) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.string, .URL, .fileURL])
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick()
        } else if movesWindow {
            window?.performDrag(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) { onMenu() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let allowed = sender.draggingSourceOperationMask
        if allowed.contains(.copy) { return .copy }
        return allowed.contains(.link) ? .link : .generic
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let text = SurfaceView.text(from: sender.draggingPasteboard) else { return false }
        onDrop(text)
        return true
    }

    /// A link becomes its address, a file its name, and anything else its text.
    private static func text(from pasteboard: NSPasteboard) -> String? {
        var text: String?
        if let url = NSURL(from: pasteboard) as URL? {
            text = url.isFileURL ? url.lastPathComponent : url.absoluteString
        } else {
            text = pasteboard.string(forType: .string)
        }
        let line = (text ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return line.isEmpty ? nil : String(line.prefix(4000))
    }
}

struct ResizeGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> GripView { GripView(frame: .zero) }
    func updateNSView(_ view: GripView, context: Context) {}
}

/// Resizes the window from its bottom right corner, keeping the top left still.
final class GripView: NSView {
    private var startMouse = NSPoint.zero
    private var startFrame = NSRect.zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        startMouse = NSEvent.mouseLocation
        startFrame = window?.frame ?? .zero
    }

    override func mouseDragged(with event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        let width = min(max(startFrame.width + mouse.x - startMouse.x, StickyView.minimum.width), 800)
        let height = min(max(startFrame.height - mouse.y + startMouse.y, StickyView.minimum.height), 900)
        window?.setFrame(NSRect(x: startFrame.minX, y: startFrame.maxY - height, width: width, height: height),
                         display: true)
    }
}

// MARK: Menus

final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, enabled: Bool = true, checked: Bool = false, image: NSImage? = nil, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        isEnabled = enabled
        state = checked ? .on : .off
        self.image = image
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    @objc private func fire() { run() }
}
