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

    private let theme = Paper.themes[Paper.yellow]

    var body: some View {
        PaperNote(theme) {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Note", text: $draft.text,
                          prompt: Text("What should come back?").foregroundColor(theme.inkColor.opacity(0.6)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(theme.inkColor)
                    .onSubmit(onSave)
                    .onExitCommand(perform: onCancel)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Button(action: onTime) {
                        HStack(spacing: 5) {
                            Image(systemName: "clock")
                            Text(hint)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                        }
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(theme.quietInk)
                        .frame(height: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Change the time")
                    Spacer(minLength: 8)
                    Button { preferences.pinsNewNotes.toggle() } label: {
                        Image(systemName: preferences.pinsNewNotes ? "pin.fill" : "pin")
                    }
                    .buttonStyle(PaperButtonStyle(theme: theme))
                    .help(preferences.pinsNewNotes ? "New notes stay on the screen" : "Keep new notes on the screen")
                    .accessibilityLabel("Pin new notes to the screen")
                    .accessibilityValue(preferences.pinsNewNotes ? "On" : "Off")
                    Button("Save", action: onSave)
                        .buttonStyle(PaperButtonStyle(theme: theme, filled: true))
                        .disabled(draft.text.isEmpty)
                }
            }
            .padding(.leading, 22)
            .padding(.trailing, 16)
            .padding(.top, 18)
            .padding(.bottom, 14)
        }
        // The paper is light in dark mode too, and so is its cursor and selection.
        .environment(\.colorScheme, .light)
        .padding(24)
    }

    private var hint: String {
        if let timer = Countdown.read(draft.text) { return "Starts a \(TimerRow.clock(timer.seconds)) timer" }
        return "Comes back \(date.returnLabel)"
    }

    private var date: Date {
        draft.date ?? When.parse(draft.text, now: Date()).date ?? returnDate()
    }
}
