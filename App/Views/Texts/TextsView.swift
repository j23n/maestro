import SwiftData
import SwiftUI
import LanguageCore
import PackKit

/// The library (HANDOFF.md 3.5): a search and filters, then what is on, what is new, the topics and the collections.
/// Once the learner looks for something, the texts that fit take their place.
struct TextsView: View {
    @Environment(AppModel.self) private var model
    @Query private var progress: [TextProgress]
    @State private var filter = TextFilter()
    @State private var width: CGFloat = 0
    @State private var showsAllFeatures = false
    @ScaledMetric(relativeTo: .body) private var topicWidth: CGFloat = 150
    @ScaledMetric(relativeTo: .body) private var collectionWidth: CGFloat = 160
    @ScaledMetric(relativeTo: .body) private var featureWidth: CGFloat = 330

    private var isWide: Bool { width >= 700 }

    var body: some View {
        let read = progress.finishedTexts
        let new = model.newTexts(opened: Set(progress.map(\.textID)))
        let shelves = model.library.shelves(read: read)
        let all = shelves.flatMap(\.texts)
        let level = model.shownLevel(among: all)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    header.padding(.horizontal, 20)
                    if !all.isEmpty { filters(levels: all.levels, level: level) }
                }
                if all.isEmpty {
                    EmptyState(title: "No texts yet",
                               message: "This build has no text packs.",
                               systemImage: "books.vertical")
                } else if filter.isEmpty {
                    let texts = all.at(level)
                    onNow(read: read)
                    toRead(texts, new: new, read: read)
                    topics(texts)
                    collections(shelves, level: level)
                } else {
                    results(filter.apply(to: all, new: new, read: read), level: level, new: new, read: read)
                }
                let locked = model.library.needsUpdate.at(level)
                if !locked.isEmpty { needsNewerApp(locked) }
            }
            .padding(.vertical, 16)
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityIdentifier("texts")
        .background(Theme.background)
        .ownTitle(Text("Texts"))
        // The other language has topics and texts of its own.
        .onChange(of: model.language) { filter = TextFilter() }
    }

    // MARK: Search and filters

    @ViewBuilder private var header: some View {
        let search = SearchField(prompt: "Titles and topics", query: $filter.query, identifier: "texts.search")
        if isWide {
            HStack(spacing: 16) {
                PageTitle("Texts")
                Spacer(minLength: 0)
                search.frame(maxWidth: 300)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                PageTitle("Texts")
                search
            }
        }
    }

    private func filters(levels: [Level], level: Level?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if levels.count > 1 { LevelMenu(levels: levels, selected: level) { model.showLevel($0) } }
                if let topic = filter.topic {
                    FilterChip(title: topic.capitalized, isSelected: true) { filter.topic = nil }
                }
                ForEach(TextFilter.Kind.allCases, id: \.self) { kind in
                    let isSelected = filter.kinds.contains(kind)
                    FilterChip(title: kind.rawValue, isSelected: isSelected) {
                        if isSelected { filter.kinds.remove(kind) } else { filter.kinds.insert(kind) }
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func results(_ found: [PackText], level: Level?, new: Set<String>, read: Set<String>) -> some View {
        let shown = found.at(level), others = found.count - shown.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle(shown.isEmpty ? "No texts" : shown.count == 1 ? "1 text" : "\(shown.count) texts")
                Spacer(minLength: 12)
                Button { filter = TextFilter() } label: { LinkLabel("Show everything") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("texts.clear")
            }
            TextGrid(items: shown) { TextRow(entry: $0, reason: new.contains($0.id) ? Text("New") : nil, isRead: read.contains($0.id)) }
            if others > 0 {
                Button(others == 1 ? "Show 1 text at another level" : "Show \(others) texts at other levels") { model.showLevel(nil) }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: false))
                    .padding(.top, 8)
                    .accessibilityIdentifier("texts.otherLevels")
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: Everything

    @ViewBuilder private func onNow(read: Set<String>) -> some View {
        let features = model.library.onNow(read: read)
        if !features.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle("On now")
                    Spacer(minLength: 12)
                    // On the iPhone the rest is to the side.
                    if isWide && features.count > Self.shownFeatures {
                        Button { showsAllFeatures.toggle() } label: { LinkLabel(showsAllFeatures ? "Show fewer" : "All \(features.count)") }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("texts.allFeatures")
                    }
                }
                .padding(.horizontal, 20)
                if isWide || features.count == 1 {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: min(featureWidth, max(width - 40, 1))), spacing: 14, alignment: .top)], spacing: 14) {
                        ForEach(isWide && !showsAllFeatures ? Array(features.prefix(Self.shownFeatures)) : features) { FeatureCard(feature: $0) }
                    }
                    .padding(.horizontal, 20)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            // The next one shows at the edge.
                            ForEach(features) { FeatureCard(feature: $0).frame(width: max(width - 72, 200)) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, 20, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                }
            }
        }
    }

    /// The new texts whose time it is, or without any the ones left to read.
    @ViewBuilder private func toRead(_ texts: [PackText], new: Set<String>, read: Set<String>) -> some View {
        let fresh = texts.filter { new.contains($0.id) }
        let kind: TextFilter.Kind = fresh.isEmpty ? .unread : .new
        // An Easter text can wait until spring.
        let found = fresh.isEmpty ? texts.filter { !read.contains($0.id) && ($0.text.window == nil || $0.text.featureWindow?.contains(.now) == true) } : fresh
        if !found.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    SectionTitle(fresh.isEmpty ? "Not read yet" : "New for you")
                    Spacer(minLength: 12)
                    if found.count > Self.shownTexts {
                        Button { filter.kinds = [kind] } label: { LinkLabel(fresh.isEmpty ? "All" : "All \(found.count)") }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("texts.all")
                    }
                }
                TextGrid(items: Array(found.prefix(Self.shownTexts))) { TextRow(entry: $0) }
            }
            .padding(.horizontal, 20)
        }
    }

    private static let shownTexts = 4
    /// More of them would push the new texts off a wide page.
    private static let shownFeatures = 4

    @ViewBuilder private func topics(_ texts: [PackText]) -> some View {
        let topics = texts.topicCounts.filter { $0.count > 1 }.prefix(isWide ? 8 : 6)
        if !topics.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Topics")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: topicWidth), spacing: 10)], spacing: 10) {
                    ForEach(topics, id: \.topic) { topic, count in
                        Button { filter.topic = topic } label: {
                            HStack {
                                Text(topic.capitalized).font(.ui(.body, .semibold))
                                Spacer(minLength: 8)
                                Text("\(count)").foregroundStyle(Theme.secondary)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                            .contentShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(topic.capitalized), \(count) texts")
                        .accessibilityIdentifier("topic.\(topic)")
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func collections(_ shelves: [PackShelf], level: Level?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Collections")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: collectionWidth), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 12) {
                ForEach(shelves) { shelf in
                    let count = shelf.texts.at(level).count
                    NavigationLink(value: Route.collection(shelf.id, allLevels: count == 0)) {
                        HStack(spacing: 12) {
                            ArtTile(.of(shelf.id), size: 48)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(target: shelf.pack.title).font(.ui(.subheadline, .semibold))
                                Text(count == 0 ? "Other levels" : level.map { "\(count) at \($0.rawValue)" } ?? (count == 1 ? "1 text" : "\(count) texts"))
                                    .font(.ui(.footnote))
                                    .foregroundStyle(Theme.secondary)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 56)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("collection.\(shelf.id)")
                }
            }
        }
        .padding(.horizontal, 20)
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

/// A moment of the year or a story from the news, on its collection's color.
private struct FeatureCard: View {
    let feature: TextFeature
    @Environment(\.dynamicTypeSize) private var typeSize

    /// "Until January 6, 6 texts, A1 to B2".
    private var detail: String {
        let count = feature.texts.count == 1 ? "1 text" : "\(feature.texts.count) texts"
        let levels = feature.texts.levels.map(\.rawValue)
        let range = levels.count > 1 ? "\(levels.first ?? "") to \(levels.last ?? "")" : levels.first ?? ""
        let when = feature.pack.isNews ? "From the news" : "Until \(feature.ends.formatted(.dateTime.day().month(.wide)))"
        return "\(when), \(count), \(range)"
    }

    var body: some View {
        let art = CollectionArt.of(feature)
        NavigationLink(value: Route.feature(feature.id)) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(target: feature.title).font(.display(.title3))
                    if let line = feature.line { Text(line).font(.ui(.subheadline)) }
                    Text(detail).font(.ui(.footnote, .semibold))
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The largest text sizes need the room.
                if !typeSize.isAccessibilitySize { ArtTile(art, size: 92) }
            }
            .foregroundStyle(Theme.inkOnPeach)
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .padding(.vertical, 16)
            .frame(maxHeight: .infinity)
            .background(art.background, in: RoundedRectangle(cornerRadius: 28))
            .contentShape(RoundedRectangle(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("feature.\(feature.id)")
    }
}

/// The texts of something that is on, at every level.
struct FeatureView: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Query private var progress: [TextProgress]

    var body: some View {
        let read = progress.finishedTexts
        let new = model.newTexts(opened: Set(progress.map(\.textID)))
        if let feature = model.library.onNow(read: read).first(where: { $0.id == id }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 14) {
                        ArtTile(.of(feature), size: 52)
                        Text(target: feature.title).font(.display(.largeTitle)).accessibilityAddTraits(.isHeader)
                    }
                    if let line = feature.line { Text(line).foregroundStyle(Theme.secondary) }
                    TextGrid(items: feature.texts) { TextRow(entry: $0, reason: new.contains($0.id) ? Text("New") : nil, isRead: read.contains($0.id)) }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: 1080, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .ownTitle(Text(target: feature.title))
        } else {
            EmptyState(title: "No longer on", message: "Its texts are still in their collection.", systemImage: "books.vertical")
        }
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
                    TextGrid(items: shelf.texts.at(level)) { TextRow(entry: $0, reason: new.contains($0.id) ? Text("New") : nil, isRead: read.contains($0.id)) }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: 1080, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .ownTitle(Text(target: shelf.pack.title))
        } else {
            EmptyState(title: "Collection not available", message: "It isn't in the packs on this device.",
                       systemImage: "books.vertical")
        }
    }
}

/// A small button beside a section's title.
struct LinkLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.ui(.subheadline, .semibold))
            .foregroundStyle(Theme.secondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// One thing to narrow the texts down by.
private struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { ChipLabel(title: title, isSelected: isSelected) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("filter.\(title)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ChipLabel: View {
    let title: String
    let isSelected: Bool
    var opensMenu = false

    var body: some View {
        let label = HStack(spacing: 6) {
            Text(title)
            if opensMenu { Image(systemName: "chevron.down").font(.caption.weight(.bold)).accessibilityHidden(true) }
        }
        .font(.ui(.subheadline, .semibold))
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        if isSelected {
            label.control(isFilled: true)
        } else {
            label.foregroundStyle(Theme.ink).background(Theme.card, in: Capsule()).contentShape(Capsule())
        }
    }
}

/// The level Texts shows, from a menu.
private struct LevelMenu: View {
    let levels: [Level]
    let selected: Level?
    let choose: (Level?) -> Void

    var body: some View {
        Menu {
            Picker("Level", selection: Binding(get: { selected }, set: { choose($0) })) {
                Text("All levels").tag(Level?.none)
                ForEach(levels, id: \.self) { Text("\($0.rawValue), \($0.name)").tag(Level?.some($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            ChipLabel(title: selected.map { "Level \($0.rawValue)" } ?? "All levels", isSelected: selected != nil, opensMenu: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityIdentifier("texts.level")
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
