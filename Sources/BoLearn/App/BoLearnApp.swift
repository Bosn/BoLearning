import AppKit
import SwiftUI

enum Destination: Hashable {
    case home
    case library
    case review
    case tree
    case dashboard
    case history
    case settings
    case courseHome(UUID)
    /// The study workspace for the lesson in `Navigation.lessonID`.
    case course(UUID)
    case daily(UUID)

    /// The course this destination belongs to, if any.
    var courseID: UUID? {
        switch self {
        case .courseHome(let id), .course(let id), .daily(let id): return id
        default: return nil
        }
    }
}

@MainActor final class Navigation: ObservableObject {
    @Published var destination: Destination = .home
    @Published var lessonID: UUID?
    @Published var reviewID: UUID?
    @Published var creating = false
    @Published var showsMaterialTasks = false
    /// A goal sentence for the new-goal sheet to start from, such as an example the learner picked.
    @Published var goalDraft = ""
    @Published var showsSidebar = true

    @discardableResult
    func openWidget(_ url: URL) -> Bool {
        guard let route = StudyWidgetRoute(url: url) else { return false }
        destination = route == .today ? .home : .review
        return true
    }

    func libraryDidOpen(firstOpen: Bool) {
        // Launch Services can deliver Review before the first window opens its library.
        if firstOpen && destination == .review { return }
        destination = .home
    }

    func open(_ course: Course) {
        reviewID = nil
        destination = .courseHome(course.id)
    }

    func study(_ course: Course, _ lesson: Lesson?, review: UUID? = nil) {
        lessonID = lesson?.id
        reviewID = review
        destination = .course(course.id)
    }
}

@main
struct BoLearnApp: App {
    @NSApplicationDelegateAdaptor(DesktopDelegate.self) var delegate
    @StateObject private var store = LearningStore()
    @StateObject private var ai = AIService()
    @StateObject private var nav = Navigation()
    @StateObject private var clock = StudyClock()
    @StateObject private var zen = ZenMode()
    @StateObject private var interactions = InteractionLog()
    @AppStorage("uiLanguage") var uiLanguage = "system"
    @AppStorage("appearance") var appearance = "system"

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    var body: some Scene {
        Window("BoLearn", id: "library") {
            GeometryReader { geometry in
                LibraryWindow(store: store, ai: ai, nav: nav, clock: clock, zen: zen)
                    .environment(\.outlineWindowSize, geometry.size)
            }
            .onAppear { delegate.materialQueue = store.materialQueue }
            .id(AppLanguage.resolve(uiLanguage))
            .environment(\.zenMode, zen.isActive)
            .environment(\.interactionLog, interactions)
            .environment(\.locale, Locale(identifier: AppLanguage.resolve(uiLanguage)))
            .preferredColorScheme(colorScheme)
            .frame(minWidth: 900, minHeight: 580)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands { commands }
    }

    @CommandsBuilder private var commands: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(L("app.newGoal")) { nav.creating = true }.keyboardShortcut("n")
                .disabled(store.root == nil)
        }
        CommandGroup(replacing: .appSettings) {
            Button(L("app.settings")) { nav.destination = .settings }.keyboardShortcut(",")
        }
        CommandGroup(before: .sidebar) {
            Button(L(nav.showsSidebar ? "nav.hideSidebar" : "nav.showSidebar")) { nav.showsSidebar.toggle() }
                .keyboardShortcut("s", modifiers: [.control, .command])
                .disabled(zen.isActive)
        }
        CommandMenu(L("app.navigation")) {
            Button(L("nav.today")) { nav.destination = .home }.keyboardShortcut("1")
            Button(L("nav.courses")) { nav.destination = .library }.keyboardShortcut("2")
            Button(L("nav.review")) { nav.destination = .review }.keyboardShortcut("3")
            Button(L("nav.map")) { nav.destination = .tree }.keyboardShortcut("4")
            Button(L("nav.insights")) { nav.destination = .dashboard }.keyboardShortcut("5")
            Divider()
            Button(L("tasks.title")) { nav.showsMaterialTasks = true }
                .disabled(store.root == nil)
            Button(L(zen.isActive ? "app.zenExit" : "app.zenEnter"), action: zen.toggle)
                .keyboardShortcut("z", modifiers: [.control, .option])
                .disabled(zen.isTransitioning)
        }
    }
}

@MainActor
final class DesktopDelegate: NSObject, NSApplicationDelegate {
    weak var materialQueue: MaterialQueue?
    private var shutdown: Task<Void, Never>?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if shutdown != nil { return .terminateLater }
        guard let queue = materialQueue, queue.hasUnfinishedWork else { return .terminateNow }
        shutdown = Task {
            await queue.cancelAllAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }


    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct LibraryWindow: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject var nav: Navigation
    @ObservedObject var clock: StudyClock
    @ObservedObject var zen: ZenMode
    @Environment(\.interactionLog) private var interactions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("uiLanguage") private var language = "system"
    @AppStorage("appearance") private var appearance = "system"
    @State private var error: String?

