import BoLearnCore
import SwiftUI

/// Settings, most used first: the study plan, language and appearance, the model, the library folder, and about.
struct SettingsView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    let chooseFolder: () -> Void

    var body: some View {
        PageScaffold(title: L("app.settings"), subtitle: L("settings.subtitle")) {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                StudyPlanSettingsCard(store: store)
                AppearanceSettingsCard()
                ModelSettingsCard(ai: ai)
                LibrarySettingsCard(store: store, chooseFolder: chooseFolder)
                AboutSettingsCard()
            }
            .frame(maxWidth: 780, alignment: .leading)
        }
    }
}

/// A settings card: an eyebrow, an optional line on what the card is for, then its controls.
private struct SettingsCard<Content: View>: View {
    let title: String
    var note: String? = nil
    var symbol: String
    var tint: Color = Theme.jade
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            IconBadge(systemImage: symbol, tint: tint, size: 34)
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(title)
                        .font(Theme.Fonts.title3)
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let note {
                        Text(note)
                            .font(Theme.Fonts.callout)
                            .foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
    }
}

// MARK: - Study plan

/// The daily goal and the study days that shape the daily plan.
private struct StudyPlanSettingsCard: View {
    @ObservedObject var store: LearningStore
    @State private var error: String?

    private static let presets: [Int] = [15, 30, 45, 60, 90]

    var body: some View {
        let settings: PlanSettings = store.planSettings
        SettingsCard(title: L("settings.plan.title"), note: L("settings.plan.note"), symbol: "calendar") {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                goal(settings)
                StudyDayPicker(selected: settings.studyWeekdays) { days in
                    save(PlanSettings(dailyMinutes: settings.dailyMinutes, studyWeekdays: days))
                }
                summary(settings)
                if store.root == nil {
                    Text(L("settings.plan.noLibrary"))
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.caution)
                }
            }
            .disabled(store.root == nil)
        }
        .problem($error)
    }

    private func goal(_ settings: PlanSettings) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L("settings.plan.goal"))
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.s) { goalControls(settings) }
                VStack(alignment: .leading, spacing: Theme.Space.s) { goalControls(settings) }
            }
        }
    }

    @ViewBuilder
    private func goalControls(_ settings: PlanSettings) -> some View {
        HStack(spacing: Theme.Space.s) {
            ForEach(Self.presets, id: \.self) { minutes in
                Button(LF("settings.plan.minutes", minutes)) {
                    save(PlanSettings(dailyMinutes: minutes, studyWeekdays: settings.studyWeekdays))
                }
                .buttonStyle(.boChip(selected: settings.dailyMinutes == minutes))
                .accessibilityIdentifier("settings.plan.preset." + String(minutes))
            }
        }
        Stepper(value: minutesBinding(settings), in: 5...240, step: 5) {
            Text(LF("settings.plan.minutes", settings.dailyMinutes))
                .font(Theme.Fonts.bodyStrong.monospacedDigit())
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .accessibilityLabel(L("settings.plan.goal"))
        .accessibilityValue(LF("settings.plan.minutes", settings.dailyMinutes))
        .accessibilityIdentifier("settings.plan.goal")
    }

    private func minutesBinding(_ settings: PlanSettings) -> Binding<Int> {
        Binding(get: { settings.dailyMinutes }, set: { minutes in
            save(PlanSettings(dailyMinutes: minutes, studyWeekdays: settings.studyWeekdays))
        })
    }

    private func summary(_ settings: PlanSettings) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            Image(systemName: "info.circle")
                .foregroundStyle(Theme.jade)
                .accessibilityHidden(true)
            Text(StudyPlanWords.summary(settings))
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sunken.opacity(0.7), in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }

    private func save(_ settings: PlanSettings) {
        do { try store.setPlanSettings(settings) } catch { self.error = error.localizedDescription }
    }
}

/// The sentence that says what the plan will do with the learner's settings.
enum StudyPlanWords {
    static func summary(_ settings: PlanSettings) -> String {
        let days: Int = settings.studyWeekdays.count
        if days >= 7 { return LF("settings.plan.summaryDaily", settings.dailyMinutes) }
        if days == 0 { return L("settings.plan.summaryNone") }
        return LF("settings.plan.summary", settings.dailyMinutes, LC("settings.plan.daysPerWeek", days))
    }
}

