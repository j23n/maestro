import SwiftData
import SwiftUI
import PackKit
import PracticeKit

/// Where the app opens (HANDOFF.md 3.10): the next lesson, other texts to choose from, then what is worth reviewing.
struct TodayView: View {
    /// Where no sidebar lists Settings.
    let showsSettings: Bool
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    /// Watched so the page follows reading, practice and reviews.
    @Query private var progress: [TextProgress]
    @Query private var cards: [Card]
    @Query private var states: [ScheduleState]
    @Query private var steps: [StepLog]
    @Query private var drills: [DrillLog]
    @Query private var dismissals: [RevisitDismissal]
    @State private var plan: TodayPlan?
    @State private var reviewing = false
    @State private var pageWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Two tiles beside each other on the iPhone, one below the other in the largest text sizes.
    @ScaledMetric(relativeTo: .body) private var tileWidth: CGFloat = 150

    /// Whether the other texts fit beside the lesson.
    private var isWide: Bool { pageWidth >= 760 && !typeSize.isAccessibilitySize }

    /// Changes when one of the records does.
    private var records: [Double] {
        [Double(cards.count), Double(cards.filter(\.isActive).count), Double(steps.count), Double(drills.count),
         dismissals.reduce(0) { $0 + $1.at.timeIntervalSinceReferenceDate }, Double(states.count), Double(states.reduce(0) { $0 + $1.logCount }),
         progress.reduce(0) { $0 + $1.updatedAt.timeIntervalSinceReferenceDate }]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let plan {
                    if let lesson = plan.lesson, let entry = model.library.entry(for: lesson.id) {
                        let card = LessonCard(lesson: lesson, entry: entry, position: plan.position, occasion: plan.occasion, isWide: isWide)
                        let beside = Array(plan.picks.prefix(TodayPlan.beside)), more = Array(plan.picks.dropFirst(TodayPlan.beside))
                        if isWide && !beside.isEmpty {
                            SideBySide(leading: 0.58, spacing: 28) {
                                card
                                others(beside, showsAll: more.isEmpty)
                            }
                            if !more.isEmpty { cards(more) }
                        } else {
                            card
                            if !beside.isEmpty { others(beside, showsAll: true) }
                        }
                    } else {
                        EmptyState(title: "No texts yet",
                                   message: "This build has no text packs.",
                                   systemImage: "books.vertical")
                    }
                    review(plan)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: isWide ? 1040 : 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
        .accessibilityIdentifier("today")
        .background(Theme.background)
        .ownTitle(Text("Today"))
        .onAppear { update() }
        .onChange(of: records) { update() }
        .onChange(of: model.language) { update() }
        .onChange(of: prefs.level) { update() }
        // Cards and texts also come due while the app is away.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { update() }
        }
        .reviewSheet(isPresented: $reviewing)
    }

    private func update() {
        plan = TodayPlan(model: model, store: RememberStore(context: context, prefs: prefs, content: model.content))
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                PageTitle("Today")
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.ui(.subheadline))
                    .foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 12)
            if showsSettings {
                NavigationLink(value: Route.settings) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("today.settings")
            }
        }
    }

    // MARK: Other texts

    /// - Parameter showsAll: whether the link to Texts is here and not over the cards below.
    private func others(_ picks: [TodayPick], showsAll: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle("Or read this")
                Spacer(minLength: 12)
                if showsAll { allTexts }
            }
            ForEach(picks) { TextRow(entry: $0.entry, reason: $0.line, showsStatus: false) }
        }
    }

    /// More of them, on a wide page.
    private func cards(_ picks: [TodayPick]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(picks.allSatisfy(\.isNew) ? "New in Texts" : "More to read")
                Spacer(minLength: 12)
                allTexts
            }
            HStack(alignment: .top, spacing: 14) {
                ForEach(picks) { TextCard(entry: $0.entry, label: $0.label(level: prefs.learnerLevel)) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var allTexts: some View {
        Button { model.selectedTab = .texts } label: {
            LinkLabel("All texts")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.allTexts")
    }

    // MARK: Review

    @ViewBuilder private func review(_ plan: TodayPlan) -> some View {
        if !plan.isNothingDue {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Review")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: 12, alignment: .topLeading)],
                          alignment: .leading, spacing: 16) {
                    if plan.remember.total > 0 {
                        Button { reviewing = true } label: {
                            ReviewTile(name: "Remember", line: Text(plan.remember.phrase)) {
                                MaestroTile(size: reviewArtSize)
                            }
                        }
                        .accessibilityIdentifier("today.remember")
                    }
                }
                .buttonStyle(.plain)
            }
        } else if !plan.hasRead && plan.lesson != nil {
            Text("What you read comes back here to review.").foregroundStyle(Theme.secondary)
        }
    }
}