    private var sidebarVisible: Bool { nav.showsSidebar && !zen.isActive }

    var body: some View {
        HStack(spacing: 0) {
            if sidebarVisible {
                Sidebar(store: store, nav: nav, zen: zen)
                    .frame(width: Theme.Layout.sidebarWidth)
                    .transition(.move(edge: .leading))
                Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
            }
            VStack(spacing: 0) {
                if !sidebarVisible { WindowStrip(nav: nav, zen: zen) }
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.canvas.ignoresSafeArea())
        }
        .background(Theme.canvas.ignoresSafeArea())
        .tint(Theme.jade)
        .animation(Theme.change(reduceMotion), value: sidebarVisible)
        .onAppear(perform: openWorkspace)
        .onOpenURL { url in nav.openWidget(url) }
        .onChange(of: nav.destination) { _, destination in interactions?.navigate(destination, lesson: nav.lessonID) }
        .onChange(of: nav.lessonID) { _, lesson in interactions?.navigate(nav.destination, lesson: lesson) }
        .onChange(of: zen.isActive) { _, active in interactions?.use(active ? "app.zenEnter" : "app.zenExit") }
        .onChange(of: language) { _, _ in interactions?.use("app.interfaceLanguage") }
        .onChange(of: appearance) { _, _ in interactions?.use("app.appearance") }
        .sheet(isPresented: $nav.showsMaterialTasks) { MaterialTasksView(store: store, ai: ai) }
        .sheet(isPresented: $nav.creating) { GoalCreator(store: store, ai: ai, nav: nav) }
        .problem($error)
    }

    @ViewBuilder private var content: some View {
        if store.root == nil && nav.destination != .settings {
            FirstRunView(chooseFolder: chooseRepository)
        } else {
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var page: some View {
        switch nav.destination {
        case .home: TodayView(store: store, ai: ai, nav: nav)
        case .library: CoursesView(store: store, nav: nav)
        case .review: ReviewView(store: store, ai: ai, nav: nav, clock: clock)
        case .tree: AtlasView(store: store, ai: ai, nav: nav, clock: clock)
        case .dashboard, .history: InsightsView(store: store, nav: nav)
        case .settings: SettingsView(store: store, ai: ai, chooseFolder: chooseRepository)
        case .courseHome(let id): courseHome(id)
        case .course(let id): workspace(id)
        case .daily(let id): daily(id)
        }
    }

    @ViewBuilder private func courseHome(_ id: UUID) -> some View {
        if let course = store.courses.first(where: { $0.id == id }) {
            CourseHomeView(store: store, ai: ai, nav: nav, clock: clock, course: course).id(course.id)
        }
    }

    @ViewBuilder private func workspace(_ id: UUID) -> some View {
        if let course = store.courses.first(where: { $0.id == id }) {
            CourseWorkspace(store: store, course: course, nav: nav, ai: ai, clock: clock).id(course.id)
        }
    }

    @ViewBuilder private func daily(_ id: UUID) -> some View {
        if let course = store.courses.first(where: { $0.id == id }) {
            JapaneseDailyView(store: store, course: course, ai: ai, settings: { nav.destination = .settings })
                .onAppear { clock.begin(store: store, courseID: id, lesson: nil, activity: "dailyPractice") }
                .onDisappear { clock.end() }
        }
    }

    private func openWorkspace() {
        guard store.root == nil else { return }
        let fm = FileManager.default
        #if APP_STORE
        do {
            let directory = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                       appropriateFor: nil, create: true)
            guard let source = Bundle.main.url(forResource: "Starter", withExtension: "json") else {
                throw StoreError.malformedData
            }
            try StarterLibrary.install(in: directory, from: source)
            open(directory, remember: false)
        } catch { self.error = error.localizedDescription }
        #else
        let possible = [
            ProcessInfo.processInfo.environment["BOLEARN_WORKSPACE"],
            UserDefaults.standard.string(forKey: "repositoryPath"),
        ].compactMap { $0 }
        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent(),
        ]
        if let path = possible.first {
            open(URL(fileURLWithPath: path), remember: false)
        } else if let repo = candidates.first(where: {
            fm.fileExists(atPath: $0.appendingPathComponent("Sources/BoLearn").path)
        }) {
            open(repo, remember: false)
        }
        #endif
    }

    private func chooseRepository() {
        #if APP_STORE
        openWorkspace()
        #else
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = L("app.chooseFolder")
        if panel.runModal() == .OK, let url = panel.url { open(url, remember: true) }
        #endif
    }

