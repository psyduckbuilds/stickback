import AppKit
import SwiftUI

// Controls are glass, notes are paper.

/// A rounded note whose top corner folds further each time it is put off.
struct PaperShape: Shape {
    var fold: CGFloat
    var radius: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let topLeft = CGPoint(x: rect.minX, y: rect.minY), topRight = CGPoint(x: rect.maxX, y: rect.minY)
        let bottomRight = CGPoint(x: rect.maxX, y: rect.maxY), bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        if fold > 0 {
            path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        } else {
            path.addArc(tangent1End: topRight, tangent2End: bottomRight, radius: radius)
        }
        path.addArc(tangent1End: bottomRight, tangent2End: bottomLeft, radius: radius)
        path.addArc(tangent1End: bottomLeft, tangent2End: topLeft, radius: radius)
        path.addArc(tangent1End: topLeft, tangent2End: topRight, radius: radius)
        path.closeSubpath()
        return path
    }
}

/// The corner, turned over onto the note.
struct FlapShape: Shape {
    func path(in rect: CGRect) -> Path {
        let corner = CGPoint(x: rect.minX, y: rect.maxY)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addArc(tangent1End: corner, tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: rect.width * 0.18)
        path.closeSubpath()
        return path
    }
}

enum Pattern: Int, CaseIterable {
    case plain, grid, lines, dots

    var name: String {
        switch self {
        case .plain: return "Plain"
        case .grid: return "Grid"
        case .lines: return "Lines"
        case .dots: return "Dots"
        }
    }
}

struct PatternShape: Shape {
    let pattern: Pattern

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let step: CGFloat = pattern == .lines ? 24 : 16
        if pattern == .plain { return path }
        if pattern == .dots {
            for x in stride(from: rect.minX + step / 2, to: rect.maxX, by: step) {
                for y in stride(from: rect.minY + step / 2, to: rect.maxY, by: step) {
                    path.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
                }
            }
            return path
        }
        for y in stride(from: rect.minY + step, to: rect.maxY, by: step) {
            path.addRect(CGRect(x: rect.minX, y: y, width: rect.width, height: 1))
        }
        if pattern == .grid {
            for x in stride(from: rect.minX + step, to: rect.maxX, by: step) {
                path.addRect(CGRect(x: x, y: rect.minY, width: 1, height: rect.height))
            }
        }
        return path
    }
}

struct PaperTheme {
    let name: String
    /// Nil for glass, which takes its color from what is behind it.
    let fill: NSColor?
    let ink: NSColor
    let appearance: NSAppearance.Name?

    var color: Color { Color(nsColor: fill ?? .windowBackgroundColor) }
    var inkColor: Color { Color(nsColor: ink) }
    var quietInk: Color { inkColor.opacity(0.78) }
}

enum Paper {
    private static let darkInk = NSColor(srgbRed: 0.11, green: 0.16, blue: 0.18, alpha: 1)

    private static func light(_ name: String, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> PaperTheme {
        PaperTheme(name: name, fill: NSColor(srgbRed: red, green: green, blue: blue, alpha: 1),
                   ink: darkInk, appearance: .aqua)
    }

    /// Add new papers at the end, because notes store the position.
    static let themes = [
        light("Pale yellow", 1.00, 0.90, 0.54),
        light("Coral", 1.00, 0.76, 0.66),
        light("Blue", 0.66, 0.84, 0.94),
        light("Green", 0.75, 0.90, 0.77),
        light("Lilac", 0.84, 0.79, 0.96),
        light("White", 0.98, 0.98, 0.97),
        PaperTheme(name: "Midnight", fill: NSColor(srgbRed: 0.12, green: 0.15, blue: 0.21, alpha: 1),
                   ink: NSColor(srgbRed: 0.92, green: 0.94, blue: 0.97, alpha: 1), appearance: .darkAqua),
        PaperTheme(name: "Glass", fill: nil, ink: .labelColor, appearance: nil),
        light("Yellow", 1.00, 0.86, 0.38)
    ]

    /// Every new note is plain and this color.
    static let yellow = 8

    /// Notes from before colors were saved keep the one they have always shown.
    static func themeIndex(_ item: Item) -> Int {
        if let index = item.colorIndex, themes.indices.contains(index) { return index }
        return Int(item.id.uuid.0) % 4
    }

    static func theme(_ item: Item) -> PaperTheme { themes[themeIndex(item)] }

    static func pattern(_ item: Item) -> Pattern { Pattern(rawValue: item.pattern ?? 1) ?? .plain }

    static func fold(_ item: Item) -> CGFloat { [0, 44, 78][min(max(item.snoozeCount, 0), 2)] }

    /// How far words stay from the right edge while they are beside the fold.
    static func inset(_ item: Item) -> CGFloat { max(0, fold(item) - 8) }

    static func putOffLabel(_ count: Int) -> String? {
        count <= 0 ? nil : count == 1 ? "Put off once" : "Put off twice"
    }

    /// A small round sample for the menu.
    static func swatch(_ theme: PaperTheme) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
            (theme.fill ?? NSColor.systemGray.withAlphaComponent(0.25)).setFill()
            circle.fill()
            NSColor.tertiaryLabelColor.setStroke()
            circle.stroke()
            return true
        }
    }
}