/// Seven toggles in the order the Mac's region starts the week, labelled in the interface language.
private struct StudyDayPicker: View {
    let selected: Set<Int>
    let change: (Set<Int>) -> Void

    private var order: [Int] {
        let first: Int = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    private var names: (short: [String], full: [String]) {
        let formatter = DateFormatter()
        formatter.locale = Presentation.locale
        let short: [String] = formatter.shortStandaloneWeekdaySymbols ?? []
        let full: [String] = formatter.standaloneWeekdaySymbols ?? []
        return (short, full)
    }

    var body: some View {
        let symbols = names
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L("settings.plan.days"))
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
            HStack(spacing: Theme.Space.xs + 2) {
                ForEach(order, id: \.self) { weekday in
                    dayButton(weekday, short: symbol(symbols.short, weekday), full: symbol(symbols.full, weekday))
                }
            }
        }
    }

    private func symbol(_ list: [String], _ weekday: Int) -> String {
        list.indices.contains(weekday - 1) ? list[weekday - 1] : String(weekday)
    }

    private func dayButton(_ weekday: Int, short: String, full: String) -> some View {
        let isOn: Bool = selected.contains(weekday)
        let isLast: Bool = isOn && selected.count == 1
        return Button {
            var days: Set<Int> = selected
            if isOn { days.remove(weekday) } else { days.insert(weekday) }
            change(days)
        } label: {
            Text(verbatim: short)
                .frame(minWidth: 34)
        }
        .buttonStyle(.boChip(selected: isOn))
        .disabled(isLast)
        .help(isLast ? L("settings.plan.lastDay") : full)
        .accessibilityLabel(Text(verbatim: full))
        .accessibilityValue(L(isOn ? "settings.plan.studyDay" : "settings.plan.restDay"))
    }
}

// MARK: - Other cards

private struct AppearanceSettingsCard: View {
    @AppStorage("uiLanguage") private var language = "system"
    @AppStorage("appearance") private var appearance = "system"

    var body: some View {
        SettingsCard(title: L("settings.appearance.title"), note: L("settings.appearance.note"), symbol: "textformat",
                     tint: Theme.courseTints[1]) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Picker(L("app.interfaceLanguage"), selection: $language) {
                    Text(L("app.system")).tag("system")
                    ForEach(AppLanguage.codes, id: \.self) { code in
                        Text(verbatim: AppLanguage.names[code] ?? code).tag(code)
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("app.interfaceLanguage")
                Picker(L("app.appearance"), selection: $appearance) {
                    Text(L("app.system")).tag("system")
                    Text(L("app.light")).tag("light")
                    Text(L("app.dark")).tag("dark")
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .accessibilityIdentifier("app.appearance")
            }
        }
    }
}

private struct ModelSettingsCard: View {
    @ObservedObject var ai: AIService

    var body: some View {
        SettingsCard(title: L("settings.model.title"), note: L("settings.model.note"), symbol: "sparkles",
                     tint: Theme.review) {
            ProviderSettingsView(ai: ai, showsHeader: false)
        }
    }
}

private struct LibrarySettingsCard: View {
    @ObservedObject var store: LearningStore
    let chooseFolder: () -> Void

    var body: some View {
        SettingsCard(title: L("settings.library.title"), note: L("settings.library.note"), symbol: "folder",
                     tint: Theme.courseTints[4]) {
            HStack(alignment: .center, spacing: Theme.Space.l) {
                Text(verbatim: store.root?.path ?? L("settings.library.none"))
                    .font(Theme.Fonts.code)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Space.m)
                    .background(Theme.sunken, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                #if APP_STORE
                Button(L("store.reveal")) {
                    if let root = store.root { NSWorkspace.shared.activateFileViewerSelecting([root]) }
                }
                .buttonStyle(.boSecondary)
                #else
                Button(L("app.chooseFolder"), action: chooseFolder)
                    .buttonStyle(.boSecondary)
                #endif
            }
        }
    }
}

private struct AboutSettingsCard: View {
    private var version: String {
        let value: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        guard let value, !value.isEmpty else { return L("settings.about.development") }
        return LF("settings.about.version", value)
    }

    var body: some View {
        SettingsCard(title: L("settings.about.title"), symbol: "info.circle", tint: Theme.inkSecondary) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(version)
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                #if APP_STORE
                StorePrivacyLink()
                #endif
                Text(L("settings.about.docs"))
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
