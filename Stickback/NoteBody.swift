import AppKit
import SwiftUI

enum NoteAction {
    case done, drop, time, pin, more, edit, save, cancel, reveal
    case append(String)
    case tick(Int)
    case open(URL)
    case toggleTimer, extendTimer, stopTimer
}

/// The words of a note: text, boxes to tick, and short links to click.
struct NoteBody: View {
    let item: Item
    let act: (UUID, NoteAction) -> Void

    var body: some View {
        let theme = Paper.theme(item)
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(Checklist.lines(item.text).enumerated()), id: \.offset) { index, line in
                if let checked = line.checked {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Button { act(item.id, .tick(index)) } label: {
                            Image(systemName: checked ? "checkmark.square.fill" : "square")
                                .font(.system(size: 15, weight: .semibold))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(theme.inkColor)
                        .accessibilityLabel(line.text)
                        .accessibilityValue(checked ? "Done" : "Not done")
                        words(line.text, theme: theme, ticked: checked)
                    }
                } else {
                    words(line.text, theme: theme, ticked: false)
                }
            }
        }
        .font(Font(NoteFont.font(item.text) as CTFont))
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func words(_ line: String, theme: PaperTheme, ticked: Bool) -> some View {
        let pieces = Links.pieces(line)
        let label = Text(styled(pieces, theme: theme))
            .strikethrough(ticked)
            .foregroundColor(theme.inkColor.opacity(ticked ? 0.55 : 1))
            .frame(maxWidth: .infinity, alignment: .leading)
        if let url = pieces.compactMap({ $0.url }).first {
            Button { act(item.id, .open(url)) } label: { label.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help(url.absoluteString)
        } else {
            // Clicks pass through to the paper, so you can drag a note by its words.
            label.allowsHitTesting(false)
        }
    }

    private func styled(_ pieces: [(text: String, url: URL?)], theme: PaperTheme) -> AttributedString {
        var line = AttributedString()
        for piece in pieces {
            var part = AttributedString(piece.text)
            if piece.url != nil { part[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] = Text.LineStyle.single }
            line += part
        }
        return line.characters.isEmpty ? AttributedString(" ") : line
    }
}

struct TimeLabel: View {
    let item: Item

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "clock")
            Text(item.dueAt <= Date() ? "Came back" : "Back \(item.dueAt.returnLabel)")
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .foregroundColor(Paper.theme(item).quietInk)
        .lineLimit(1)
        .frame(height: 20)
        .contentShape(Rectangle())
    }
}

/// Counts down in place of the return time.
struct TimerRow: View {
    let item: Item
    let countdown: Countdown
    let act: (UUID, NoteAction) -> Void

    var body: some View {
        let theme = Paper.theme(item)
        TimelineView(.periodic(from: Date(), by: 1)) { context in
            let left = countdown.remaining(at: context.date)
            HStack(spacing: 8) {
                if countdown.rang {
                    Image(systemName: "bell.fill")
                    Text("Time’s up")
                    Button("+5 min") { act(item.id, .extendTimer) }
                } else {
                    ZStack {
                        Circle().stroke(theme.inkColor.opacity(0.18), lineWidth: 3)
                        Circle().trim(from: 0, to: CGFloat(left / max(countdown.total, 1)))
                            .stroke(theme.inkColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 13, height: 13)
                    .accessibilityHidden(true)
                    Text(TimerRow.clock(left)).monospacedDigit()
                    Button { act(item.id, .toggleTimer) } label: {
                        Image(systemName: countdown.endsAt == nil ? "play.fill" : "pause.fill")
                            .frame(width: 20, height: 20).contentShape(Rectangle())
                    }
                    .accessibilityLabel(countdown.endsAt == nil ? "Resume timer" : "Pause timer")
                }
                Button { act(item.id, .stopTimer) } label: {
                    Image(systemName: "xmark").frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .accessibilityLabel("Remove timer")
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundColor(theme.inkColor)
            .lineLimit(1)
            .frame(height: 20)
        }
    }

    static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded(.up))
        let minutes = String(format: "%02d:%02d", whole / 60 % 60, whole % 60)
        return whole >= 3600 ? "\(whole / 3600):" + minutes : minutes
    }
}

/// The time and the buttons at the foot of a note.
struct NoteFooter: View {
    let item: Item
    let act: (UUID, NoteAction) -> Void

    var body: some View {
        let theme = Paper.theme(item)
        VStack(alignment: .leading, spacing: 8) {
            if let countdown = item.countdown {
                TimerRow(item: item, countdown: countdown, act: act)
            } else {
                Button { act(item.id, .time) } label: { TimeLabel(item: item) }
                    .buttonStyle(.plain)
                    .help("Change the time")
            }
            HStack(spacing: 6) {
                Button("Done") { act(item.id, .done) }
                    .buttonStyle(PaperButtonStyle(theme: theme, filled: true))
                Button("Later") { act(item.id, .time) }
                    .buttonStyle(PaperButtonStyle(theme: theme))
                Spacer(minLength: 0)
                Button { act(item.id, .pin) } label: { Image(systemName: item.isPinned ? "pin.fill" : "pin") }
                    .buttonStyle(PaperButtonStyle(theme: theme))
                    .help(item.isPinned ? "Unpin from the screen" : "Keep on the screen")
                    .accessibilityLabel(item.isPinned ? "Unpin" : "Pin")
                Button { act(item.id, .more) } label: { Image(systemName: "ellipsis") }
                    .buttonStyle(PaperButtonStyle(theme: theme))
                    .help("More")
                    .accessibilityLabel("More")
            }
        }
    }
}
