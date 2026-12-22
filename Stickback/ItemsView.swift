import SwiftUI

struct ItemsView: View {
    @ObservedObject var store: Store
    @ObservedObject var state: StickyState
    let returnDate: () -> Date
    let act: (UUID, NoteAction) -> Void

    private let columns = [GridItem(.adaptive(minimum: 236, maximum: 260), spacing: 24)]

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
                LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                    ForEach(items) { tile($0) }
                }
            }
        }
    }

    private func tile(_ item: Item) -> some View {
        let theme = Paper.theme(item)
        return PaperNote(item, foldSize: 150) {
            VStack(alignment: .leading, spacing: 8) {
                if state.editing == item.id && state.editsInWindow {
                    NoteEditor(state: state, theme: theme,
                               onSave: { act(item.id, .save) }, onCancel: { act(item.id, .cancel) })
                    EditingButtons(state: state, theme: theme,
                                   onSave: { act(item.id, .save) }, onCancel: { act(item.id, .cancel) })
                } else {
                    NoteBody(item: item, act: act)
                        .padding(.trailing, Paper.fold(item, size: 150))
                        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                        .clipped()
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { act(item.id, .edit) }
                    NoteFooter(item: item, act: act)
                }
            }
            .padding(14)
        }
        .frame(height: 196)
    }

    private var closed: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Done and dropped").font(.system(size: 16, weight: .bold))
            ForEach(store.closed.prefix(50)) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.displayText).textSelection(.enabled)
                        Text(item.status == .done ? "Done" : "Dropped").font(.caption).foregroundColor(.secondary)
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
