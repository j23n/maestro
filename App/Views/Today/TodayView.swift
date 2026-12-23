import SwiftData
import SwiftUI
import PackKit
import PracticeKit

/// Where the app opens (HANDOFF.md 3.10): the next lesson, then what is worth reviewing, then one card of new texts.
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
    @State private var plan: TodayPlan?
    @State private var reviewing = false
    /// Two tiles beside each other on the iPhone, one below the other in the largest text sizes.
    @ScaledMetric(relativeTo: .body) private var tileWidth: CGFloat = 150

    /// Changes when one of the records does.
    private var records: [Double] {
        [Double(cards.count), Double(cards.filter(\.isActive).count), Double(steps.count), Double(drills.count),
         Double(states.count), Double(states.reduce(0) { $0 + $1.logCount }),
         progress.reduce(0) { $0 + $1.updatedAt.timeIntervalSinceReferenceDate }]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let plan {
                    if let lesson = plan.lesson, let entry = model.library.entry(for: lesson.id) {
                        LessonCard(lesson: lesson, entry: entry, position: plan.position)
                    } else {
                        EmptyState(title: "No texts yet",
                                   message: "This build has no text packs. Run make content to build the starter texts.",
                                   systemImage: "books.vertical")
                    }
                    review(plan)
                    if let card = plan.newTexts { NewTextsCard(card: card) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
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

    // MARK: Review

    @ViewBuilder private func review(_ plan: TodayPlan) -> some View {
        if !plan.isNothingDue {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Review")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: 12, alignment: .topLeading)],
                          alignment: .leading, spacing: 16) {
                    if plan.dueCards > 0 {
                        Button { reviewing = true } label: {
                            ReviewTile(name: "Vocabulary", line: Text("\(plan.dueCards) \(plan.dueCards == 1 ? "card" : "cards")")) {
                                MaestroTile(size: reviewArtSize)
                            }
                        }
                        .accessibilityIdentifier("today.vocabulary")
                    }
                    if let due = plan.comprehension, let entry = model.library.entry(for: due.textID) {
                        NavigationLink(value: Route.reviewQuestions(due.textID)) {
                            ReviewTile(name: "Comprehension",
                                       line: Text("\(due.questions.count) \(due.questions.count == 1 ? "question" : "questions") on \(Text(target: entry.text.title))")) {
                                TextArt(entry: entry, size: reviewArtSize, limit: 1)
                            }
                        }
                        .accessibilityIdentifier("today.comprehension")
                    }
                    if let due = plan.grammar {
                        NavigationLink(value: Route.reviewGrammar) {
                            ReviewTile(name: "Grammar", line: Text(model.grammarTitle(due.topic))) {
                                if let entry = due.items.first.flatMap({ model.library.entry(for: $0.textID) }) {
                                    TextArt(entry: entry, size: reviewArtSize, limit: 1)
                                }
                            }
                        }
                        .accessibilityIdentifier("today.grammar")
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

/// The next lesson: who speaks in the text and its first sentence. All of the card opens the text's page.
private struct LessonCard: View {
    let lesson: NextLesson
    let entry: PackText
    let position: Double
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

    /// Reading the text and practising it.
    private var minutes: Int {
        let reading = StepTime.reading(words: entry.text.words)
        guard lesson.kind == .start, let text = model.text(entry.id) else { return reading }
        let sections = PracticeBuilder.sections(for: text, introduces: model.introduces(entry.id))
        return sections.isEmpty ? reading : reading + StepTime.practising(sections, questions: text.questions.count)
    }

    var body: some View {
        NavigationLink(value: Route.page(entry.id)) {
            VStack(alignment: .leading, spacing: 0) {
                TextArt(entry: entry, size: 76)
                Text(target: model.opening(of: entry))
                    .font(.reading(.title))
                    .multilineTextAlignment(.leading)
                    .padding(.top, 18)
                    .padding(.bottom, 24)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(target: entry.text.title).font(.ui(.body, .semibold))
                        Text(detail).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(action)
                        .font(.ui(.body, .semibold))
                        .fixedSize()
                        .padding(.horizontal, 24)
                        .frame(minHeight: 50)
                        .control(isFilled: true)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 28))
            .contentShape(RoundedRectangle(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.lesson")
    }
}
