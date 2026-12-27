import SwiftUI

struct ItemsView: View {
    @ObservedObject var store: Store
    @ObservedObject var state: StickyState
    let returnDate: () -> Date
    let act: (UUID, NoteAction) -> Void

    private let columns = [GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 24)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if store.open.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nothing is coming back").font(.system(size: 20, weight: .bold))
                        Text("Press your shortcut and write one line.").foregroundColor(.secondary)
                    }
                }
                if !store.open.isEmpty {
                    Picker("Arrange", selection: $state.byGroup) {
                        Text("By time").tag(false)
                        Text("By group").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                if state.byGroup {
                    ForEach(Groups.names(store.open), id: \.self) { name in
                        group(name, store.open.filter { $0.group == name })
                    }
                    group("No group", store.open.filter { $0.group == nil })
                } else {
                    group("Needs a decision", store.open.filter { $0.dueAt <= Date() })
                    group("Later today", store.open.filter { $0.dueAt > Date() && Calendar.current.isDateInToday($0.dueAt) })
                    group("After today", store.open.filter { $0.dueAt > Date() && !Calendar.current.isDateInToday($0.dueAt) })
                }
                if !store.closed.isEmpty { closed }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 500, idealWidth: 720, minHeight: 380, idealHeight: 560)
    }

    @ViewBuilder private func group(_ title: String, _ items: [Item]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text(title).font(.system(size: 16, weight: .bold))
                let large = items.filter(isLarge)
                if !large.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                        ForEach(large) { tile($0) }
                    }
                }
                VStack(spacing: 0) {
                    ForEach(items.filter { !isLarge($0) }) { item in
                        row(item)
                        Divider()
                    }
                }
            }
        }
    }

    /// Notes waiting for a decision are large. So is one being edited.
    private func isLarge(_ item: Item) -> Bool {
        item.dueAt <= Date() || (state.editing == item.id && state.editsInWindow)
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: 12) {
            PaperShape(fold: Paper.fold(item) / 9, radius: 3).fill(Paper.theme(item).color)
                .overlay(PaperShape(fold: Paper.fold(item) / 9, radius: 3).stroke(Color.primary.opacity(0.18)))
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
            Text(Checklist.lines(item.displayText).map { $0.text }.joined(separator: ", "))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { act(item.id, .edit) }
            if let label = Paper.putOffLabel(item.snoozeCount) {
                Text(label).font(.system(size: 12)).foregroundColor(.secondary).fixedSize()
            }
            if item.countdown == nil {
                Button(item.dueAt.returnLabel) { act(item.id, .time) }.help("Change the time").fixedSize()
            } else {
                Label("Timer", systemImage: "timer").foregroundColor(.secondary).fixedSize()
            }
            Button("Done") { act(item.id, .done) }.fixedSize()
            Button { act(item.id, .more) } label: { Image(systemName: "ellipsis") }
                .help("More").accessibilityLabel("More")
        }
        .padding(.vertical, 9)
    }

    private func tile(_ item: Item) -> some View {
        let theme = Paper.theme(item)
        return PaperNote(item) {
            VStack(alignment: .leading, spacing: 8) {
                if state.editing == item.id && state.editsInWindow {
                    NoteEditor(state: state, theme: theme,
                               onSave: { act(item.id, .save) }, onCancel: { act(item.id, .cancel) })
                        .padding(.trailing, Paper.inset(item))
                    EditingButtons(state: state, theme: theme,
                                   onSave: { act(item.id, .save) }, onCancel: { act(item.id, .cancel) })
                } else {
                    NoteBody(item: item, act: act)
                        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                        .clipped()
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { act(item.id, .edit) }
                    NoteFooter(item: item, act: act)
                }
            }
            .padding(14)
        }
        .frame(height: 212)
    }

    private var closed: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Done and let go").font(.system(size: 16, weight: .bold))
            ForEach(store.closed.prefix(50)) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.displayText).textSelection(.enabled)
                        Text(item.status == .done ? "Done" : "Let go").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Bring back") {
                        let date = returnDate()
                        store.update(item.id) { $0.reopen(dueAt: date) }
                    }
                }
                Divider()
            }
        }
    }
}
