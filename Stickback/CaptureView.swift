import SwiftUI

/// Holds the text outside the view, so clicking away never loses a half-written note.
final class Draft: ObservableObject {
    @Published var text = ""
    /// A time picked from the menu. It wins over one typed in the line.
    @Published var date: Date?

    func clear() {
        text = ""
        date = nil
    }
}

struct CaptureView: View {
    @ObservedObject var draft: Draft
    @ObservedObject var preferences: Preferences
    let returnDate: () -> Date
    let onTime: () -> Void
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TextField("What should come back to you?", text: $draft.text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 21, weight: .medium))
                    .onSubmit(onSave)
                    .onExitCommand(perform: onCancel)
                Button { preferences.pinsNewNotes.toggle() } label: {
                    Image(systemName: preferences.pinsNewNotes ? "pin.fill" : "pin")
                }
                .buttonStyle(PillStyle(fills: false))
                .help(preferences.pinsNewNotes ? "New notes stay on the screen" : "Keep new notes on the screen")
                .accessibilityLabel("Pin new notes to the screen")
                .accessibilityValue(preferences.pinsNewNotes ? "On" : "Off")
                Button("Save", action: onSave)
                    .buttonStyle(PillStyle(prominent: true, fills: false))
                    .disabled(draft.text.isEmpty)
            }
            Button(action: onTime) {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                    Text(hint)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Change the time")
        }
        .padding(.leading, 24)
        .padding(.trailing, 16)
        .padding(.vertical, 14)
        .glassPanel(radius: 28)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hint: String {
        if let timer = Countdown.read(draft.text) { return "Starts a \(TimerRow.clock(timer.seconds)) timer" }
        return "Comes back \(date.returnLabel)"
    }

    private var date: Date {
        draft.date ?? When.parse(draft.text, now: Date()).date ?? returnDate()
    }
}
