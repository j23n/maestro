import SwiftUI
import PackKit

/// A choice of a few: the picked one has an edge as well as the peach.
struct ChoiceLabel: View {
    let title: String
    let isSelected: Bool

    var body: some View {
        let text = Text(title).font(.ui(.subheadline, .semibold)).padding(.horizontal, 14).frame(minWidth: 48, minHeight: 44)
        if isSelected {
            text.control(isFilled: true)
        } else {
            text.foregroundStyle(Theme.secondary).contentShape(Capsule())
        }
    }
}

/// The switch between a text's steps, over the text on the iPad and the Mac (HANDOFF.md 3.11). On the iPhone
/// the steps are on the text's page only.
struct StepSwitch: View {
    enum Step: String {
        case read = "Read", listen = "Listen", practise = "Practise", talk = "Talk"
    }

    let text: ReadingText
    let current: Step

    @Environment(AppModel.self) private var model
    @Environment(\.switchStep) private var switchStep
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if let switchStep, sizeClass != .compact {
            HStack(spacing: 4) {
                ForEach(steps, id: \.step) { step, route in
                    Button { if step != current { switchStep(route) } } label: {
                        ChoiceLabel(title: step.rawValue, isSelected: step == current)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(step == current ? .isSelected : [])
                    .accessibilityIdentifier("steps.\(step.rawValue.lowercased())")
                }
                Spacer(minLength: 12)
                if let entry = model.library.entry(for: text.id), !entry.faces.isEmpty {
                    TextArt(entry: entry, size: 32, limit: 5).accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Steps")
        }
    }

    private var steps: [(step: Step, route: Route)] {
        var steps: [(step: Step, route: Route)] = [
            (.read, .text(text.id)), (.listen, .listen(text.id)), (.practise, .practice(text.id)),
        ]
        if text.talk != nil, model.talk.status != .absent { steps.append((.talk, .talk(text.id))) }
        return steps
    }
}

/// Puts another of a text's steps in the place of the open one, so Back still leads to where that one was
/// opened from.
/// Nil where nothing handles it, in a stack of its own such as help's.
struct SwitchStepAction {
    let action: @MainActor (Route) -> Void
    @MainActor func callAsFunction(_ route: Route) { action(route) }
}

extension EnvironmentValues {
    @Entry var switchStep: SwitchStepAction?
}

extension [Route] {
    /// The stack with its open page replaced.
    func switching(to route: Route) -> [Route] { dropLast() + [route] }
}
