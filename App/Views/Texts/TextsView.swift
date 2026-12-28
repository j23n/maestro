import SwiftData
import SwiftUI
import LanguageCore
import PackKit

/// The library (HANDOFF.md 3.5): every text once, in its collection's row, at the learner's level until they pick another.
struct TextsView: View {
    @Environment(AppModel.self) private var model
    @Query private var progress: [TextProgress]

    var body: some View {
        let read = progress.finishedTexts
        let new = model.newTexts(opened: Set(progress.map(\.textID)))
        let level = model.shownLevel(among: model.library.entries)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    PageTitle("Texts").padding(.horizontal, 20)
                    LevelFilter(levels: model.library.entries.levels, selected: level) { model.showLevel($0) }
                        .contentMargins(.horizontal, 20, for: .scrollContent)
                }
                if model.library.entries.isEmpty {
                    EmptyState(title: "No texts yet",
                               message: "This build has no text packs.",
                               systemImage: "books.vertical")
                }
                ForEach(model.library.shelves(read: read)) { shelf in
                    let texts = shelf.texts.at(level)
                    if !texts.isEmpty {
                        ShelfRow(pack: shelf.pack, texts: texts, read: read, new: new)
                    }
                }
                let locked = model.library.needsUpdate.at(level)
                if !locked.isEmpty { needsNewerApp(locked) }
            }
            .padding(.vertical, 16)
        }
        .accessibilityIdentifier("texts")
        .background(Theme.background)
        .ownTitle(Text("Texts"))
    }

    private func needsNewerApp(_ texts: [PackText]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Needs a newer app")
            Text("Update the app to read these texts.").font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
            ForEach(texts) { entry in
                Text("\(Text(target: entry.text.title)), \(entry.level)")
            }
        }
        .padding(.horizontal, 20)
    }
}

/// One collection of the library (the sidebar on the iPad and the Mac).
struct CollectionView: View {
    let packID: String
    @Environment(AppModel.self) private var model
    @Query private var progress: [TextProgress]
    /// Opened with every level, until the learner picks one here.
    @State private var showsAll: Bool

    init(packID: String, allLevels: Bool = false) {
        self.packID = packID
        _showsAll = State(initialValue: allLevels)
    }

    var body: some View {
        let read = progress.finishedTexts
        let new = model.newTexts(opened: Set(progress.map(\.textID)))
        if let shelf = model.library.shelves(read: read).first(where: { $0.id == packID }) {
            let level = showsAll ? nil : model.shownLevel(among: shelf.texts)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 14) {
                        ArtTile(.of(shelf.id), size: 52)
                        Text(target: shelf.pack.title).font(.display(.largeTitle)).accessibilityAddTraits(.isHeader)
                    }
                    LevelFilter(levels: shelf.texts.levels, selected: level) {
                        showsAll = false
                        model.showLevel($0)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 16, alignment: .top)], alignment: .leading, spacing: 22) {
                        ForEach(shelf.texts.at(level)) { TextCover(entry: $0, isRead: read.contains($0.id), isNew: new.contains($0.id), fillsWidth: true) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .background(Theme.background)
            .ownTitle(Text(target: shelf.pack.title))
        } else {
            EmptyState(title: "Collection not available", message: "It isn't in the packs on this device.",
                       systemImage: "books.vertical")
        }
    }
}

private struct ShelfRow: View {
    let pack: PackManifest
    let texts: [PackText]
    let read: Set<String>
    let new: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ArtTile(.of(pack.id), size: 36)
                SectionTitle(target: pack.title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(texts) { TextCover(entry: $0, isRead: read.contains($0.id), isNew: new.contains($0.id)) }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

/// A text as the people who speak in it, with its title and level below a check once read, and New until opened.
struct TextCover: View {
    let entry: PackText
    let isRead: Bool
    /// Released since the learner started, and not opened yet.
    let isNew: Bool
    /// In a grid, instead of a row's fixed width.
    var fillsWidth = false
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 168

    var body: some View {
        NavigationLink(value: Route.page(entry.id)) {
            VStack(alignment: .leading, spacing: 9) {
                TextArt(entry: entry, size: 68)
                    .frame(maxWidth: .infinity, minHeight: 116)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
                    .overlay(alignment: .topTrailing) {
                        if isRead {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .frame(width: 26, height: 26)
                                .control(.circle, isFilled: true)
                                .padding(8)
                                .accessibilityLabel("Read")
                        } else if isNew {
                            Tag(text: "New", colors: Theme.Pair(Theme.background, Theme.ink)).padding(8)
                        }
                    }
                Text("\(Text(target: entry.text.title).font(.ui(.subheadline, .semibold))), \(entry.level)\(note)")
                    .font(.ui(.subheadline))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
            }
            .foregroundStyle(Theme.ink)
            .frame(width: fillsWidth ? nil : width, alignment: .leading)
            .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cover.\(entry.id)")
    }

    /// A text no native speaker has reviewed yet, or one that only builds for testing hold.
    private var note: String {
        (entry.text.isDraft ? ", draft" : "") + (entry.text.isReleased ? "" : ", unreleased")
    }
}

/// All and the levels there are texts at. Nothing to pick from hides it.
private struct LevelFilter: View {
    let levels: [Level]
    let selected: Level?
    let choose: (Level?) -> Void

    var body: some View {
        if levels.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    choice(nil, "All")
                    ForEach(levels, id: \.self) { choice($0, $0.rawValue) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Level")
        }
    }

    private func choice(_ value: Level?, _ title: String) -> some View {
        let isSelected = selected == value
        return Button { choose(value) } label: {
            ChoiceLabel(title: title, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.map { "\($0.rawValue), \($0.name)" } ?? "All levels")
        .accessibilityIdentifier("level.\(title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension [TextProgress] {
    /// The texts read to the end.
    var finishedTexts: Set<String> { Set(filter { $0.finishedAt != nil }.map(\.textID)) }
}
