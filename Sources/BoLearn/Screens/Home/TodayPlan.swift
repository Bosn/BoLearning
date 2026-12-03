import BoLearnCore
import SwiftUI

/// Every block of today's plan in order. Each row starts its block; blocks beyond today's time are marked optional.
struct TodayPlanList: View {
    let steps: [TodayStep]
    let plan: DailyPlan
    let start: (TodayStep) -> Void
    let changeGoal: () -> Void

    private var required: [TodayStep] { steps.filter { !$0.isOptional } }
    private var optional: [TodayStep] { steps.filter(\.isOptional) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            SectionTitle(L("today.plan.title"), subtitle: summary)
            VStack(alignment: .leading, spacing: 0) {
                rows(required, offset: 0)
                if !optional.isEmpty && !required.isEmpty {
                    extraHeader
                }
                rows(optional, offset: required.count)
                HomeHairline().padding(.top, Theme.Space.s)
                TodayBudgetFooter(plan: plan, changeGoal: changeGoal)
                    .padding(.top, Theme.Space.m)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Theme.Space.m)
        }
    }

    private func rows(_ items: [TodayStep], offset: Int) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { item in
            if item.offset > 0 {
                HomeHairline().padding(.leading, 52)
            }
            TodayPlanRow(step: item.element, isFirst: item.offset + offset == 0) { start(item.element) }
        }
    }

    private var extraHeader: some View {
        HStack(spacing: Theme.Space.s) {
            Eyebrow(L("today.plan.extra"))
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.top, Theme.Space.l)
        .padding(.bottom, Theme.Space.xs)
    }

    private var summary: String {
        if plan.isRestDay { return L("today.plan.restSummary") }
        if plan.goalMet { return L("today.plan.metSummary") }
        return LC("today.plan.summary", plan.plannedMinutes)
    }
}

private struct TodayPlanRow: View {
    let step: TodayStep
    let isFirst: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                IconBadge(systemImage: step.symbol, tint: step.tint, size: 32)
                texts
                Spacer(minLength: Theme.Space.s)
                trailing
            }
            .padding(Theme.Space.s)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .contentShape(Rectangle())
            .opacity(step.isOptional ? 0.82 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: step.title))
        .accessibilityValue(Text(LC("today.minutes", step.minutes)))
        .accessibilityHint(Text(step.reason))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        .accessibilityIdentifier("today.plan." + step.kindName)
    }

    private var fill: Color {
        hovering ? Theme.sunken : Color.clear
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: step.title)
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: step.context)
                .font(Theme.Fonts.caption.weight(.medium))
                .foregroundStyle(step.tint)
                .lineLimit(1)
            Text(step.reason)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var trailing: some View {
        VStack(alignment: .trailing, spacing: Theme.Space.xs) {
            Text(LC("today.minutes", step.minutes))
                .font(Theme.Fonts.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
            if step.isOptional {
                Pill(L("today.plan.optional"), tint: Theme.inkSecondary)
            } else if isFirst {
                Pill(L("nav.upNext"), systemImage: "arrow.right", tint: step.tint)
            }
            Image(systemName: "chevron.forward")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkTertiary)
                .opacity(hovering ? 1 : 0)
                .accessibilityHidden(true)
        }
        .fixedSize()
    }
}

/// Planned minutes against the daily goal: what is done, what is planned and the goal, with the way to change it.
private struct TodayBudgetFooter: View {
    let plan: DailyPlan
    let changeGoal: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.l) {
                bar.frame(width: 180)
                caption
                Spacer(minLength: Theme.Space.s)
                button
            }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                bar
                caption
                button
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.bottom, Theme.Space.xs)
    }

    private var bar: some View {
        TodayBudgetBar(studied: plan.studiedMinutes, planned: plan.plannedMinutes, budget: plan.budgetMinutes)
    }

    private var caption: some View {
        Text(LF("today.plan.budget", plan.studiedMinutes, plan.plannedMinutes, plan.budgetMinutes))
            .font(Theme.Fonts.caption.monospacedDigit())
            .foregroundStyle(Theme.inkSecondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var button: some View {
        Button(L("today.plan.changeGoal"), action: changeGoal)
            .buttonStyle(.boGhost)
            .fixedSize()
    }
}

/// Two segments on one track: minutes studied (solid) and minutes still planned (soft), against the goal.
private struct TodayBudgetBar: View {
    let studied: Int
    let planned: Int
    let budget: Int

    var body: some View {
        GeometryReader { proxy in
            let total: CGFloat = CGFloat(max(1, max(budget, studied + planned)))
            let done: CGFloat = proxy.size.width * CGFloat(studied) / total
            let next: CGFloat = proxy.size.width * CGFloat(planned) / total
            ZStack(alignment: .leading) {
                Capsule(style: .continuous).fill(Theme.track)
                Capsule(style: .continuous).fill(Theme.jade.opacity(0.35))
                    .frame(width: min(proxy.size.width, done + next))
                Capsule(style: .continuous).fill(Theme.jade)
                    .frame(width: done)
                    .opacity(studied > 0 ? 1 : 0)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
