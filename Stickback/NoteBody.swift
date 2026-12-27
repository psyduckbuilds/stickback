import AppKit
import SwiftUI

enum NoteAction {
    case done, drop, later, time, doNow, pin, more, edit, save, cancel, reveal
    case append(String)
    case tick(Int)
    case open(URL)
    case toggleTimer, extendTimer, stopTimer
}

/// Stacks lines, keeping only those beside the fold away from it.
struct FoldedLines: Layout {
    static let spacing: CGFloat = 5
    let inset: CGFloat
    /// How far down the fold reaches, from the top of the first line.
    let clear: CGFloat

    private func frames(_ width: CGFloat, _ lines: Subviews) -> [CGRect] {
        var y: CGFloat = 0
        return lines.map { line in
            let room = max(40, width - (y < clear ? inset : 0))
            let size = line.sizeThatFits(ProposedViewSize(width: room, height: nil))
            defer { y += size.height + FoldedLines.spacing }
            return CGRect(x: 0, y: y, width: room, height: size.height)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 200
        return CGSize(width: width, height: frames(width, subviews).last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (line, frame) in zip(subviews, frames(bounds.width, subviews)) {
            line.place(at: CGPoint(x: bounds.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

/// The words of a note: text, boxes to tick, and short links to click.
struct NoteBody: View {
    let item: Item
    /// The space between the top of the paper and the first line.
    var top: CGFloat = 14
    let act: (UUID, NoteAction) -> Void

    var body: some View {
        let theme = Paper.theme(item)
        FoldedLines(inset: Paper.inset(item), clear: Paper.fold(item) - top) {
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
            if let label = Paper.putOffLabel(item.snoozeCount) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(theme.quietInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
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
            Text(item.dueAt <= Date() ? "Pick a time" : "Back \(item.dueAt.returnLabel)")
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

    /// Put off twice and back again: Later is gone.
    static func needsDecision(_ item: Item, now: Date = Date()) -> Bool { item.mustCommit && item.dueAt <= now }

    var body: some View {
        let theme = Paper.theme(item)
        let decides = NoteFooter.needsDecision(item)
        VStack(alignment: .leading, spacing: 8) {
            if let countdown = item.countdown {
                TimerRow(item: item, countdown: countdown, act: act)
            } else if !decides {
                Button { act(item.id, .time) } label: { TimeLabel(item: item) }
                    .buttonStyle(.plain)
                    .help("Change the time")
            }
            if decides {
                HStack(spacing: 6) {
                    if item.countdown == nil {
                        button("Do it now", .doNow, theme, filled: true).help("Starts a 10 minute timer")
                    } else {
                        button("Done", .done, theme, filled: true)
                    }
                    button("Set a date", .time, theme)
                }
            }
            HStack(spacing: 6) {
                if decides {
                    button("Let it go", .drop, theme)
                } else {
                    button("Done", .done, theme, filled: true)
                    if item.dueAt <= Date() { button("Later", .later, theme).help("Back at the next review") }
                }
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

    private func button(_ title: String, _ action: NoteAction, _ theme: PaperTheme, filled: Bool = false) -> some View {
        Button(title) { act(item.id, action) }.buttonStyle(PaperButtonStyle(theme: theme, filled: filled))
    }
}
