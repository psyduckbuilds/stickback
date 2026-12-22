import Combine
import Foundation

struct Snapshot: Codable {
    var items: [Item] = []
    var lastPromptedAt = Date.distantPast
    var promptsShown = 0
    var promptsOpened = 0
    // Optional, so files saved before these existed still open.
    var notesReturned: Int?
    var notesDecided: Int?
}

/// Everything lives in one JSON file on this Mac.
final class Store: ObservableObject {
    @Published private(set) var data = Snapshot()
    @Published private(set) var problem: String?

    var onChange: () -> Void = {}
    let fileURL: URL
    private var canWrite = true

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent("Stickback", isDirectory: true)
        fileURL = folder.appendingPathComponent("items.json")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
    }

    var open: [Item] {
        data.items.filter { $0.status == .open }.sorted { $0.dueAt < $1.dueAt }
    }

    var closed: [Item] {
        data.items.filter { $0.status != .open }
            .sorted { ($0.closedAt ?? .distantPast) > ($1.closedAt ?? .distantPast) }
    }

    func item(_ id: UUID) -> Item? {
        data.items.first { $0.id == id }
    }

    func add(_ item: Item) {
        data.items.append(item)
        save()
    }

    /// Only for a note that never got any words.
    func remove(_ id: UUID) {
        data.items.removeAll { $0.id == id }
        save()
    }

    func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = data.items.firstIndex(where: { $0.id == id }) else { return }
        change(&data.items[index])
        save()
    }

    func recordReturn(of count: Int) {
        data.lastPromptedAt = Date()
        data.notesReturned = (data.notesReturned ?? 0) + count
        save()
    }

    func recordDecision() {
        data.notesDecided = (data.notesDecided ?? 0) + 1
        save()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            data = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: fileURL))
        } catch {
            // Never overwrite a file we could not read: keep a copy first.
            let name = "items-unreadable-\(Int(Date().timeIntervalSince1970)).json"
            let copy = fileURL.deletingLastPathComponent().appendingPathComponent(name)
            do {
                try FileManager.default.copyItem(at: fileURL, to: copy)
                problem = "Your saved items could not be read. A copy was kept as \(name)."
            } catch {
                canWrite = false
                problem = "Your saved items could not be read. New items will not be saved."
            }
        }
    }

    private func save() {
        defer { onChange() }
        guard canWrite else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(data).write(to: fileURL, options: .atomic)
        } catch {
            problem = "Could not save: \(error.localizedDescription)"
        }
    }
}

final class Preferences: ObservableObject {
    @Published var schedule: Schedule { didSet { write(schedule, "schedule") } }
    @Published var shortcut: Shortcut { didSet { write(shortcut, "shortcut") } }

    /// Whether new notes stay on the screen. The pin in the capture bar sets this.
    @Published var pinsNewNotes: Bool { didSet { write(pinsNewNotes, "pinsNewNotes") } }
    /// Returning notes hide their words until clicked, for screen sharing.
    @Published var arrivesFaceDown: Bool { didSet { write(arrivesFaceDown, "arrivesFaceDown") } }

    /// The background last chosen, used for new notes.
    @Published var pattern: Int { didSet { write(pattern, "pattern") } }

    /// Shows every note on the screen as one stack to swipe through.
    @Published var stacksNotes: Bool { didSet { write(stacksNotes, "stacksNotes") } }

    init() {
        stacksNotes = Preferences.read("stacksNotes") ?? false
        pattern = Preferences.read("pattern") ?? 1
        pinsNewNotes = Preferences.read("pinsNewNotes") ?? false
        arrivesFaceDown = Preferences.read("arrivesFaceDown") ?? false
        schedule = Preferences.read("schedule") ?? Schedule()
        shortcut = Preferences.read("shortcut") ?? .standard
    }

    private static func read<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
