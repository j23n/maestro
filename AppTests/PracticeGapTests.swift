import SwiftUI
import Testing
@testable import Maestro

/// The gap in a drill's sentence, drawn at every width a line can have, and as VoiceOver says it.
@MainActor @Suite struct PracticeGapTests {
    @Test func isDrawnWhereverTheLineEnds() throws {
        let sentence = PracticeText.gapped(before: "Ho preso la borsa e sono ", filled: nil, after: " al mercato.")
        let whole = try drawn(sentence, width: 900)
        #expect(whole.fill > 0 && whole.underline > 0)
        for width in stride(from: 160, through: 500, by: 5) {
            let gap = try drawn(sentence, width: CGFloat(width))
            #expect(Double(gap.fill) > Double(whole.fill) * 0.8, "The gap is cut off in a line \(width) points wide")
            #expect(Double(gap.underline) > Double(whole.underline) * 0.8, "No underline in a line \(width) points wide")
        }
    }

    @Test(arguments: [
        ("Ho preso la borsa e sono ", " al mercato.", "Ho preso la borsa e sono blank al mercato."),
        ("Partimmo all'", ".", "Partimmo all' blank."),
        ("", " io.", "blank io."),
        ("Parl", "o italiano.", "Parl blank o italiano."),
    ])
    func isSpokenAsBlank(before: String, after: String, spoken: String) {
        let sentence = PracticeText.spoken(before: before, after: after)
        #expect(String(sentence.characters) == spoken)
        let english = sentence.runs.filter { $0.languageIdentifier == "en-US" }.map { String(sentence[$0.range].characters) }
        #expect(english == ["blank"], "The rest of the sentence keeps the voice of its own language")
    }

    /// How many pixels the gap's fill and its underline take. The words are clear, so nothing else is drawn.
    private func drawn(_ sentence: AttributedString, width: CGFloat) throws -> (fill: Int, underline: Int) {
        let renderer = ImageRenderer(content: Text(sentence)
            .font(Theme.readingFont(size: 20))
            .foregroundStyle(.clear)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
            .environment(\.colorScheme, .light))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let opaque = stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0 + 3] > 200 }
        let dark = opaque.count { pixels[$0] < 150 }
        return (opaque.count - dark, dark)
    }
}