    private func open(_ url: URL, remember: Bool) {
        do {
            clock.end()
            let firstOpen = store.root == nil
            try store.open(repository: url)
            #if !APP_STORE
            if let files = store.library { interactions?.attach(files, clock: clock) }
            #endif
            ai.workDirectory = try store.workDirectory()
            if remember { UserDefaults.standard.set(url.path, forKey: "repositoryPath") }
            nav.libraryDidOpen(firstOpen: firstOpen)
            #if DEBUG
            SnapshotTour.startIfRequested(store: store, nav: nav)
            #endif
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var nav: Navigation
    @ObservedObject var zen: ZenMode

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(nav: nav)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    destinations
                    SidebarCourses(store: store, nav: nav)
                }
                .padding(.horizontal, Theme.Space.m)
                .padding(.bottom, Theme.Space.l)
            }
            .scrollIndicators(.never)
            footer
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sunken.opacity(0.55).ignoresSafeArea())
    }

    private var destinations: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(.home, "nav.today", "sun.max", id: "app.home")
            row(.library, "nav.courses", "books.vertical", id: "nav.courses")
            SidebarRow(title: L("nav.review"), symbol: "arrow.triangle.2.circlepath",
                       selected: nav.destination == .review, badge: dueCount) { nav.destination = .review }
                .accessibilityIdentifier("nav.review")
            row(.tree, "nav.map", "point.3.connected.trianglepath.dotted", id: "app.tree")
            SidebarRow(title: L("nav.insights"), symbol: "chart.bar.xaxis",
                       selected: nav.destination == .dashboard || nav.destination == .history) { nav.destination = .dashboard }
                .accessibilityIdentifier("app.dashboard")
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, Theme.Space.s)
            MaterialTaskShortcut(queue: store.materialQueue) { nav.showsMaterialTasks = true }
                .disabled(store.root == nil)
            SidebarRow(title: L("nav.focus"), symbol: "arrow.up.left.and.arrow.down.right", selected: false, action: zen.toggle)
                .disabled(zen.isTransitioning)
                .help(L("app.zenEnter"))
                .accessibilityIdentifier("app.zenEnter")
            row(.settings, "app.settings", "gearshape", id: "app.settings")
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.bottom, Theme.Space.m)
    }

    /// Knowledge points and vocabulary cards due now in every course that is not paused,
    /// the same count Today and Review show.
    private var dueCount: Int {
        let overview: StudyOverview = StudyOverview(store: store)
        return overview.dueReviewCount + overview.dueWordCount
    }

    private func row(_ destination: Destination, _ key: String, _ symbol: String, id: String) -> some View {
        SidebarRow(title: L(key), symbol: symbol, selected: nav.destination == destination) { nav.destination = destination }
            .accessibilityIdentifier(id)
    }
}

private struct SidebarHeader: View {
    @ObservedObject var nav: Navigation

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            BrandMark()
            Text(verbatim: "BoLearn")
                .font(Font.system(.title2, design: .serif).weight(.semibold))
                .foregroundStyle(Theme.ink)
            Spacer(minLength: Theme.Space.xs)
            Button { nav.showsSidebar = false } label: {
                Image(systemName: "sidebar.leading")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("nav.hideSidebar"))
            .accessibilityLabel(L("nav.hideSidebar"))
        }
        .padding(.leading, Theme.Space.l)
        .padding(.trailing, Theme.Space.s)
        .padding(.top, Theme.Space.xs)
        .padding(.bottom, Theme.Space.l)
    }
}

private struct BrandMark: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
            .fill(Theme.jade)
            .frame(width: 28, height: 28)
            .overlay {
                Image(systemName: "books.vertical.fill")
                    .font(Theme.Fonts.callout.weight(.semibold))
                    .foregroundStyle(Theme.onAccent)
            }
            .accessibilityHidden(true)
    }
}

private struct MaterialTaskShortcut: View {
    @ObservedObject var queue: MaterialQueue
    let open: () -> Void

