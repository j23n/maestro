import SwiftUI
import LanguageCore

/// Colors and type from design/tokens.json: ink on a ricotta page, pale peach cards, peach buttons (HANDOFF.md 7).
/// Text reaches a contrast of 4.5 to 1 and the edges of controls 3 to 1; cards may blend into the page.
enum Theme {
    static let ink = dynamic(0x4A3135, 0xF9EDE2)
    static let secondary = dynamic(0x6A5050, 0xCDB9B0)
    static let background = dynamic(0xFFFBF4, 0x1E1716)
    static let card = dynamic(0xFCEFE1, 0x2E2422)
    static let hairline = dynamic(0xEFE4D8, 0x43363A)
    /// The edge of a control that isn't picked.
    static let outline = dynamic(0x8A6A66, 0xA58B87)
    /// Under a card that lies over the page.
    static let shadow = dynamic(0x4A3135, 0x000000)

    /// The main button and whatever is picked.
    static let button = dynamic(0xF9C9AB, 0xF9C9AB)
    /// Its edge. On a dark page the peach stands out by itself.
    static let buttonEdge = dynamic(0x4A3135, 0xF9C9AB)
    /// Behind a selected word.
    static let highlight = dynamic(0xFBDCC6, 0xFBDCC6)
    /// Text on `button`, `highlight` and the collections' colors, which are the same in the dark.
    static let inkOnPeach = dynamic(0x4A3135, 0x4A3135)

    /// Behind the sentence being read aloud, whose words keep the page's ink.
    static let spoken = dynamic(0xFBDCC6, 0x5A413A)
    static let selectionFill = dynamic(0xFBDCC6, 0x5A413A)
    static let toggleOn = dynamic(0x4A3135, 0xA58B87)
    static let right = Pair(dynamic(0xFBE6AE, 0xFBE6AE), inkOnPeach)
    static let wrong = Pair(highlight, inkOnPeach)
    /// The edge of a wrong answer, and text about one.
    static let wrongInk = dynamic(0xA33B2E, 0xFFB4A0)
    static let hint = Pair(card, ink)
    static let tag = Pair(card, ink)
    /// On a collection's color, the same in the dark.
    static let onArt = Pair(dynamic(0xFFFBF4, 0xFFFBF4), inkOnPeach)
    static let irregularForm = dynamic(0x9A4300, 0xFFA05C)
    static let irregularBadge = Pair(highlight, inkOnPeach)

    struct Pair {
        let background: Color
        let foreground: Color
        init(_ background: Color, _ foreground: Color) {
            self.background = background
            self.foreground = foreground
        }
    }

    /// Reading text size in points per platform (tokens: 19 iPhone, 22 iPad, 21 Mac), times the
    /// learner's text-size setting.
    static func readingSize(regular: Bool, scale: Double) -> CGFloat {
        #if os(macOS)
        let base: CGFloat = 21
        #else
        let base: CGFloat = regular ? 22 : 19
        #endif
        return base * CGFloat(scale)
    }

    static func readingFont(size: CGFloat) -> Font { .system(size: size, design: .serif) }

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
        #else
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
        #endif
    }
}

#if os(macOS)
extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#else
extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

/// A small label, such as "irregular".
struct Tag: View {
    let text: String
    let colors: Theme.Pair

    var body: some View {
        Text(text)
            .font(.ui(.caption, .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(colors.foreground)
            .background(colors.background, in: Capsule())
    }
}

/// A text's or a topic's level, as plain text.
struct LevelTag: View {
    let level: String
    var body: some View { Text(level).font(.ui(.footnote)).foregroundStyle(Theme.secondary) }
}

/// A small label above something, such as "In this text".
struct SectionLabel: View {
    let text: String
    @Environment(\.practiceFonts) private var fonts
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(fonts.smallLabel).foregroundStyle(Theme.secondary)
    }
}

/// The title of a part of a page.
struct SectionTitle: View {
    let text: Text
    @Environment(\.practiceFonts) private var fonts
    init(_ title: String) { text = Text(title) }
    init(target title: String) { text = Text(target: title) }

