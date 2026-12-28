import Foundation
import Testing
@testable import PackKit

@Suite struct FaceCastingTests {
    @Test func familyWordsAndRecurringNamesKeepTheirFace() {
        let tombola = FaceCasting.cast([Speaker(name: "Nonno", gender: "m"), Speaker(name: "Giulia", gender: "f"),
                                        Speaker(name: "Luca", gender: "m"), Speaker(name: "Nonna", gender: "f")])
        #expect(tombola == ["Nonno": .nonno, "Giulia": .giulia, "Luca": .luca, "Nonna": .nonna])
        let german = FaceCasting.cast([Speaker(name: "Oma", gender: "f"), Speaker(name: "Lena", gender: "f")])
        #expect(german == ["Oma": .nonna, "Lena": .elisa])
    }

    @Test func strangersGetAFaceOfTheirGenderThatNobodyHas() {
        // Known names come first, whatever the order of the lines.
        let faces = FaceCasting.cast([Speaker(name: "Chiara", gender: "f"), Speaker(name: "Sara", gender: "f"),
                                      Speaker(name: "Barista", gender: "m")])
        #expect(faces["Sara"] == .sara)
        #expect(faces["Chiara"]?.gender == .female && faces["Chiara"] != .sara)
        #expect(faces["Barista"]?.gender == .male)
    }

    @Test func theSameNameGetsTheSameFaceInAnotherText() {
        let marta = Speaker(name: "Marta", gender: "f")
        #expect(FaceCasting.cast([marta])["Marta"] == FaceCasting.cast([Speaker(name: "Barista", gender: "m"), marta])["Marta"])
    }

    @Test func aCrowdSharesFacesOnlyOnceTheyRunOut() {
        let women = (1...7).map { Speaker(name: "Donna \($0)", gender: "f") }
        #expect(Set(FaceCasting.cast(Array(women.prefix(5))).values).count == 5)
        let faces = FaceCasting.cast(women)
        #expect(faces.count == 7 && faces.values.allSatisfy { $0.gender == .female })
    }

    @Test func aSpeakerWithoutAGenderStillGetsAFace() {
        #expect(FaceCasting.cast([Speaker(name: "Voce", gender: nil)]).count == 1)
        #expect(FaceCasting.cast([]).isEmpty)
    }

    @Test func aTextListsItsSpeakersOnce() throws {
        func block(_ type: String, _ speaker: String?) -> String {
            #"{"type":"\#(type)","text":"x","sentences":[]"# + (speaker.map { #","speaker":"\#($0)","gender":"f""# } ?? "") + "}"
        }
        let blocks = [block("prose", nil), block("dialogue", "Sara"), block("dialogue", "Anna"), block("dialogue", "Sara")]
        let json = #"{"id":"t","title":"T","level":"A1","collection":"c","questions":[],"blocks":[\#(blocks.joined(separator: ","))]}"#
        let text = try JSONDecoder().decode(ReadingText.self, from: Data(json.utf8))
        #expect(text.speakers == [Speaker(name: "Sara", gender: "f"), Speaker(name: "Anna", gender: "f")])
    }
}