    var body: some View {
        SidebarRow(title: L("tasks.title"), symbol: "list.bullet.rectangle", selected: false,
                   badge: queue.jobs.filter { $0.state.isUnfinished }.count, badgeLabel: "tasks.activeCount", action: open)
            .accessibilityIdentifier("tasks.center")
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String
    let selected: Bool
    var badge: Int = 0
    var badgeLabel = "nav.reviewDue"
    let action: () -> Void
    @State private var hovering = false

    private var fill: Color {
        if selected { return Theme.soft(Theme.jade) }
        return hovering ? Theme.hairline : Color.clear
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: symbol)
                    .font(Theme.Fonts.body.weight(.medium))
                    .foregroundStyle(selected ? Theme.jade : Theme.inkSecondary)
                    .frame(width: 20)
                Text(verbatim: title)
                    .font(selected ? Theme.Fonts.bodyStrong : Theme.Fonts.body)
                    .foregroundStyle(selected ? Theme.jade : Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.xs)
                if badge > 0 { SidebarBadge(count: badge, label: badgeLabel) }
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, 7)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SidebarBadge: View {
    let count: Int
    let label: String

    var body: some View {
        Text(verbatim: count > 99 ? "99+" : String(count))
            .font(Theme.Fonts.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(Theme.ember)
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .background(Theme.soft(Theme.ember), in: Capsule())
            .accessibilityLabel(LC(label, count))
    }
}

private struct SidebarCourses: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var nav: Navigation

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            ForEach(store.courses) { course in
                SidebarCourseRow(course: course, fraction: fraction(course),
                                 selected: nav.destination.courseID == course.id) { nav.open(course) }
            }
            if store.courses.isEmpty {
                Text(L("nav.noCourses"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkTertiary)
                    .padding(.horizontal, Theme.Space.s)
            }
        }
    }

    private var header: some View {
        HStack {
            Text(L("nav.studying"))
                .font(Theme.Fonts.eyebrow)
                .textCase(.uppercase)
                .tracking(0.6)
                .foregroundStyle(Theme.inkTertiary)
            Spacer()
            Button { nav.creating = true } label: {
                Image(systemName: "plus")
                    .font(Theme.Fonts.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("app.newGoal"))
            .accessibilityLabel(L("app.newGoal"))
            .disabled(store.root == nil)
        }
        .padding(.leading, Theme.Space.s)
        .padding(.bottom, Theme.Space.xs)
    }

    private func fraction(_ course: Course) -> Double {
        let total: Int = course.points.count
        guard total > 0 else { return 0 }
        let done: Int = CourseProgress(course: course, store: store).completedPoints.count
        return Double(done) / Double(total)
    }
}

private struct SidebarCourseRow: View {
    let course: Course
    let fraction: Double
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    private var fill: Color {
        if selected { return Theme.soft(Theme.tint(for: course.id)) }
        return hovering ? Theme.hairline : Color.clear
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                SidebarRing(fraction: fraction, tint: Theme.tint(for: course.id))
                    .frame(width: 16, height: 16)
                    .padding(.top, 1)
                    .padding(.leading, 2)
                Text(verbatim: course.title)
                    .font(selected ? Theme.Fonts.callout.weight(.semibold) : Theme.Fonts.callout)
                    .foregroundStyle(selected ? Theme.ink : Theme.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, 7)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: course.title))
        .accessibilityValue(LF("nav.courseProgress", Int((fraction * 100).rounded())))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }
}

private struct SidebarRing: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(Theme.soft(tint), lineWidth: 3)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Shown above the content while the sidebar is hidden: the control that brings it back, and the Zen Mode exit.
private struct WindowStrip: View {
    @ObservedObject var nav: Navigation
    @ObservedObject var zen: ZenMode

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            if !zen.isActive {
                Button { nav.showsSidebar = true } label: {
                    Image(systemName: "sidebar.leading")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("nav.showSidebar"))
                .accessibilityLabel(L("nav.showSidebar"))
            }
            Spacer()
            if zen.isActive {
                Button(action: zen.toggle) {
                    Label(L("app.zenExit"), systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, 5)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.hairline))
                }
                .buttonStyle(.plain)
                .disabled(zen.isTransitioning)
                .accessibilityIdentifier("app.zenExit")
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
    }
}

/// The first launch without a library folder.
private struct FirstRunView: View {
    let chooseFolder: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.soft(Theme.jade))
                .frame(width: 64, height: 64)
                .overlay {
                    Image(systemName: "folder")
                        .font(Theme.Fonts.title1)
                        .foregroundStyle(Theme.jade)
                }
            Text(L("app.openWorkspace"))
                .font(Theme.Fonts.title1)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            Text(L(StoreEdition.active ? "store.libraryError" : "app.workspaceHelp"))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: chooseFolder) {
                #if APP_STORE
                Label(L("store.retry"), systemImage: "arrow.clockwise")
                #else
                Label(L("app.chooseFolder"), systemImage: "folder.badge.plus")
                #endif
            }
            .buttonStyle(.boPrimary)
            .padding(.top, Theme.Space.s)
        }
        .padding(Theme.Space.xxl)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    func problem(_ message: Binding<String?>) -> some View {
        alert(
            L("app.problem"),
            isPresented: Binding(
                get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })
        ) {
            Button(L("app.close")) { message.wrappedValue = nil }
        } message: {
            Text(verbatim: message.wrappedValue ?? "")
        }
    }
}