/// Shorter notes are set larger. The editor uses the same font, so editing does not shift the words.
enum NoteFont {
    static func isLong(_ text: String) -> Bool { text.contains("\n") || text.hasPrefix("☐") || text.hasPrefix("☑") }
    static func size(_ text: String) -> CGFloat { isLong(text) ? 15 : 18 }

    static func font(_ text: String) -> NSFont {
        let size = NoteFont.size(text)
        let base = NSFont.systemFont(ofSize: size, weight: isLong(text) ? .semibold : .bold)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }
}

struct PaperNote<Content: View>: View {
    let theme: PaperTheme
    let pattern: Pattern
    let fold: CGFloat
    let content: Content

    init(_ item: Item, folds: Bool = true, @ViewBuilder content: () -> Content) {
        theme = Paper.theme(item)
        pattern = Paper.pattern(item)
        fold = folds ? Paper.fold(item) : 0
        self.content = content()
    }

    /// A sheet that is not a note yet.
    init(_ theme: PaperTheme, @ViewBuilder content: () -> Content) {
        self.theme = theme
        pattern = .plain
        fold = 0
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(sheet)
            .overlay(alignment: .topTrailing) {
                if fold > 0 { flap.frame(width: fold, height: fold).allowsHitTesting(false).accessibilityHidden(true) }
            }
    }

    /// Dark along the crease, light where the corner lifts off the paper.
    private var flap: some View {
        let isDark = theme.appearance == .darkAqua
        return FlapShape().fill(theme.color)
            .overlay(FlapShape().fill(LinearGradient(
                stops: [.init(color: .black.opacity(isDark ? 0.35 : 0.26), location: 0.5),
                        .init(color: .black.opacity(isDark ? 0.1 : 0.06), location: 0.72),
                        .init(color: .white.opacity(isDark ? 0.16 : 0.6), location: 1)],
                startPoint: .topTrailing, endPoint: .bottomLeading)))
            .shadow(color: .black.opacity(0.24), radius: 4, x: -2, y: 3)
    }

    private var sheet: some View {
        let shape = PaperShape(fold: fold)
        return ZStack {
            if theme.fill == nil {
                Color.clear.glass(in: shape)
            } else {
                shape.fill(theme.color).shadow(color: .black.opacity(0.25), radius: 7, y: 5)
                // Light from the top left, as on the app icon.
                shape.fill(LinearGradient(
                    colors: [.white.opacity(theme.appearance == .darkAqua ? 0.06 : 0.3), .clear, .black.opacity(0.05)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            PatternShape(pattern: pattern)
                .fill(theme.inkColor.opacity(pattern == .dots ? 0.24 : 0.08))
                .clipShape(shape)
        }
    }
}

/// Buttons printed on a note.
struct PaperButtonStyle: ButtonStyle {
    let theme: PaperTheme
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .lineLimit(1)
            .foregroundColor(filled ? theme.color : theme.inkColor)
            .padding(.horizontal, 10)
            .frame(minWidth: 30, minHeight: 28)
            .background(Capsule().fill(theme.inkColor.opacity(filled ? 0.9 : 0.1)))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct PillStyle: ButtonStyle {
    var prominent = false
    var fills = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .foregroundColor(prominent ? Color(nsColor: .windowBackgroundColor) : .primary)
            .frame(maxWidth: fills ? .infinity : nil)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(Capsule().fill(Color.primary.opacity(prominent ? 0.88 : 0.09)))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension View {
    func glassPanel(radius: CGFloat) -> some View {
        glass(in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Liquid Glass on macOS 26 and later, the frosted material before that.
    @ViewBuilder func glass<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            frosted(in: shape)
        }
        #else
        frosted(in: shape)
        #endif
    }

    private func frosted<S: Shape>(in shape: S) -> some View {
        background(shape.fill(.regularMaterial).shadow(color: .black.opacity(0.22), radius: 12, y: 6))
            .overlay(shape.stroke(Color.primary.opacity(0.12)).allowsHitTesting(false))
    }
}

extension Date {
    /// "today at 6:00 PM", "tomorrow at 1:00 PM" or "Mon at 1:00 PM"
    var returnLabel: String {
        let calendar = Calendar.current
        let clock = formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(self) { return "today at \(clock)" }
        if calendar.isDateInTomorrow(self) { return "tomorrow at \(clock)" }
        if self > Date() && self < Date().addingTimeInterval(6 * 24 * 3600) {
            return "\(formatted(.dateTime.weekday(.abbreviated))) at \(clock)"
        }
        return "\(formatted(.dateTime.day().month(.abbreviated))) at \(clock)"
    }
}
