import SwiftData
import SwiftUI
import PackKit
import PracticeKit

/// Where the app opens (HANDOFF.md 3.10): the next lesson, then what is worth reviewing.
struct TodayView: View {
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
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            NavigationLink(value: Route.settings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .background(Theme.controlSecondary, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("today.settings")
        }
    }

    // MARK: Review

    @ViewBuilder private func review(_ plan: TodayPlan) -> some View {
        if !plan.isNothingDue {
            VStack(alignment: .leading, spacing: 10) {
                Text("Review").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    if plan.dueCards > 0 {
                        Button { reviewing = true } label: {
                            ReviewRow(name: "Vocabulary",
                                      line: Text("\(plan.dueCards) \(plan.dueCards == 1 ? "card" : "cards"), \(StepTime.phrase(StepTime.reviewing(cards: plan.dueCards)))"))
                        }
                        .accessibilityIdentifier("today.vocabulary")
                    }
                    if let due = plan.comprehension, let title = model.library.entry(for: due.textID)?.text.title {
                        NavigationLink(value: Route.reviewQuestions(due.textID)) {
                            ReviewRow(name: "Comprehension",
                                      line: Text("\(due.questions.count) \(due.questions.count == 1 ? "question" : "questions") on \(Text(target: title))"))
                        }
                        .accessibilityIdentifier("today.comprehension")
                    }
                    if let due = plan.grammar {
                        NavigationLink(value: Route.reviewGrammar) {
                            ReviewRow(name: "Grammar",
                                      line: Text("\(model.grammarTitle(due.topic)), \(due.items.count) \(due.items.count == 1 ? "sentence" : "sentences")"))
                        }
                        .accessibilityIdentifier("today.grammar")
                    }
                }
                .buttonStyle(.plain)
            }
        } else if !plan.hasRead && plan.lesson != nil {
            Text("What you read comes back here to review.").foregroundStyle(.secondary)
        }
    }
}

/// One kind of review that has something due.
private struct ReviewRow: View {
    let name: String
    let line: Text

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline).foregroundStyle(Theme.ink)
                line.font(.subheadline).foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
            RowChevron()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The next lesson: the text's first sentence on its collection's colour. All of it opens the text's page.
private struct LessonCard: View {
    let lesson: NextLesson
    let entry: PackText
    let position: Double
    @Environment(AppModel.self) private var model

    private var labels: (tag: String, button: String) {
        switch lesson.kind {
        case .start: ("Next lesson", "Start")
        case .resume: ("Continue reading", "Continue")
        case .readAgain: ("Read it again", "Read again")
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
        let colors = CollectionColors.of(entry.pack.id)
        NavigationLink(value: Route.page(entry.id)) {
            VStack(alignment: .leading, spacing: 0) {
                Text(labels.tag).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                Text(target: model.opening(of: entry))
                    .font(.system(.title, design: .serif))
                    .multilineTextAlignment(.leading)
                    .padding(.top, 10)
                Spacer(minLength: 18)
                Text(target: entry.text.title).font(.body.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                Text(labels.button)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(colors.fill)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.white, in: Capsule())
                    .padding(.top, 16)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, minHeight: 262, alignment: .leading)
            .background(colors.fill, in: RoundedRectangle(cornerRadius: 22))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.lesson")
    }
}
