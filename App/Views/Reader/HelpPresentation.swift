import SwiftUI

/// Where tapped-word help appears, in the reader, on the reference pages and in Talk: a sheet on the iPhone (and
/// the iPad in compact width), a card beside the word on the iPad and the Mac.
///
/// The card lies over the page, so the text never moves, and the words around it stay tappable: tapping
/// another one moves the card there. A system popover can't do that, because the tap that closes it is
/// lost on the iPad. The card has no NavigationStack of its own: help's links push onto the page's stack, and Back
/// returns to the open card. The sheet is a separate presentation, so it has a stack of its own.
struct HelpPresentation: ViewModifier {
    @Binding var isPresented: Bool
    let help: HelpContent?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var inCard: Bool { sizeClass == .regular }
    #else
    private let inCard = true
    #endif

    func body(content: Content) -> some View {
        content
            // A tap beside the card closes it. Words and buttons take their own taps first.
            .gesture(TapGesture().onEnded { isPresented = false }, isEnabled: isPresented && inCard)
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                if inCard, isPresented, let help {
                    GeometryReader { page in
                        HelpCard(help: help, word: TappedWord.frame(in: layouts, on: page), page: page.size) {
                            isPresented = false
                        }
                        .id(help.id)
                    }
                }
            }
            #if os(iOS)
            .sheet(isPresented: sheet) {
                NavigationStack {
                    if let help {
                        HelpView(help: help, inSheet: true) { isPresented = false }.background(Theme.background).withRoutes()
                    }
                }
                .appType()
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.background)
            }
            #endif
    }

    #if os(iOS)
    /// Closes help only in compact width, so that the sheet going away in a wider window leaves help open for the card.
    private var sheet: Binding<Bool> {
        let shown = $isPresented, compact = !inCard
        return Binding(get: { shown.wrappedValue && compact },
                       set: { if $0 || compact { shown.wrappedValue = $0 } })
    }
    #endif
}

/// Marks the word help was opened for, so that the card finds where it is on the page.
struct TappedWord: TextAttribute {
    /// The marked word's frame on the page; nil when none of its texts has one.
    static func frame(in texts: Text.LayoutKey.Value, on page: GeometryProxy) -> CGRect? {
        for text in texts {
            var frame: CGRect?
            for line in text.layout {
                for run in line where run[TappedWord.self] != nil {
                    let part = run.typographicBounds.rect
                    frame = frame?.union(part) ?? part
                }
            }
            if let frame {
                let origin = page[text.origin]
                return frame.offsetBy(dx: origin.x, dy: origin.y)
            }
        }
        return nil
    }
}

extension Text {
    /// The string, with the word help is open for marked as the `TappedWord`.
    init(_ string: AttributedString, tapped: Range<AttributedString.Index>?) {
        guard let tapped else {
            self.init(string)
            return
        }
        let before = Text(AttributedString(string[string.startIndex..<tapped.lowerBound]))
        let word = Text(AttributedString(string[tapped])).customAttribute(TappedWord())
        let after = Text(AttributedString(string[tapped.upperBound..<string.endIndex]))
        self.init("\(before)\(word)\(after)")
    }
}

/// Help on a card beside its word. It is placed when it opens and then scrolls with the text.
private struct HelpCard: View {
    let help: HelpContent
    /// Where the word is now.
    let word: CGRect
    let page: CGSize
    let close: () -> Void
    /// Where the word was when the card was placed.
    @State private var placedFor: CGRect?

    init(help: HelpContent, word: CGRect?, page: CGSize, close: @escaping () -> Void) {
        self.help = help
        // Without its word, the card is at the bottom of the page.
        self.word = word ?? CGRect(x: page.width / 2, y: page.height, width: 0, height: 0)
        self.page = page
        self.close = close
    }

    /// Changes when the page is laid out anew, but not when it scrolls.
    private struct Spot: Equatable {
        let x: CGFloat
        let width: CGFloat
        let page: CGSize
    }

    var body: some View {
        let placedFor = placedFor ?? word
        let shape = RoundedRectangle(cornerRadius: 16)
        BesideWord(word: placedFor) {
            HelpView(help: help, close: close)
                .scrollBounceBehavior(.basedOnSize)
                .background(Theme.background)
                .clipShape(shape)
                .overlay { shape.strokeBorder(Theme.outline, lineWidth: 1).allowsHitTesting(false) }
                .contentShape(shape)
                .shadow(color: Theme.shadow.opacity(0.25), radius: 16, y: 6)
                .accessibilityAction(.escape, close)
        }
        .offset(y: word.minY - placedFor.minY)
        .onChange(of: Spot(x: word.minX.rounded(), width: word.width.rounded(), page: page), initial: true) {
            self.placedFor = word
        }
    }
}

/// Lays a card out on a page beside a word (`HelpPlacement`).
private struct BesideWord: Layout {
    let word: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = HelpPlacement.width(on: bounds.size)
        for card in subviews {
            let height = card.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            let frame = HelpPlacement.frame(beside: word, on: bounds.size, height: height)
            card.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }
}

/// Where the help card goes: below its word when it fits there, else above it, else on the side with more room, where
/// it scrolls. It never covers the word's line.
enum HelpPlacement {
    /// Between the card and its word, and between the card and the page's edge.
    static let gap: CGFloat = 8
    static let margin: CGFloat = 12

    static func width(on page: CGSize) -> CGFloat { max(0, min(380, page.width - 2 * margin)) }

    /// `fullHeight` is the card's height with all of its content.
    static func frame(beside word: CGRect, on page: CGSize, height fullHeight: CGFloat) -> CGRect {
        // A word that is scrolled off the page counts as being at its edge.
        let top = min(max(word.minY, 0), page.height), bottom = min(max(word.maxY, 0), page.height)
        let above = max(0, top - gap - margin), below = max(0, page.height - bottom - gap - margin)
        let isBelow = fullHeight <= below || (fullHeight > above && below >= above)
        let width = Self.width(on: page), height = min(fullHeight, isBelow ? below : above)
        return CGRect(x: max(margin, min(word.midX - width / 2, page.width - margin - width)),
                      y: isBelow ? bottom + gap : top - gap - height,
                      width: width, height: height)
    }
}