private let reviewArtSize: CGFloat = 42

/// One kind of review that has something due.
private struct ReviewTile<Art: View>: View {
    let name: String
    let line: Text
    @ViewBuilder let art: Art

    var body: some View {
        HStack(spacing: 10) {
            art
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                line.font(.ui(.subheadline)).foregroundStyle(Theme.secondary).lineLimit(3)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Two views that share the width they're given and are as high as the higher one. Widths worked out from the
/// page's measured width would do the same, but on the Mac they widen the page a little, so it's measured and laid out
/// again without end.
private struct SideBySide: Layout {
    /// The first view's share of the width.
    let leading: CGFloat
    let spacing: CGFloat

    private func widths(in width: CGFloat) -> [CGFloat] {
        let room = max(width - spacing, 0)
        return [room * leading, room * (1 - leading)]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 720, height: 0)).width
        let heights = zip(subviews, widths(in: width)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, widths(in: bounds.width)) {
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}

/// The next lesson on its collection's color: who speaks in the text, why it's worth reading now and its first
/// sentence. All of the card opens the text's page.
private struct LessonCard: View {
    let lesson: NextLesson
    let entry: PackText
    let position: Double
    let occasion: TodayPick?
    let isWide: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    private var action: String {
        switch lesson.kind {
        case .start: "Start"
        case .resume: "Continue"
        case .readAgain: "Read again"
        }
    }

    /// "A2, about 15 minutes", or "A2, half read".
    private var detail: String {
        guard lesson.kind == .resume else { return "\(entry.level), \(StepTime.phrase(minutes))" }
        let done = switch position {
        case ..<0.35: "just begun"
        case ..<0.65: "half read"
        default: "mostly read"
        }
        return "\(entry.level), \(done)"
    }

    private var minutes: Int {
        lesson.kind == .start ? model.minutes(for: entry) : StepTime.reading(words: entry.text.words)
    }

    var body: some View {
        NavigationLink(value: Route.page(entry.id)) {
            VStack(alignment: .leading, spacing: 0) {
                let top = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                top {
                    TextArt(entry: entry, size: isWide ? 100 : 76)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if let occasion {
                        occasion.line
                            .font(.ui(.footnote, .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 4)
                            .background(Theme.onArt.background, in: RoundedRectangle(cornerRadius: 13))
                    }
                }
                if isWide { Spacer(minLength: 0) }
                Text(target: model.opening(of: entry))
                    .font(.reading(.title))
                    .multilineTextAlignment(.leading)
                    .padding(.top, 18)
                    .padding(.bottom, 24)
                if isWide { Spacer(minLength: 0) }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(target: entry.text.title).font(.ui(.body, .semibold))
                        Text(detail).font(.ui(.subheadline))
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(action)
                        .font(.ui(.body, .semibold))
                        .fixedSize()
                        .padding(.horizontal, 24)
                        .frame(minHeight: 50)
                        .background(Theme.button, in: Capsule())
                        .overlay { Capsule().strokeBorder(Theme.inkOnPeach, lineWidth: 1.5) }
                }
            }
            .foregroundStyle(Theme.inkOnPeach)
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: isWide ? .infinity : nil, alignment: .leading)
            .background(CollectionArt.of(entry.pack.id).background, in: RoundedRectangle(cornerRadius: 28))
            .contentShape(RoundedRectangle(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.lesson")
    }
}
