import CoreText
import SwiftUI

/// The app's type (HANDOFF.md 7): Young Serif for titles, Figtree for the interface and New York for everything in
/// the language the learner reads. All of it follows Dynamic Type.
extension Font {
    /// The interface's font.
    static func ui(_ style: TextStyle, _ weight: Weight = .regular) -> Font {
        custom(figtree(weight), size: AppFonts.size(style), relativeTo: style)
    }

    /// The interface's font at a size that already follows the system's text size.
    static func ui(size: CGFloat, _ weight: Weight = .regular) -> Font {
        custom(figtree(weight), fixedSize: size)
    }

    private static func figtree(_ weight: Weight) -> String {
        switch weight {
        case .medium: "Figtree-Medium"
        case .semibold: "Figtree-SemiBold"
        case .bold, .heavy, .black: "Figtree-Bold"
        default: "Figtree-Regular"
        }
    }

    /// A title's font.
    static func display(_ style: TextStyle) -> Font {
        let size: CGFloat = switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 24
        default: 21
        }
        return display(size: size, relativeTo: style)
    }

    /// A title's font at a size that already follows the system's text size.
    static func display(fixedSize: CGFloat) -> Font { custom("YoungSerif-Regular", fixedSize: fixedSize) }

    static func display(size: CGFloat, relativeTo style: TextStyle) -> Font {
        custom("YoungSerif-Regular", size: size, relativeTo: style)
    }

    /// The font of the language the learner reads.
    static func reading(_ style: TextStyle, _ weight: Weight = .regular) -> Font {
        system(style, design: .serif, weight: weight)
    }
}

enum AppFonts {
    /// Makes the bundled fonts available. Call it before the first window opens.
    @MainActor static func register() {
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        #if os(iOS)
        // SwiftUI has no font for a navigation bar's title.
        let bar = UINavigationBar.appearance()
        let ink = UIColor(Theme.ink)
        if let title = UIFont(name: "Figtree-SemiBold", size: 17) {
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: title), .foregroundColor: ink]
        }
        if let title = UIFont(name: "YoungSerif-Regular", size: 34) {
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: title), .foregroundColor: ink]
        }
        #endif
    }

    /// The system's size for a text style, at the default text size.
    static func size(_ style: Font.TextStyle) -> CGFloat {
        #if os(macOS)
        switch style {
        case .largeTitle: 26
        case .title: 22
        case .title2: 17
        case .title3: 15
        case .callout: 12
        case .subheadline: 12
        case .footnote, .caption, .caption2: 11
        default: 13
        }
        #else
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
        #endif
    }
}
