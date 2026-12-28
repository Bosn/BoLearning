import BoLearnCore
import SwiftUI

/// The skill map: each course as a root, its skills with their levels, and knowledge points colored by memory.
struct AtlasView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    @ObservedObject var nav: Navigation
    @ObservedObject var clock: StudyClock
    @State private var collapsed = Set<UUID>()
    @State private var expanded = Set<UUID>()
    @State private var selected: UUID?
    @State private var zoom: CGFloat = 1
    @State private var offset = CGSize.zero
    @State private var located = false
    @GestureState private var pan = CGSize.zero
    @GestureState private var pinch: CGFloat = 1
    @State private var challenge: SkillBranch?
    @Environment(\.accessibilityReduceMotion) var reducedMotion

    private var nodes: [MapNode] {
        var result: [MapNode] = []
        var y: CGFloat = 24
        for course in store.courses {
            let first: CGFloat = y
            var children: [MapNode] = []
            if !collapsed.contains(course.id) {
                for branch in course.branches {
                    let block: [MapNode] = layout(branch, in: course, top: y)
                    children += block
                    y += blockHeight(branch, in: course)
                }
            }
            if y == first { y += MapMetrics.skillStep }
            result.append(MapNode(id: course.id, course: course, position: CGPoint(x: MapMetrics.courseX, y: (first + y) / 2)))
            result += children
            y += MapMetrics.courseGap
        }
        return result
    }

    private func points(_ branch: SkillBranch, in course: Course) -> [KnowledgePoint] {
        expanded.contains(branch.id) ? course.points.filter { $0.branchID == branch.id } : []
    }

    private func blockHeight(_ branch: SkillBranch, in course: Course) -> CGFloat {
        let count: CGFloat = CGFloat(points(branch, in: course).count)
        return max(MapMetrics.skillStep, count * MapMetrics.pointStep)
    }

    /// A skill centered in its block, with its visible points stacked beside it.
    private func layout(_ branch: SkillBranch, in course: Course, top: CGFloat) -> [MapNode] {
        let height: CGFloat = blockHeight(branch, in: course)
        let shown: [KnowledgePoint] = points(branch, in: course)
        let pointsTop: CGFloat = top + (height - CGFloat(shown.count) * MapMetrics.pointStep) / 2
        var result: [MapNode] = [MapNode(id: branch.id, course: course, branch: branch, parent: course.id,
                                         position: CGPoint(x: MapMetrics.skillX, y: top + height / 2))]
        for (index, point) in shown.enumerated() {
            let y: CGFloat = pointsTop + MapMetrics.pointStep * (CGFloat(index) + 0.5)
            result.append(MapNode(id: point.id, course: course, branch: branch, point: point, parent: branch.id,
                                  position: CGPoint(x: MapMetrics.pointX, y: y)))
        }
        return result
    }

    var body: some View {
        let context = MapContext(store: store)
        let items: [MapNode] = nodes
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: 1)
            if store.courses.isEmpty {
                empty
            } else {
                HStack(spacing: 0) {
                    canvas(items, context: context)
                    if let node = items.first(where: { $0.id == selected }) {
                        Rectangle().fill(Theme.hairline).frame(width: 1)
                        inspector(node, context: context)
                    }
                }
            }
        }
        .background(Theme.canvas)
        .onAppear(perform: locateOnce)
        .sheet(item: $challenge) { branch in
            if let course = store.courses.first(where: { $0.branches.contains { $0.id == branch.id } }) {
                ChallengeSheet(clock: clock, store: store, ai: ai, course: course, branch: branch)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L("app.tree"))
                .font(Theme.Fonts.display)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(L("map.subtitle"))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.Layout.pageMargin)
        .padding(.top, Theme.Space.xxl + Theme.Space.s)
        .padding(.bottom, Theme.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var empty: some View {
        EmptyState(systemImage: "point.3.connected.trianglepath.dotted", title: L("map.empty.title"),
                   message: L("map.empty.message"), actionTitle: L("app.newGoal")) { nav.creating = true }
            .padding(Theme.Layout.pageMargin)
            .frame(maxWidth: 640, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
    }

    private func inspector(_ node: MapNode, context: MapContext) -> some View {
        MapInspector(node: node, context: context, close: { selected = nil },
                     openCourse: { nav.open($0) },
                     openLesson: { course, lesson in nav.study(course, lesson) },
                     challenge: { challenge = $0 })
            .frame(width: 320)
    }

    private func canvas(_ items: [MapNode], context: MapContext) -> some View {
        GeometryReader { proxy in
            let scale: CGFloat = min(2.5, max(0.3, zoom * pinch))
            ZStack(alignment: .topLeading) {
                MapDotGrid()
                ZStack(alignment: .topLeading) {
                    MapConnections(nodes: items)
                    ForEach(items) { node in tile(node, context: context).position(node.position) }
                }
                .frame(width: max(proxy.size.width, MapMetrics.pointX + 160),
                       height: max(proxy.size.height, (items.map(\.position.y).max() ?? 0) + 120), alignment: .topLeading)
                .scaleEffect(scale, anchor: .topLeading)
                .offset(x: offset.width + pan.width, y: offset.height + pan.height)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .clipped()
            .simultaneousGesture(dragGesture)
            .simultaneousGesture(MagnificationGesture().updating($pinch) { value, state, _ in state = value }
                .onEnded { zoom = min(2.5, max(0.3, zoom * $0)) })
            .overlay(alignment: .bottomLeading) { MapLegend().padding(Theme.Space.l) }
            .overlay(alignment: .bottomTrailing) {
                MapControls(zoom: zoom, zoomOut: { zoom = max(0.3, zoom / 1.2) }, zoomIn: { zoom = min(2.5, zoom * 1.2) },
                            locate: locate)
                    .padding(Theme.Space.l)
            }
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($pan) { value, state, _ in state = value.translation }
            .onEnded { value in
                offset.width += value.translation.width
                offset.height += value.translation.height
            }
    }

    @ViewBuilder
    private func tile(_ node: MapNode, context: MapContext) -> some View {
        switch node.kind {
        case .course:
            MapCourseTile(node: node, selected: selected == node.id, open: !collapsed.contains(node.id),
                          select: { selected = node.id }, toggle: { toggle(node) })
        case .skill:
            MapSkillTile(node: node, level: node.branch.map { context.level($0, in: node.course) } ?? 0,
                         selected: selected == node.id, open: expanded.contains(node.id),
                         select: { selected = node.id }, toggle: { toggle(node) })
        case .point:
            MapPointTile(node: node, state: node.point.map { context.state(of: $0, in: node.course) } ?? .notStarted,
                         selected: selected == node.id, select: { selected = node.id })
        }
    }

    private func toggle(_ node: MapNode) {
        withAnimation(Theme.change(reducedMotion)) {
            if node.kind == .course {
                if collapsed.contains(node.id) { collapsed.remove(node.id) } else { collapsed.insert(node.id) }
            } else {
                if expanded.contains(node.id) { expanded.remove(node.id) } else { expanded.insert(node.id) }
            }
        }
    }

    /// The first time the map appears, it opens on the lesson the learner was last in.
    private func locateOnce() {
        guard !located else { return }
        located = true
        if expanded.isEmpty && selected == nil { locate() }
    }

    private func locate() {
        let id = nav.lessonID ?? store.events.last(where: { $0.kind == "sessionOpened" })?.lessonID
        if let course = store.courses.first(where: { $0.lessons.contains { $0.id == id } }),
           let lesson = course.lessons.first(where: { $0.id == id }), let point = lesson.points.first {
            collapsed.remove(course.id)
            expanded.insert(point.branchID)
            selected = point.id
        } else {
            selected = store.courses.first?.id
        }
        zoom = 1
        if let node = nodes.first(where: { $0.id == selected }) {
            offset = CGSize(width: 0, height: min(0, 360 - node.position.y))
        }
    }
}

/// A quiet dot grid behind the map.
private struct MapDotGrid: View {
    var body: some View {
        Canvas { context, size in
            for x in stride(from: CGFloat(10), through: size.width, by: 24) {
                for y in stride(from: CGFloat(10), through: size.height, by: 24) {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)), with: .color(Theme.hairline))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Curves from each node to its parent: in the course's tint toward skills, neutral toward points.
private struct MapConnections: View {
    let nodes: [MapNode]

    var body: some View {
        Canvas { context, _ in
            var byID: [UUID: MapNode] = [:]
            for node in nodes { byID[node.id] = node }
            for node in nodes {
                guard let parentID = node.parent, let parent = byID[parentID] else { continue }
                let start = CGPoint(x: parent.position.x + halfWidth(parent), y: parent.position.y)
                let end = CGPoint(x: node.position.x - halfWidth(node), y: node.position.y)
                let middle: CGFloat = (start.x + end.x) / 2
                var path = Path()
                path.move(to: start)
                path.addCurve(to: end, control1: CGPoint(x: middle, y: start.y), control2: CGPoint(x: middle, y: end.y))
                let color: Color = node.kind == .skill ? Theme.tint(for: node.course.id).opacity(0.45) : Theme.inkTertiary.opacity(0.4)
                context.stroke(path, with: .color(color), lineWidth: 1.5)
            }
        }
        .accessibilityHidden(true)
    }

    private func halfWidth(_ node: MapNode) -> CGFloat {
        switch node.kind {
        case .course: return MapMetrics.courseWidth / 2
        case .skill: return MapMetrics.skillWidth / 2
        case .point: return MapMetrics.pointWidth / 2
        }
    }
}

struct ChallengeSheet: View {
    @ObservedObject var clock: StudyClock
    @ObservedObject var store: LearningStore
    @ObservedObject var ai: AIService
    let course: Course
    let branch: SkillBranch
    @Environment(\.dismiss) var dismiss
    @State private var level = 1
    @State private var lesson: Lesson?
    @State private var questions = [PracticeQuestion]()
    @StateObject private var activity = GenerationActivity()
    @State private var error: String?
    private var evidence: [StudyEvent] { CourseProgress(course: course, store: store).evidence(branch) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            header
            levelPicker
            if let lesson {
                ScrollView {
                    PracticePanel(store: store, ai: ai, course: course, lesson: lesson, questions: questions)
                }
                ChallengeClaimBar(store: store, lesson: lesson, questions: questions, fresh: fresh) { answers in
                    award(lesson, answers: answers)
                }
            } else {
                setup
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: 640, height: 600)
        .background(Theme.canvas)
        .interactionSurface(.challenge)
        .onDisappear {
            activity.cancel()
            clock.end()
        }
        .problem($error)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow(L("app.challenge"), tint: Theme.tint(for: course.id))
                Text(verbatim: branch.title)
                    .font(Theme.display(24, weight: .semibold, for: branch.title))
                    .foregroundStyle(Theme.ink)
            }
            Spacer()
            Button(L("app.close")) { activity.cancel(); dismiss() }
                .buttonStyle(.boSecondary)
                .keyboardShortcut(.cancelAction)
        }
    }

    private var levelPicker: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L("app.challengeLevel")).font(Theme.Fonts.bodyStrong).foregroundStyle(Theme.ink)
            HStack(spacing: Theme.Space.s) {
                ForEach(1...5, id: \.self) { step in
                    Button(levelName(step)) { level = step }
                        .buttonStyle(.boChip(selected: level == step))
                }
            }
            .disabled(lesson != nil || activity.isRunning)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(verbatim: branch.levels.indices.contains(level - 1) ? branch.levels[level - 1] : "")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("app.challengeRule"))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.sunken, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
        }
    }

    @ViewBuilder private var setup: some View {
        if !ai.isConfigured { ProviderSettingsView(ai: ai) }
        if activity.isVisible {
            GenerationProgressPanel(activity: activity, canResume: ai.isConfigured) { start() }
        } else {
            Button(L("app.startChallenge")) { start() }
                .buttonStyle(.boPrimary)
                .disabled(!ai.isConfigured)
        }
        if !evidence.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(evidence) { event in ChallengeEvidenceRow(event: event) }
                }
            }
        }
        Spacer(minLength: 0)
    }

    private func fresh() {
        lesson = nil
        questions = []
        clock.end()
    }

    private func start() {
        guard ai.isConfigured else { return }
        let requestedLevel = level
        activity.start(.challenge, ai: ai, onError: { error = $0.localizedDescription }) { progress in
            var details = ai.metadata
            let items = try await ai.challenge(course: course, branch: branch, level: requestedLevel, progress: progress)
            try Task.checkCancellation()
            let session = Lesson(
                title: branch.title, points: course.points.filter { $0.branchID == branch.id })
            details["assessment"] = String(decoding: try JSONEncoder().encode(items), as: UTF8.self)
            details["branchID"] = branch.id.uuidString
            details["level"] = String(requestedLevel)
            try store.record("challenge", course: course.id, lesson: session, details: details)
            questions = items
            lesson = session
            clock.begin(store: store, courseID: course.id, lesson: session, activity: "challenge")
        }
    }

    private func award(_ session: Lesson, answers: [StudyEvent]) {
        do {
            let revisions = course.lessons.filter { $0.points.contains { $0.branchID == branch.id } }.map {
                $0.revision.uuidString
            }
            try store.record(
                "mastery", course: course.id, lesson: session,
                details: [
                    "branchID": branch.id.uuidString, "level": String(level),
                    "revisions": revisions.sorted().joined(separator: ","),
                    "requirements": branch.levels.prefix(level).joined(separator: "\n"),
                    "answerIDs": answers.map { $0.id.uuidString }.joined(separator: ","),
                    "assessment": String(decoding: try JSONEncoder().encode(questions), as: UTF8.self),
                ])
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Start over, or record the level once every question was passed on its own at the first attempt.
private struct ChallengeClaimBar: View {
    @ObservedObject var store: LearningStore
    let lesson: Lesson
    let questions: [PracticeQuestion]
    let fresh: () -> Void
    let claim: ([StudyEvent]) -> Void

    var body: some View {
        let latest: [StudyEvent] = store.events.filter {
            $0.kind == "answer" && $0.lessonID == lesson.id && $0.revision == lesson.revision
        }
        let passed: Bool = qualifiesForLevel(questionIDs: questions.map(\.id), attempts: latest)
        HStack {
            Button(L("app.freshChallenge"), action: fresh)
                .buttonStyle(.boSecondary)
            Spacer()
            Button(L("app.claimLevel")) { claim(latest) }
                .buttonStyle(.boPrimary)
                .disabled(!passed)
        }
    }
}

private struct ChallengeEvidenceRow: View {
    let event: StudyEvent

    var body: some View {
        let level: Int = Int(event.details["level"] ?? "") ?? 0
        DisclosureGroup {
            if let raw = event.details["assessment"],
               let exam = try? JSONDecoder().decode([PracticeQuestion].self, from: Data(raw.utf8)) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    ForEach(exam) { question in
                        Text(verbatim: question.prompt).font(Theme.Fonts.callout).foregroundStyle(Theme.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } label: {
            Label(levelName(level) + " · " + Presentation.date(event.date), systemImage: "rosette")
                .font(Theme.Fonts.bodyStrong)
                .foregroundStyle(Theme.ink)
        }
        .padding(Theme.Space.m)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous))
    }
}