    var body: some View {
        text.font(fonts.heading).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Text in the target language, for VoiceOver.
    func targetLanguage() -> some View {
        environment(\.locale, Locale(identifier: TargetLanguage.current.localeIdentifier))
    }
}

extension Text {
    /// Marks the text as the target language, so VoiceOver reads it with that language's voice.
    init(target string: String) {
        self.init(AttributedString(target: string))
    }

    /// The prompt of an empty text field. The system's own gray for it is too pale to read.
    static func hint(_ string: String) -> Text { Text(string).foregroundStyle(Theme.secondary) }
}

extension AttributedString {
    /// Marks a word: ink on peach, and underlined, so that it doesn't rely on the color.
    mutating func highlight(_ range: Range<AttributedString.Index>) {
        self[range].backgroundColor = Theme.highlight
        self[range].foregroundColor = Theme.inkOnPeach
        self[range].underlineStyle = Text.LineStyle(pattern: .solid, color: Theme.inkOnPeach)
    }

    /// A string in the target language, marked so VoiceOver reads it with that language's voice.
    init(target string: String) {
        var marked = AttributedString(string)
        marked.languageIdentifier = TargetLanguage.current.bcp47
        self = marked
    }
}

/// The mocks' page look: a plain list with hairline rows, not iOS's grey grouped cards, on the page's color.
struct PlainList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        List {
            // The Mac doesn't hand the app's font on to the rows of a list.
            // iOS gives each row a white background of its own, black in dark.
            Group { content }
                .font(.ui(.body))
                .listRowBackground(Color.clear)
                #if os(iOS)
                // The margin of the pages without a list, also in Look up's column, whose rows had none on the right.
                .listRowInsets(.horizontal, 20)
                #endif
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(macOS)
        .modifier(ListColumn())
        #endif
        .background(Theme.background)
    }
}

#if os(macOS)
/// The Mac's lists have hardly any margin, and rows as wide as the window. This keeps them in a column.
private struct ListColumn: ViewModifier {
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.horizontal, max(8, (width - 760) / 2))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
#endif

/// A list section under its title.
struct LabeledSection<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Section {
            content
        } header: {
            SectionTitle(title).textCase(nil)
        }
    }
}

extension View {
    /// A control's look: peach with an ink edge for the main one or a picked one, else outlined on the page.
    func control(_ shape: some InsettableShape = Capsule(), isFilled: Bool = false) -> some View {
        foregroundStyle(isFilled ? Theme.inkOnPeach : Theme.ink)
            .background(isFilled ? Theme.button : Theme.background, in: shape)
            .overlay { shape.strokeBorder(isFilled ? Theme.buttonEdge : Theme.outline, lineWidth: 1.5).allowsHitTesting(false) }
            .contentShape(shape)
    }

    /// The app's type and ink, for a window's or a sheet's root.
    func appType() -> some View {
        font(.ui(.body)).foregroundStyle(Theme.ink).tint(Theme.ink)
    }
}

/// The screen's main action: a full-width peach button (Review, Show answer, Start reading).
struct PrimaryButtonStyle: ButtonStyle {
    let fullWidth: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.practiceFonts) private var fonts

    init(fullWidth: Bool = true) { self.fullWidth = fullWidth }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(fonts.text(.semibold))
            .padding(.horizontal, 20)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: fullWidth ? 52 : 44)
            .control(isFilled: true)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// A secondary action: an outlined button.
struct SecondaryButtonStyle: ButtonStyle {
    var fullWidth = true
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.practiceFonts) private var fonts

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(fonts.text(.semibold))
            .padding(.horizontal, 18)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 50)
            .control()
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

/// A round button with an icon, such as Play.
struct RoundButtonStyle: ButtonStyle {
    var isFilled = false
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: size, height: size)
            .control(.circle, isFilled: isFilled)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct EmptyState: View {
    let title: String
    let message: String
    let systemImage: String

    var body: some View {
        ContentUnavailableView {
            Label { Text(title).font(.display(.title2)) } icon: { Image(systemName: systemImage) }
        } description: {
            Text(message)
        }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
    }
}
