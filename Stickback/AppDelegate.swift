import AppKit
import SwiftUI

@main
struct Main {
    @MainActor static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let store = Store()
    private let preferences = Preferences()
    private let draft = Draft()
    private let stickyState = StickyState()
    private let pickerState = PickerState()
    private let hotKey = HotKey()

    private let capturePanel = FloatingPanel(size: NSSize(width: 608, height: 160))
    private let pickerPanel = FloatingPanel(size: NSSize(width: 340, height: 420))
    private let toastPanel = FloatingPanel(size: NSSize(width: 400, height: 76))
    private let trayPanel = FloatingPanel(size: NSSize(width: 280, height: 112))
    /// Keyed by note, group, or "all" when every note shares one stack.
    private var stacks: [String: NoteStack] = [:]
    /// Notes on the screen because they came back, not because they are pinned.
    private var shown: Set<UUID> = []
    private var moved: Set<String> = []
    private var resized: Set<String> = []
    private var isPlacing = false
    private var isBatching = false

    private var isChoosingTime = false
    private var onPicked: ((Date?) -> Void)?
    private var undoable: [Item] = []
    private var undoableShown: Set<UUID> = []
    private var dragCount = 0

    private var statusItem: NSStatusItem?
    private var itemsWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var timer: Timer?
    private var countdownTimer: Timer?
    private var monitors: [Any] = []
    private var shortcutFailed = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.uturn.backward.circle",
                                     accessibilityDescription: "Stickback")
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        capturePanel.delegate = self
        capturePanel.onCancel = { [weak self] in self?.cancelCapture() }
        pickerPanel.onCancel = { [weak self] in self?.finishPicking(nil) }
        toastPanel.takesKeyboard = false
        trayPanel.takesKeyboard = false
        trayPanel.setContent(DropTray { [weak self] text in self?.addDropped(text) })

        hotKey.action = { [weak self] in self?.toggleCapture() }
        shortcutFailed = !hotKey.register(preferences.shortcut)
        watchDrags()

        store.onChange = { [weak self] in self?.refresh() }
        stickyState.onType = { [weak self] in self?.growWhileTyping() }
        shown = Set(Rules.due(store.data.items, now: Date()).map { $0.id })
        refresh()

        timer = Timer.scheduledTimer(timeInterval: 20, target: self, selector: #selector(tick),
                                     userInfo: nil, repeats: true)
        tick()
    }

    private func returnDate() -> Date {
        preferences.schedule.nextReturn(from: Date())
    }

    // MARK: Capture and editing

    @objc private func toggleCapture() {
        if capturePanel.isVisible {
            capturePanel.orderOut(nil)
        } else {
            openCapture()
        }
    }

    private func openCapture() {
        capturePanel.setContent(CaptureView(
            draft: draft,
            preferences: preferences,
            returnDate: { [weak self] in self?.returnDate() ?? Date() },
            onTime: { [weak self] in self?.chooseDraftTime() },
            onSave: { [weak self] in self?.saveCapture() },
            onCancel: { [weak self] in self?.cancelCapture() }))
        if let area = NSScreen.underMouse?.visibleFrame {
            capturePanel.setFrameOrigin(NSPoint(x: area.midX - capturePanel.frame.width / 2,
                                                y: area.minY + area.height * 0.7))
        }
        focusCapture()
    }

    private func focusCapture() {
        capturePanel.makeKeyAndOrderFront(nil)
        capturePanel.focusTextField()
    }

    private func chooseDraftTime() {
        isChoosingTime = true
        popUp(timeItems(current: draft.date ?? returnDate(), nextReview: { [weak self] in
            self?.draft.date = self?.returnDate()
        }, pick: { [weak self] in self?.draft.date = $0 }, then: { [weak self] in
            self?.isChoosingTime = false
            self?.focusCapture()
        }))
        if !pickerPanel.isVisible {
            isChoosingTime = false
            focusCapture()
        }
    }

    private func saveCapture() {
        let typed = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        if let timer = Countdown.read(typed) {
            var item = newItem(timer.text)
            item.startTimer(timer.seconds, now: Date())
            shown.insert(item.id)
            store.add(item)
            reveal(item.id)
        } else {
            let parsed = draft.date == nil ? When.parse(typed, now: Date()) : (text: typed, date: draft.date)
            let list = Checklist.fromCapture(parsed.text)
            var item = newItem(list?.text ?? Checklist.normalize(parsed.text))
            if let date = parsed.date { item.dueAt = date }
            if list?.needsItems == true {
                shown.insert(item.id)
                store.add(item)
                draft.clear()
                capturePanel.orderOut(nil)
                beginEdit(item, inWindow: false)
                stickyState.isNew = true
                return
            }
            store.add(item)
            reveal(item.id)
        }
        draft.clear()
        capturePanel.orderOut(nil)
    }

    private func newItem(_ text: String) -> Item {
        var item = Item(text: text, createdAt: Date(), dueAt: returnDate())
        item.pinned = preferences.pinsNewNotes
        item.colorIndex = Paper.yellow
        item.pattern = Pattern.plain.rawValue
        return item
    }

    private func cancelCapture() {
        draft.clear()
        capturePanel.orderOut(nil)
    }

    /// Clicking elsewhere hides the line but keeps what was typed.
    func windowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === capturePanel {
            if !isChoosingTime { capturePanel.orderOut(nil) }
        } else if let id = stickyState.editing, stack(showing: id)?.panel === window {
            saveEdit()
        }
    }

    // MARK: Sticky notes

    @objc private func tick() {
        let now = Date()
        if Rules.shouldPrompt(store.data.items, now: now, lastPromptedAt: store.data.lastPromptedAt,
                              schedule: preferences.schedule) {
            let arrivals = Rules.due(store.data.items, now: now).filter { !shown.contains($0.id) }
            shown.formUnion(arrivals.map { $0.id })
            if preferences.arrivesFaceDown {
                stickyState.faceDown.formUnion(arrivals.filter { !$0.isPinned }.map { $0.id })
            }
            store.recordReturn(of: arrivals.count)
            refresh()
            if let first = arrivals.first { reveal(first.id) }
        }
        refresh()
    }

    /// Makes several changes, then redraws once.
    private func batch(_ work: () -> Void) {
        isBatching = true
        work()
        isBatching = false
        refresh()
    }

    /// Turns a stack to this note.
    private func reveal(_ id: UUID) {
        guard let (key, stack) = stacks.first(where: { $0.value.ids.contains(id) }) else { return }
        if stack.current != id && stickyState.editing != stack.current { stack.current = id }
        fit(key)
        stack.panel.orderFrontRegardless()
    }

    private func refresh() {
        if isBatching { return }
        let due = Rules.due(store.data.items, now: Date()).count
        statusItem?.button?.title = due == 0 ? "" : " \(due)"

        let wanted = store.open.filter { $0.isPinned || shown.contains($0.id) }
        updateCountdownTimer()

        let layout = stackLayout(wanted)
        for (key, stack) in stacks where layout[key] == nil {
            stacks[key] = nil
            stack.panel.orderOut(nil)
            // Its own button may still be running, so let go of it a moment later.
            // Emptying the window also breaks the loop between it and the stack.
            DispatchQueue.main.async { stack.panel.contentView = nil }
        }
        for (key, items) in layout.sorted(by: { $0.key < $1.key }) {
            if let stack = stacks[key] {
                update(stack, with: items)
                fit(key)
            } else if let first = items.first(where: { wanted.contains($0) }) {
                open(key, items: items, first: first)
            }
        }
    }

    /// Which notes share a window. A group shows all its notes as soon as one of them is on the screen.
    private func stackLayout(_ wanted: [Item]) -> [String: [Item]] {
        if preferences.stacksNotes { return wanted.isEmpty ? [:] : ["all": wanted.sorted { $0.createdAt < $1.createdAt }] }
        var layout: [String: [Item]] = [:]
        for item in wanted {
            if let group = item.group {
                layout["group:" + group] = store.open.filter { $0.group == group }.sorted { $0.createdAt < $1.createdAt }
            } else {
                layout[item.id.uuidString] = [item]
            }
        }
        return layout
    }

    private func update(_ stack: NoteStack, with items: [Item]) {
        let ids = items.map { $0.id }
        guard ids != stack.ids else { return }
        if !ids.contains(stack.current) {
            // The next note takes the place of the one that left.
            let index = min(stack.ids.firstIndex(of: stack.current) ?? 0, ids.count - 1)
            stack.current = ids[index]
        }
        stack.ids = ids
    }

    private func open(_ key: String, items: [Item], first: Item) {
        let size = StickyView.size(for: first, hasHeader: first.group != nil || items.count > 1)
        let panel = FloatingPanel(size: size)
        let stack = NoteStack(ids: items.map { $0.id }, current: first.id, panel: panel)
        panel.takesKeyboard = false
        panel.level = .floating
        panel.delegate = self
        panel.onSwipe = { [weak self] change in self?.swipe(key, change) }
        panel.setContent(StackView(store: store, state: stickyState, stack: stack,
                                   act: { [weak self] id, action in self?.perform(action, on: id) },
                                   onStep: { [weak self] change in self?.swipe(key, change) }))
        isPlacing = true
        panel.setFrameOrigin(origin(for: first, size: size))
        isPlacing = false
        stacks[key] = stack
        panel.orderFrontRegardless()
    }

    private func stack(showing id: UUID) -> NoteStack? {
        stacks.values.first { $0.current == id }
    }

    private func swipe(_ key: String, _ change: Int) {
        guard let stack = stacks[key], stickyState.editing != stack.current else { return }
        stack.step(change)
        fit(key)
    }

    /// Where the note was left, or the first free spot down the right side of the screen.
    private func origin(for item: Item, size: NSSize) -> NSPoint {
        if let place = item.place {
            let frame = NSRect(origin: NSPoint(x: place.x, y: place.y), size: size)
            let center = NSPoint(x: frame.midX, y: frame.midY)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(center) }) { return frame.origin }
        }
        guard let area = NSScreen.underMouse?.visibleFrame else { return .zero }
        let rows = max(1, Int(area.height / size.height))
        let columns = max(1, Int(area.width / size.width))
        for column in 0..<columns {
            for row in 0..<rows {
                let spot = NSRect(origin: NSPoint(x: area.maxX - size.width * CGFloat(column + 1),
                                                  y: area.maxY - size.height * CGFloat(row + 1)), size: size)
                let taken = stacks.values.contains { $0.panel.frame.insetBy(dx: 20, dy: 20).intersects(spot) }
                if !taken { return spot.origin }
            }
        }
        return NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
    }

    func windowDidMove(_ notification: Notification) {
        guard let key = movedKey(notification) else { return }
        moved.insert(key)
        savePlacesSoon()
    }

    func windowDidResize(_ notification: Notification) {
        guard let key = movedKey(notification) else { return }
        moved.insert(key)
        resized.insert(key)
        savePlacesSoon()
    }

    /// Nil when the app moved the window itself.
    private func movedKey(_ notification: Notification) -> String? {
        guard !isPlacing, let window = notification.object as? NSWindow else { return nil }
        return stacks.first { $0.value.panel === window }?.key
    }

    private func savePlacesSoon() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(savePlaces), object: nil)
        perform(#selector(savePlaces), with: nil, afterDelay: 0.3)
    }

    @objc private func savePlaces() {
        // Still being dragged.
        if NSEvent.pressedMouseButtons & 1 == 1 { return savePlacesSoon() }
        let keys = moved, sizes = resized
        for key in keys {
            guard let stack = stacks[key] else { continue }
            if !sizes.contains(key), let target = stackUnder(key) {
                moved.remove(key)
                merge(stack, into: target)
                continue
            }
            let frame = stack.panel.frame
            for id in stack.ids {
                store.update(id) {
                    $0.place = Place(x: Double(frame.minX), y: Double(frame.minY))
                    if sizes.contains(key) {
                        $0.size = NoteSize(width: Double(frame.width), height: Double(frame.height))
                    }
                }
            }
        }
        moved = []
        resized = []
        refresh()
    }

    /// Resizes a window to the note it shows, keeping its top left corner still.
    private func fit(_ key: String, text: String? = nil) {
        guard !moved.contains(key), let stack = stacks[key], let item = store.item(stack.current) else { return }
        if text == nil && stickyState.editing == item.id && !stickyState.editsInWindow { return }
        let size = StickyView.size(for: item, text: text, hasHeader: item.group != nil || stack.ids.count > 1)
        let old = stack.panel.frame
        guard abs(size.width - old.width) > 0.5 || abs(size.height - old.height) > 0.5 else { return }
        isPlacing = true
        stack.panel.setFrame(NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height),
                             display: true)
        isPlacing = false
    }

    // MARK: Groups

    /// The note this one was dropped on, when their centers nearly meet.
    private func stackUnder(_ key: String) -> NoteStack? {
        guard !preferences.stacksNotes, let frame = stacks[key]?.panel.frame else { return nil }
        return stacks.first { other, stack in
            let target = stack.panel.frame
            return other != key && abs(target.midX - frame.midX) < 60 && abs(target.midY - frame.midY) < 60
        }?.value
    }

    private func merge(_ stack: NoteStack, into target: NoteStack) {
        saveEdit()
        let members = (target.ids + stack.ids).compactMap { store.item($0) }
        guard let host = store.item(target.current) else { return }
        let name = host.group ?? Groups.freeName(store.data.items)
        let frame = target.panel.frame
        remember(members)
        batch {
            for item in members {
                store.update(item.id) {
                    $0.group = name
                    $0.place = Place(x: Double(frame.minX), y: Double(frame.minY))
                    $0.size = host.size
                }
            }
        }
        if let dropped = stack.ids.first { reveal(dropped) }
        showToast("Grouped as \(name)", over: frame)
    }

    private func setGroup(_ name: String?, on item: Item) {
        remember([item])
        let isOnScreen = stack(showing: item.id) != nil
        if isOnScreen { shown.insert(item.id) }
        store.update(item.id) {
            $0.group = name
            // Leaving a group puts the note in a free spot.
            $0.place = nil
        }
    }

    private func askForGroupName(_ title: String, initial: String, _ completion: (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = initial
        field.setAccessibilityLabel("Group name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.window.level = .statusBar
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runModal()
        // Hand the keyboard back to the app you were in.
        if previous != NSRunningApplication.current { previous?.activate(options: []) }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if answer == .alertFirstButtonReturn && !name.isEmpty { completion(name) }
    }

    private func groupItems(for item: Item) -> [NSMenuItem] {
        var items: [NSMenuItem] = Groups.names(store.data.items).map { name in
            ActionItem(name, checked: item.group == name) { [weak self] in self?.setGroup(name, on: item) }
        }
        if !items.isEmpty { items.append(.separator()) }
        items.append(ActionItem("New group…") { [weak self] in
            guard let self = self else { return }
            self.askForGroupName("New group", initial: Groups.freeName(self.store.data.items)) { self.setGroup($0, on: item) }
        })
        if let group = item.group {
            items.append(ActionItem("Rename “\(group)”…") { [weak self] in
                self?.askForGroupName("Rename group", initial: group) { name in
                    guard let self = self else { return }
                    let members = self.store.data.items.filter { $0.group == group }
                    self.batch { for member in members { self.store.update(member.id) { $0.group = name } } }
                }
            })
            items.append(ActionItem("Take out of the group") { [weak self] in self?.setGroup(nil, on: item) })
        }
        return items
    }

    @objc private func toggleStacking() {
        saveEdit()
        preferences.stacksNotes.toggle()
        refresh()
    }

    private func growWhileTyping() {
        guard let id = stickyState.editing, !stickyState.editsInWindow, let item = store.item(id) else { return }
        if let key = stacks.first(where: { $0.value.current == item.id })?.key { fit(key, text: stickyState.text) }
    }

    private func putAway(_ id: UUID) {
        // A group leaves together, except for its pinned notes.
        let isGrouped = store.item(id)?.group != nil && !preferences.stacksNotes
        let ids = isGrouped ? stack(showing: id)?.ids ?? [id] : [id]
        shown.subtract(ids)
        stickyState.faceDown.subtract(ids)
        refresh()
    }

    private func perform(_ action: NoteAction, on id: UUID, inWindow: Bool = false) {
        guard let item = store.item(id) else { return }
        switch action {
        case .done: decide(item, "Done") { $0.close(as: .done, at: Date()) }
        case .drop: decide(item, "Let go") { $0.close(as: .dropped, at: Date()) }
        case .later: reschedule(item, to: returnDate())
        case .time: popUp(timeItems(for: item))
        case .doNow:
            store.recordDecision()
            remember([item])
            startTimer(10 * 60, on: id)
        case .pin:
            // An unpinned note leaves the screen, unless it is waiting for a decision.
            if item.isPinned && item.dueAt > Date() { shown.remove(id) } else { shown.insert(id) }
            store.update(id) { $0.pinned = !item.isPinned }
        case .more: popUp(moreItems(for: item, inWindow: inWindow))
        case .edit: beginEdit(item, inWindow: inWindow)
        case .save: saveEdit()
        case .cancel: cancelEdit()
        case .reveal: stickyState.faceDown.remove(id)
        case .append(let text): store.update(id) { $0.text = Checklist.append(Checklist.normalize(text), to: $0.text) }
        case .tick(let line): store.update(id) { $0.text = Checklist.toggle($0.text, line: line) }
        case .open(let url): NSWorkspace.shared.open(url)
        case .toggleTimer:
            let date = returnDate()
            store.update(id) {
                if $0.countdown?.endsAt == nil { $0.resumeTimer(now: Date()) } else { $0.pauseTimer(now: Date(), returnsAt: date) }
            }
        case .extendTimer: startTimer(5 * 60, on: id)
        case .stopTimer:
            let date = returnDate()
            shown.insert(id)
            store.update(id) { $0.stopTimer(returnsAt: date) }
        }
    }

    private func decide(_ item: Item, _ message: String, _ change: (inout Item) -> Void) {
        let spot = stack(showing: item.id)?.panel.frame
        if item.dueAt <= Date() { store.recordDecision() }
        remember([item])
        shown.remove(item.id)
        store.update(item.id, change)
        if let spot = spot { showToast(message, over: spot) }
    }

    private func remember(_ items: [Item]) {
        undoable = items
        undoableShown = shown.intersection(items.map { $0.id })
    }

    private func reschedule(_ item: Item, to date: Date) {
        var moved = item
        moved.move(to: date, now: Date())
        let label = moved.snoozeCount > item.snoozeCount ? Paper.putOffLabel(moved.snoozeCount) : nil
        decide(item, (label.map { $0 + ", back " } ?? "Back ") + date.returnLabel) { $0.move(to: date, now: Date()) }
    }

    // MARK: Editing on the note

    private func beginEdit(_ item: Item, inWindow: Bool) {
        saveEdit()
        if !inWindow { reveal(item.id) }
        stickyState.original = item.text
        stickyState.text = item.text
        stickyState.editsInWindow = inWindow
        stickyState.editing = item.id
        if !inWindow, let panel = stack(showing: item.id)?.panel {
            panel.takesKeyboard = true
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func saveEdit() {
        guard let id = stickyState.editing else { return }
        let changed = stickyState.text != stickyState.original
        let isNew = stickyState.isNew
        let text = Checklist.clean(stickyState.text)
        endEdit()
        if text.isEmpty {
            if isNew { store.remove(id) } else { refresh() }
            return
        }
        guard changed || isNew else { return refresh() }
        if let timer = Countdown.read(text) {
            setText(timer.text, on: id)
            startTimer(timer.seconds, on: id)
            return
        }
        let parsed = When.parse(text, now: Date())
        setText(parsed.text, on: id)
        if let date = parsed.date, let item = store.item(id) { reschedule(item, to: date) }
    }

    /// A note resized by hand still grows if the new words need more room.
    private func setText(_ text: String, on id: UUID) {
        store.update(id) {
            $0.text = text
            if $0.size != nil { let height = Double(StickyView.size(for: $0, text: text).height); $0.size?.height = height }
        }
    }

    private func endEdit() {
        guard let id = stickyState.editing else { return }
        stickyState.editing = nil
        stickyState.isNew = false
        guard let panel = stack(showing: id)?.panel else { return }
        let hadKeyboard = panel.isKeyWindow
        panel.takesKeyboard = false
        if hadKeyboard {
            // Leaving the screen for an instant hands the keyboard back to the app you were in.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private func cancelEdit() {
        let unsaved = stickyState.isNew ? stickyState.editing : nil
        endEdit()
        if let id = unsaved { store.remove(id) } else { refresh() }
    }

    // MARK: Timers

    private func startTimer(_ seconds: Double, on id: UUID) {
        shown.insert(id)
        store.update(id) { $0.startTimer(seconds, now: Date()) }
    }

    /// Only ticks while a timer is running.
    private func updateCountdownTimer() {
        let isRunning = store.open.contains { $0.countdown?.endsAt != nil }
        if isRunning && countdownTimer == nil {
            countdownTimer = Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(checkCountdowns),
                                                  userInfo: nil, repeats: true)
        } else if !isRunning {
            countdownTimer?.invalidate()
            countdownTimer = nil
        }
    }

    @objc private func checkCountdowns() {
        let now = Date()
        for item in store.open {
            guard let end = item.countdown?.endsAt, end <= now else { continue }
            shown.insert(item.id)
            store.update(item.id) {
                $0.countdown?.endsAt = nil
                $0.countdown?.left = 0
                $0.countdown?.rang = true
            }
            reveal(item.id)
            NSSound(named: "Glass")?.play()
        }
    }

    // MARK: Undo

    private func showToast(_ message: String, over spot: NSRect) {
        toastPanel.setContent(UndoToast(message: message) { [weak self] in self?.undo() })
        toastPanel.setFrameOrigin(NSPoint(x: spot.midX - toastPanel.frame.width / 2,
                                          y: spot.midY - toastPanel.frame.height / 2))
        toastPanel.orderFrontRegardless()
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideToast), object: nil)
        perform(#selector(hideToast), with: nil, afterDelay: 5)
    }

    @objc private func hideToast() { toastPanel.orderOut(nil) }

    @objc private func undo() {
        hideToast()
        let items = undoable
        undoable = []
        for item in items {
            if undoableShown.contains(item.id) { shown.insert(item.id) } else { shown.remove(item.id) }
        }
        batch { for item in items { store.update(item.id) { $0 = item } } }
    }

    // MARK: Menus on notes

    private func popUp(_ items: [NSMenuItem]) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        items.forEach { menu.addItem($0) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func timeItems(for item: Item) -> [NSMenuItem] {
        // Put off twice, a note needs a real date, so the quick ways out are gone.
        let isLast = NoteFooter.needsDecision(item)
        return timeItems(current: max(item.dueAt, Date()), needsDate: isLast, nextReview: { [weak self] in
            guard let self = self else { return }
            self.reschedule(item, to: self.returnDate())
        }, pick: { [weak self] in self?.reschedule(item, to: $0) })
    }

    private func timeItems(current: Date, needsDate: Bool = false, nextReview: @escaping () -> Void,
                           pick: @escaping (Date) -> Void, then: @escaping () -> Void = {}) -> [NSMenuItem] {
        var items: [NSMenuItem] = needsDate ? []
            : [ActionItem("Next review, \(returnDate().returnLabel)", run: nextReview), .separator()]
        // The first two choices are in 20 minutes and in 1 hour.
        for choice in TimeChoice.all(now: Date()).dropFirst(needsDate ? 2 : 0) {
            items.append(ActionItem("\(choice.title), \(choice.date.formatted(date: .omitted, time: .shortened))") {
                pick(choice.date)
            })
        }
        items.append(.separator())
        items.append(ActionItem("Pick a date and time…") { [weak self] in
            self?.openPicker(at: current) { date in
                if let date = date { pick(date) }
                then()
            }
        })
        return items
    }

    private func moreItems(for item: Item, inWindow: Bool) -> [NSMenuItem] {
        var items: [NSMenuItem] = [ActionItem("Edit") { [weak self] in self?.beginEdit(item, inWindow: inWindow) }]
        if !Checklist.lines(item.text).contains(where: { $0.checked != nil }) {
            items.append(ActionItem("Make a checklist") { [weak self] in
                self?.store.update(item.id) { $0.text = Checklist.fromLines($0.text) }
            })
        }
        items.append(submenu("Group", groupItems(for: item)))
        items.append(submenu("Timer", [5, 10, 25, 45, 60].map { minutes in
            ActionItem("\(minutes) minutes") { [weak self] in self?.startTimer(Double(minutes) * 60, on: item.id) }
        }))
        let order = [Paper.yellow] + Paper.themes.indices.filter { $0 != Paper.yellow }
        let colors: [NSMenuItem] = order.map { index in
            let theme = Paper.themes[index]
            return ActionItem(theme.name, checked: Paper.themeIndex(item) == index, image: Paper.swatch(theme)) { [weak self] in
                self?.store.update(item.id) { $0.colorIndex = index }
            }
        }
        let patterns: [NSMenuItem] = Pattern.allCases.map { pattern in
            ActionItem(pattern.name, checked: Paper.pattern(item) == pattern) { [weak self] in
                self?.store.update(item.id) { $0.pattern = pattern.rawValue }
            }
        }
        items.append(submenu("Background", colors + [.separator()] + patterns))
        if item.size != nil {
            items.append(ActionItem("Fit to words") { [weak self] in self?.store.update(item.id) { $0.size = nil } })
        }
        for link in item.links.prefix(5) {
            items.append(ActionItem("Open \(Links.short(link))") { NSWorkspace.shared.open(link) })
        }
        // A note that came back needs an answer, so it cannot be hidden for free.
        if stack(showing: item.id) != nil && !item.isPinned && !item.hasReturned(by: Date()) {
            items.append(ActionItem("Hide until it comes back") { [weak self] in self?.putAway(item.id) })
        }
        items.append(.separator())
        if NoteFooter.needsDecision(item) {
            items.append(ActionItem("Done") { [weak self] in self?.perform(.done, on: item.id) })
        }
        items.append(ActionItem("Let it go") { [weak self] in self?.perform(.drop, on: item.id) })
        return items
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu()
        menu.autoenablesItems = false
        items.forEach { menu.addItem($0) }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    // MARK: Exact time

    private func openPicker(at date: Date, _ completion: @escaping (Date?) -> Void) {
        pickerState.date = max(date, Date().addingTimeInterval(60))
        onPicked = completion
        pickerPanel.setContent(TimePicker(
            state: pickerState,
            onCancel: { [weak self] in self?.finishPicking(nil) },
            onSet: { [weak self] in
                guard let self = self else { return }
                self.finishPicking(max(self.pickerState.date, Date().addingTimeInterval(60)))
            }))
        if let area = NSScreen.underMouse?.visibleFrame {
            let mouse = NSEvent.mouseLocation, size = pickerPanel.frame.size
            pickerPanel.setFrameOrigin(NSPoint(
                x: min(max(mouse.x - size.width / 2, area.minX), area.maxX - size.width),
                y: min(max(mouse.y - size.height, area.minY), area.maxY - size.height)))
        }
        pickerPanel.makeKeyAndOrderFront(nil)
    }

    private func finishPicking(_ date: Date?) {
        pickerPanel.orderOut(nil)
        let completion = onPicked
        onPicked = nil
        completion?(date)
    }

    // MARK: Dropping things in

    /// Watches the mouse only, which needs no permission, to notice a drag near the menu bar icon.
    private func watchDrags() {
        let board = NSPasteboard(name: .drag)
        dragCount = board.changeCount
        let down = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.dragCount = board.changeCount
        }
        let dragged = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            guard let self = self, board.changeCount != self.dragCount, !self.trayPanel.isVisible else { return }
            self.showTrayIfNear()
        }
        let up = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            guard let self = self, self.trayPanel.isVisible else { return }
            self.perform(#selector(self.hideTray), with: nil, afterDelay: 0.4)
        }
        monitors = [down, dragged, up].compactMap { $0 }
    }

    private func showTrayIfNear() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.underMouse, mouse.y > screen.frame.maxY - 110 else { return }
        let icon = statusItem?.button?.window?.frame
        let x = icon.map { screen.frame.contains(NSPoint(x: $0.midX, y: $0.midY)) ? $0.midX : mouse.x } ?? mouse.x
        guard abs(mouse.x - x) < 220 else { return }
        let size = trayPanel.frame.size
        trayPanel.setFrameOrigin(NSPoint(x: min(x - size.width / 2, screen.visibleFrame.maxX - size.width),
                                         y: screen.visibleFrame.maxY - size.height))
        trayPanel.orderFrontRegardless()
    }

    @objc private func hideTray() { trayPanel.orderOut(nil) }

    private func addDropped(_ text: String) {
        store.add(newItem(Checklist.normalize(text)))
        perform(#selector(hideTray), with: nil, afterDelay: 0.2)
    }

    // MARK: Menu bar

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let problem = store.problem {
            menu.addItem(withTitle: problem, action: nil, keyEquivalent: "")
        }
        if shortcutFailed {
            menu.addItem(withTitle: "\(preferences.shortcut.label) is taken. Change it in Settings.",
                         action: nil, keyEquivalent: "")
        }
        add("Jot something down  (\(preferences.shortcut.label))", #selector(toggleCapture), to: menu)
        let open = store.open.count
        if stacks.isEmpty {
            add("Put notes on the screen (\(open))", open == 0 ? nil : #selector(showOnScreen), to: menu)
        } else {
            add("Clear notes from the screen", #selector(clearScreen), to: menu)
        }
        add("Stack notes together", #selector(toggleStacking), to: menu)
        menu.items.last?.state = preferences.stacksNotes ? .on : .off
        add("All notes…", #selector(showItems), to: menu)
        if !undoable.isEmpty { add("Undo last change", #selector(undo), to: menu) }
        menu.addItem(.separator())
        add("Settings…", #selector(showSettings), to: menu)
        menu.addItem(withTitle: "Quit Stickback", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc private func showOnScreen() {
        shown.formUnion(store.open.map { $0.id })
        refresh()
    }

    /// Pinned notes are unpinned. Nothing is lost: every note still comes back.
    @objc private func clearScreen() {
        saveEdit()
        shown = []
        stickyState.faceDown = []
        for item in store.open where item.isPinned { store.update(item.id) { $0.pinned = false } }
        refresh()
    }

    private func add(_ title: String, _ action: Selector?, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    /// Never visible, but without it Cmd-C, Cmd-V and Cmd-W do nothing.
    private func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let main = NSMenu()
        main.addItem(NSMenuItem())  // macOS reserves the first slot for the app menu
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        return main
    }

    // MARK: Windows

    @objc private func showItems() {
        if itemsWindow == nil {
            itemsWindow = makeWindow("All notes", resizable: true, ItemsView(
                store: store,
                state: stickyState,
                returnDate: { [weak self] in self?.returnDate() ?? Date() },
                act: { [weak self] id, action in self?.perform(action, on: id, inWindow: true) }))
        }
        present(itemsWindow)
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            settingsWindow = makeWindow("Stickback Settings", resizable: false, SettingsView(
                state: SettingsState(),
                preferences: preferences,
                store: store,
                onRecording: { [weak self] recording in
                    guard let self = self else { return }
                    if recording {
                        self.hotKey.unregister()
                    } else {
                        self.shortcutFailed = !self.hotKey.register(self.preferences.shortcut)
                    }
                },
                onShortcut: { [weak self] shortcut in self?.changeShortcut(to: shortcut) ?? false }))
            settingsWindow?.delegate = self
        }
        present(settingsWindow)
    }

    /// Drops the Settings view on close, which also ends any shortcut recording.
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        DispatchQueue.main.async { [weak self] in
            self?.settingsWindow?.contentViewController = nil
            self?.settingsWindow = nil
        }
    }

    private func changeShortcut(to shortcut: Shortcut) -> Bool {
        if hotKey.register(shortcut) {
            preferences.shortcut = shortcut
            shortcutFailed = false
            return true
        }
        shortcutFailed = !hotKey.register(preferences.shortcut)
        return false
    }

    private func makeWindow<Content: View>(_ title: String, resizable: Bool, _ view: Content) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = resizable ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private func present(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
