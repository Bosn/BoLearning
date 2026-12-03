import BoLearnCore
import SwiftUI

/// What the learner has typed and chosen before a course is designed.
struct CreatorDraft: Equatable {
    var goal = ""
    var background = ""
    var purpose = ""
    /// Nil is "Not sure": the model infers the level from the background.
    var level: LearnerBrief.Level?
    var depth: LearnerBrief.Depth = .working
    /// Nil until the learner chooses; the daily goal decides the default.
    var minutes: Int?
    var style: LearnerBrief.Style = .balanced

    static let sittingOptions: [Int] = [15, 30, 45, 60]

    /// The sitting closest to the learner's daily study goal.
    static func sitting(near dailyMinutes: Int) -> Int {
        sittingOptions.min { abs($0 - dailyMinutes) < abs($1 - dailyMinutes) } ?? 30
    }

    var hasGoal: Bool { !goal.trimmedForInput.isEmpty }

    func sittingMinutes(dailyMinutes: Int) -> Int { minutes ?? Self.sitting(near: dailyMinutes) }

    func brief(dailyMinutes: Int) -> LearnerBrief {
        LearnerBrief(level: level, depth: depth, style: style, minutesPerDay: sittingMinutes(dailyMinutes: dailyMinutes),
                     purpose: purpose)
    }
}

enum CreatorField: Hashable { case goal, background, purpose, request }

/// Step one: the goal in the learner's words, where they start, and four optional choices.
struct CreatorDescribeView<Rail: View>: View {
    @Binding var draft: CreatorDraft
    var focus: FocusState<CreatorField?>.Binding
    let locked: Bool
    let dailyMinutes: Int
    let setup: AIService?
    private let rail: Rail
    @Environment(\.outlineWindowSize) private var windowSize

    init(draft: Binding<CreatorDraft>, focus: FocusState<CreatorField?>.Binding, locked: Bool, dailyMinutes: Int,
         setup: AIService?, @ViewBuilder rail: () -> Rail) {
        _draft = draft
        self.focus = focus
        self.locked = locked
        self.dailyMinutes = dailyMinutes
        self.setup = setup
        self.rail = rail()
    }

    private var wide: Bool { windowSize.width >= 1100 }

    var body: some View {
        ScrollView {
            CreatePage {
                if wide {
                    HStack(alignment: .top, spacing: Theme.Space.xxl) {
                        form.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: Theme.Space.l) {
                            setupCard
                            rail
                        }
                        .frame(width: 360)
                    }
                } else {
                    VStack(alignment: .leading, spacing: Theme.Space.xl) {
                        rail
                        form
                        setupCard
                    }
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            CreatorGoalInput(draft: $draft, focus: focus, locked: locked)
            CreatorStartingPoint(draft: $draft, focus: focus)
                .disabled(locked)
            CreatorTailoring(draft: $draft, dailyMinutes: dailyMinutes)
                .disabled(locked)
        }
    }

    @ViewBuilder private var setupCard: some View {
        if let setup {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Label(L("creator.describe.setupTitle"), systemImage: "bolt.horizontal.circle")
                    .font(Theme.Fonts.title3)
                    .foregroundStyle(Theme.ink)
                Text(L("creator.describe.setupMessage"))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                CreateRule()
                ProviderSettingsView(ai: setup, showsHeader: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.l + 2, tint: Theme.caution)
            .disabled(locked)
        }
    }
}

/// The question, the goal itself and example goals to start from.
private struct CreatorGoalInput: View {
    @Binding var draft: CreatorDraft
    var focus: FocusState<CreatorField?>.Binding
    let locked: Bool

