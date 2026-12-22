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
                        ShelfRow(title: shelf.pack.title, isNew: new.contains(shelf.id), texts: texts, read: read)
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
            Text("Needs a newer app").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Text("Update the app to read these texts.").font(.subheadline).foregroundStyle(.secondary)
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
                    Text(target: shelf.pack.title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 12)], alignment: .leading, spacing: 12) {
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
    let title: String
    let isNew: Bool
    let texts: [PackText]
    let read: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(target: title).font(.title3.bold())
                if isNew { Text("New").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 20)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(texts) { TextCover(entry: $0, isRead: read.contains($0.id)) }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

/// A text as its first sentence on its collection's colour, with its title, its level and a check once read.
struct TextCover: View {
    let entry: PackText
    let isRead: Bool
    /// In a grid, instead of a row's fixed width.
    var fillsWidth = false
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 272
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 148

    var body: some View {
        NavigationLink(value: Route.page(entry.id)) {
            VStack(alignment: .leading, spacing: 8) {
                Text(target: model.opening(of: entry))
                    .font(.system(.body, design: .serif))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 6) {
                    Text("\(Text(target: entry.text.title)), \(entry.level)\(note)")
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if isRead {
                        Image(systemName: "checkmark").font(.subheadline.weight(.bold)).accessibilityLabel("Read")
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(width: fillsWidth ? nil : width, height: height, alignment: .leading)
            .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
            .background(CollectionColors.of(entry.pack.id).fill, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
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
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? Theme.background : Color.secondary)
                .padding(.horizontal, 14)
                .frame(minWidth: 48, minHeight: 44)
                .background(isSelected ? Theme.ink : Color.clear, in: Capsule())
                .contentShape(Capsule())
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
