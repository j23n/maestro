import SwiftUI

/// Practise's text sizes (HANDOFF.md 3.9). They grow from the reader's, so a sentence is never smaller in a
/// drill than in the text, and follow the learner's text size and the system's. Outside Practise, where
/// nothing sets a size, they are the system's text styles.
struct PracticeFonts {
    /// The reader's text size.
    var size: CGFloat?

    // The language the learner reads.

    /// A comprehension question.
    var question: Font { reading(1.45, .title) }
    /// The sentence a drill is about.
    var sentence: Font { reading(1.15, .title2) }
    /// Answers: options, tiles and what the learner types.
    var answer: Font { reading(1.05, .title3) }
    /// Everything else: a conversation's lines, a table's forms.
    var line: Font { reading(1, .body) }

    // English.

    /// A part's name.
    var title: Font { display(1.3, .title2) }
    /// The title of a rule, or of a section of it.
    var heading: Font { display(1.15, .title3) }
    func text(_ weight: Font.Weight = .regular) -> Font { ui(0.9, .body, weight) }
    /// A prompt, a cue or a translation.
    func label(_ weight: Font.Weight = .regular) -> Font { ui(0.8, .subheadline, weight) }
    /// Above a few lines, such as "In this text", and in a table's first row and column.
    var smallLabel: Font { ui(0.75, .footnote, .semibold) }

    private func reading(_ scale: CGFloat, _ style: Font.TextStyle) -> Font {
        size.map { Theme.readingFont(size: $0 * scale) } ?? Font.reading(style)
    }

    private func display(_ scale: CGFloat, _ style: Font.TextStyle) -> Font {
        size.map { Font.display(fixedSize: $0 * scale) } ?? Font.display(style)
    }

    private func ui(_ scale: CGFloat, _ style: Font.TextStyle, _ weight: Font.Weight) -> Font {
        size.map { Font.ui(size: $0 * scale, weight) } ?? Font.ui(style, weight)
    }
}

extension EnvironmentValues {
    @Entry var practiceFonts = PracticeFonts()
}

extension View {
    /// Gives a page Practise's text sizes.
    func practiceFonts() -> some View { modifier(SetPracticeFonts()) }
}

private struct SetPracticeFonts: ViewModifier {
    @Environment(Preferences.self) private var prefs
    @ScaledMetric(relativeTo: .body) private var systemScale: CGFloat = 1
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var isRegular: Bool { sizeClass == .regular }
    #else
    private let isRegular = true
    #endif

    func body(content: Content) -> some View {
        let fonts = PracticeFonts(size: Theme.readingSize(regular: isRegular, scale: prefs.textScale) * systemScale)
        content.environment(\.practiceFonts, fonts).font(fonts.text())
    }
}
