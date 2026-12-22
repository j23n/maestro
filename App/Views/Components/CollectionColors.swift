import SwiftUI

/// A collection's colour (HANDOFF.md 7, tokens.json `color.collection`): a text's cover, its page's header,
/// its drills and its cards use it.
struct CollectionColors {
    /// Behind white text.
    let fill: Color
    /// Behind ink: a selected word, a right answer.
    let tint: Color
    /// For text on the page's background, such as a speaker's name.
    let text: Color

    private init(_ fill: UInt32, tint: UInt32, textDark: UInt32) {
        self.fill = Theme.dynamic(fill, fill)
        self.tint = Theme.dynamic(tint, fill)
        text = Theme.dynamic(fill, textDark)
    }

    static let natale = CollectionColors(0x1F4D3A, tint: 0xE3EEE7, textDark: 0x9CCDB5)
    static let inverno = CollectionColors(0x2B4A73, tint: 0xE4EAF3, textDark: 0xA9C2E8)
    static let raccontiBrevi = CollectionColors(0x6B2438, tint: 0xF3E6E9, textDark: 0xE5A9B8)
    static let vitaQuotidiana = CollectionColors(0x7F4C0D, tint: 0xF6ECDD, textDark: 0xE6BD82)
    static let primiPassi = CollectionColors(0x3C3A78, tint: 0xE8E7F3, textDark: 0xBDBAF2)
    /// Also for a collection this app doesn't know.
    static let cronache = CollectionColors(0x3A3D42, tint: 0xECEDEF, textDark: 0xC3C6CC)

    /// - Parameter packID: the collection's pack. A German collection has its Italian counterpart's colour.
    static func of(_ packID: String?) -> CollectionColors {
        switch packID {
        case "natale", "de:weihnachten": natale
        case "inverno": inverno
        case "racconti-brevi": raccontiBrevi
        case "vita-quotidiana", "de:alltag": vitaQuotidiana
        case "primi-passi", "de:erste-schritte": primiPassi
        default: cronache
        }
    }
}

extension EnvironmentValues {
    /// The colours of the text on screen.
    @Entry var collectionColors = CollectionColors.cronache
}

extension AppModel {
    /// The colours of a text's collection.
    func colors(of textID: String) -> CollectionColors {
        CollectionColors.of(library.entry(for: textID)?.pack.id)
    }
}
