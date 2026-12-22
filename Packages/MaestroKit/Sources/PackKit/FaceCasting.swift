/// The faces the app draws for the people in its texts (HANDOFF.md 7). Each has an image of its name.
public enum Face: String, CaseIterable, Sendable, Hashable {
    case nonno, nonna, padre, madre, giulia, luca, sara, davide, elisa, giorgio

    public var gender: SpeakerGender {
        switch self {
        case .nonno, .padre, .luca, .davide, .giorgio: .male
        case .nonna, .madre, .giulia, .sara, .elisa: .female
        }
    }
}

/// Who gets which face. A family word or the name of someone who comes back in several texts always gets
/// the same face. Everyone else gets one of their gender that the text doesn't use yet, picked by their
/// name, so that every device draws the same person.
public enum FaceCasting {
    private static let known: [String: Face] = [
        "nonno": .nonno, "nonna": .nonna, "padre": .padre, "papà": .padre, "babbo": .padre, "madre": .madre, "mamma": .madre,
        "giulia": .giulia, "luca": .luca, "sara": .sara, "davide": .davide, "elisa": .elisa, "giorgio": .giorgio,
        "opa": .nonno, "großvater": .nonno, "oma": .nonna, "großmutter": .nonna, "vater": .padre, "papa": .padre,
        "mutter": .madre, "mama": .madre,
        "lena": .elisa, "jonas": .davide, "max": .luca, "mia": .giulia, "mädchen": .giulia, "sofia": .sara, "tom": .giorgio,
    ]

    /// For people the list above doesn't know, before the parents' and grandparents' faces.
    private static let anyone: [Face] = [.sara, .davide, .elisa, .giorgio, .giulia, .luca]

    /// A face for each speaker, keyed by name, given in order of first line. Two speakers share a face only
    /// when a text has more people of a gender than there are faces for.
    public static func cast(_ speakers: [Speaker]) -> [String: Face] {
        var faces: [String: Face] = [:]
        for speaker in speakers where faces[speaker.name] == nil {
            if let face = known[speaker.name.lowercased()], !faces.values.contains(face) { faces[speaker.name] = face }
        }
        for speaker in speakers where faces[speaker.name] == nil {
            let taken = Set(faces.values)
            func fits(_ face: Face) -> Bool { speaker.speakerGender == nil || face.gender == speaker.speakerGender }
            let free = [anyone, Face.allCases].lazy.map { $0.filter { fits($0) && !taken.contains($0) } }.first { !$0.isEmpty }
            let pool = free ?? Face.allCases.filter(fits)
            let number = speaker.name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
            faces[speaker.name] = pool[number % pool.count]
        }
        return faces
    }
}
