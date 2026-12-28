import SwiftUI
import PackKit

/// A collection's picture, an object that stands for it, and the color behind it (HANDOFF.md 7, tokens.json
/// `color.collection`).
struct CollectionArt: Hashable {
    /// The image's name in the asset catalog.
    let image: String
    /// The same in the dark, so text on it is `Theme.inkOnPeach`.
    let background: Color

    private init(_ image: String, _ background: UInt32) {
        self.image = image
        self.background = Theme.dynamic(background, background)
    }

    static func of(_ packID: String?) -> CollectionArt {
        switch packID {
        case "natale": CollectionArt("natale", 0xFBD0DE)
        case "inverno": CollectionArt("inverno", 0xC5E4FB)
        case "primi-passi": CollectionArt("primi-passi", 0xDFD5FA)
        case "vita-quotidiana": CollectionArt("vita-quotidiana", 0xFFF0BF)
        // A newspaper, also for the packs of real news.
        case "cronache", "attualita", "de:nachrichten": CollectionArt("cronache", 0xCFF0DF)
        case "de:weihnachten": CollectionArt("weihnachten", 0xC5E4FB)
        case "de:erste-schritte": CollectionArt("erste-schritte", 0xDFD5FA)
        case "de:alltag": CollectionArt("alltag", 0xCFF0DF)
        case "pasqua": CollectionArt("pasqua", 0xFFF0BF)
        case "de:karneval": CollectionArt("karneval", 0xFFD6CC)
        case "de:ostern": CollectionArt("ostern", 0xCFF0DF)
        // An open book, also for a collection this app doesn't know.
        default: CollectionArt("racconti-brevi", 0xFFD6CC)
        }
    }

    /// Two moments that are part of another collection have a picture of their own.
    static func of(_ feature: TextFeature) -> CollectionArt {
        switch feature.title {
        case "Carnevale": CollectionArt("carnevale", 0xDFD5FA)
        case "Buoni propositi": CollectionArt("buoni-propositi", 0xC5E4FB)
        default: of(feature.pack.id)
        }
    }
}

/// A drawing in a rounded square. What it shows is always said beside it, so VoiceOver skips it.
struct ArtTile: View {
    let image: String
    let size: CGFloat

    init(_ art: CollectionArt, size: CGFloat) {
        image = "Collections/\(art.image)"
        self.size = size
    }

    init(_ face: Face, size: CGFloat) {
        image = "Faces/\(face.rawValue)"
        self.size = size
    }

    var body: some View {
        Image(image)
            .resizable()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24))
            .accessibilityHidden(true)
    }
}

/// The people who speak in a text, or its collection's picture when nobody does.
struct TextArt: View {
    let entry: PackText
    let size: CGFloat
    /// At most this many faces.
    var limit = 2

    var body: some View {
        let faces = entry.faces.prefix(limit)
        HStack(spacing: size * 0.1) {
            if faces.isEmpty {
                ArtTile(.of(entry.pack.id), size: size)
            } else {
                ForEach(Array(faces.enumerated()), id: \.offset) { ArtTile($0.element, size: size) }
            }
        }
    }
}

/// The maestro, who explains and asks.
struct MaestroMark: View {
    let width: CGFloat

    var body: some View {
        Image("Maestro")
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .accessibilityHidden(true)
    }
}

/// The maestro in a square, beside the faces.
struct MaestroTile: View {
    let size: CGFloat

    var body: some View {
        MaestroMark(width: size * 0.8)
            // The tile stays peach in the dark, so the mark stays ink.
            .environment(\.colorScheme, .light)
            .frame(width: size, height: size)
            .background(Theme.highlight, in: RoundedRectangle(cornerRadius: size * 0.24))
    }
}

extension PackText {
    /// The faces of the people who speak in the text, in order of first line.
    var faces: [Face] {
        let speakers = text.speakers ?? []
        let cast = FaceCasting.cast(speakers)
        return speakers.compactMap { cast[$0.name] }
    }
}

extension ReadingText {
    /// The dialogue block a sentence is in.
    func line(of sentenceID: String) -> Block? {
        blocks.first { $0.type == .dialogue && $0.sentences.contains { $0.id == sentenceID } }
    }
}