    private var examples: [String] {
        [L("creator.example.1"), L("creator.example.2"), L("creator.example.3"), L("creator.example.4")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Eyebrow(L("creator.describe.eyebrow"), tint: Theme.jade)
            Text(L("creator.describe.question"))
                .font(Theme.display(30, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(L("creator.describe.questionNote"))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            CreateTextWell(placeholder: L("creator.describe.goalPlaceholder"), text: $draft.goal, lines: 3...6,
                           font: Theme.Fonts.reading, focused: focus.wrappedValue == .goal, label: L("app.goalPrompt"))
                .focused(focus, equals: .goal)
                .disabled(locked)
                .accessibilityIdentifier("creator.goal")
                .padding(.top, Theme.Space.xs)
            if !draft.hasGoal && !locked {
                examplesRow
            }
        }
    }

    private var examplesRow: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L("creator.describe.examples"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
            ChipFlow {
                ForEach(examples, id: \.self) { example in
                    Button(example) { draft.goal = example }
                        .buttonStyle(.boChip(selected: false))
                        .help(L("creator.describe.useExample"))
                }
            }
        }
    }
}

/// Where the learner starts and what the skill is for. Both optional.
private struct CreatorStartingPoint: View {
    @Binding var draft: CreatorDraft
    var focus: FocusState<CreatorField?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            question(L("creator.describe.background"), note: L("creator.describe.optional")) {
                CreateTextWell(placeholder: L("creator.describe.backgroundPlaceholder"), text: $draft.background,
                               lines: 2...5, focused: focus.wrappedValue == .background, label: L("app.background"))
                    .focused(focus, equals: .background)
                    .accessibilityIdentifier("creator.background")
            }
            question(L("creator.describe.purpose"), note: L("creator.describe.optional")) {
                CreateTextWell(placeholder: L("creator.describe.purposePlaceholder"), text: $draft.purpose,
                               lines: 1...2, focused: focus.wrappedValue == .purpose, label: L("creator.describe.purpose"))
                    .focused(focus, equals: .purpose)
            }
        }
    }

    private func question<Field: View>(_ title: String, note: String, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(title)
                    .font(Theme.Fonts.title3)
                    .foregroundStyle(Theme.ink)
                Text(note)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
            }
            field()
        }
    }
}

/// Level, scope, sitting length and style. Every choice has a default, so the learner can skip the card.
private struct CreatorTailoring: View {
    @Binding var draft: CreatorDraft
    let dailyMinutes: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                CreateCardHeader(L("creator.tailor.title"))
                Text(L("creator.tailor.note"))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            choice(L("creator.tailor.level")) { levelChips }
            choice(L("creator.tailor.depth")) { depthChips }
            choice(L("creator.tailor.minutes")) { minuteChips }
            choice(L("creator.tailor.style")) { styleChips }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private func choice<Chips: View>(_ title: String, @ViewBuilder chips: () -> Chips) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(title)
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
            ChipFlow { chips() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private var levelChips: some View {
        Group {
            Button(L("creator.tailor.levelUnsure")) { draft.level = nil }
                .buttonStyle(.boChip(selected: draft.level == nil))
            ForEach(LearnerBrief.Level.allCases, id: \.self) { level in
                Button(level.title) { draft.level = level }
                    .buttonStyle(.boChip(selected: draft.level == level))
                    .accessibilityIdentifier("creator.level." + level.rawValue)
            }
        }
    }

    private var depthChips: some View {
        ForEach(LearnerBrief.Depth.allCases, id: \.self) { depth in
            Button {
                draft.depth = depth
            } label: {
                HStack(spacing: Theme.Space.s - 2) {
                    Text(depth.title)
                    Text(LF("creator.tailor.lessonRange", depth.lessonRange.lowerBound, depth.lessonRange.upperBound))
                        .font(Theme.Fonts.caption.monospacedDigit())
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            .buttonStyle(.boChip(selected: draft.depth == depth))
            .accessibilityIdentifier("creator.depth." + depth.rawValue)
        }
    }

    private var minuteChips: some View {
        let selected: Int = draft.sittingMinutes(dailyMinutes: dailyMinutes)
        return ForEach(CreatorDraft.sittingOptions, id: \.self) { minutes in
            Button(LF("creator.minutes", minutes)) { draft.minutes = minutes }
                .buttonStyle(.boChip(selected: selected == minutes))
        }
    }

    private var styleChips: some View {
        ForEach(LearnerBrief.Style.allCases, id: \.self) { style in
            Button(style.title) { draft.style = style }
                .buttonStyle(.boChip(selected: draft.style == style))
        }
    }
}

/// The right-hand rail before designing starts: what happens after the button is pressed.
struct CreatorNextSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            CreateCardHeader(L("creator.next.title"))
            step(1, L("creator.next.design"), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            step(2, L("creator.next.review"), systemImage: "text.magnifyingglass")
            step(3, L("creator.next.start"), systemImage: "figure.walk")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private func step(_ number: Int, _ text: String, systemImage: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge(systemImage: systemImage, tint: Theme.jade, size: 30)
            Text(text)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(number) + ". " + text)
    }
}
