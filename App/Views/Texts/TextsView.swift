import SwiftData
import SwiftUI
import LanguageCore
import PackKit

/// The library (HANDOFF.md 3.5): every text once, in its collection's row, with a level filter.
struct TextsView: View {
    @Environment(AppModel.self) private var model
    @Query private var progress: [TextProgress]
    @State private var level: Level?

    var body: some View {
        let read = progress.finishedTexts
        let new = model.newCollections(opened: Set(progress.map(\.textID)))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    PageTitle("Texts").padding(.horizontal, 20)
                    if !model.library.entries.isEmpty { LevelFilter(level: $level) }
                }
                if model.library.entries.isEmpty {
                    EmptyState(title: "No texts yet",
                               message: "This build has no text packs. Run make content to build the starter texts.",
                               systemImage: "books.vertical")
                }
                ForEach(model.library.shelves(read: read)) { shelf in
                    let texts = shelf.texts.filter { level == nil || $0.level == level?.rawValue }
                    if !texts.isEmpty {
                        ShelfRow(pack: shelf.pack, isNew: new.contains(shelf.id), texts: texts, read: read)
                    }
                }
                let locked = model.library.needsUpdate.filter { level == nil || $0.level == level?.rawValue }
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

    var body: some View {
        let read = progress.finishedTexts
        if let shelf = model.library.shelves(read: read).first(where: { $0.id == packID }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 14) {
                        ArtTile(.of(shelf.id), size: 52)
                        Text(target: shelf.pack.title).font(.display(.largeTitle)).accessibilityAddTraits(.isHeader)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 16, alignment: .top)], alignment: .leading, spacing: 22) {
                        ForEach(shelf.texts) { TextCover(entry: $0, isRead: read.contains($0.id), fillsWidth: true) }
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
    let isNew: Bool
    let texts: [PackText]
    let read: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ArtTile(.of(pack.id), size: 36)
                SectionTitle(target: pack.title)
                Spacer(minLength: 0)
                if isNew { Tag(text: "New", colors: Theme.tag) }
            }
            .padding(.horizontal, 20)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(texts) { TextCover(entry: $0, isRead: read.contains($0.id)) }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

/// A text as the people who speak in it, with its title and level below and a check once read.
struct TextCover: View {
    let entry: PackText
    let isRead: Bool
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

private struct LevelFilter: View {
    @Binding var level: Level?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                choice(nil, "All")
                ForEach(Level.allCases, id: \.self) { choice($0, $0.rawValue) }
            }
            .padding(.horizontal, 12)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Level")
    }

    private func choice(_ value: Level?, _ title: String) -> some View {
        let isSelected = level == value
        return Button { level = value } label: {
            // The picked level has an edge as well as the peach.
            let text = Text(title).font(.ui(.subheadline, .semibold)).padding(.horizontal, 14).frame(minWidth: 48, minHeight: 44)
            if isSelected {
                text.control(isFilled: true)
            } else {
                text.foregroundStyle(Theme.secondary).contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.map { "\($0.rawValue), \($0.name)" } ?? "All levels")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension [TextProgress] {
    /// The texts read to the end.
    var finishedTexts: Set<String> { Set(filter { $0.finishedAt != nil }.map(\.textID)) }
}
