import Charts
import SwiftUI

struct JapaneseDailyView: View {
    @ObservedObject var store: LearningStore
    let course: Course
    var ai: AIService? = nil
    var settings: () -> Void = {}
    @Environment(\.zenMode) private var zenMode
    @State private var showTutor = false
    @AppStorage("preferredTutorWidth") private var tutorWidth = 0.0
    @State private var draggedTutorWidth: CGFloat?
    @StateObject private var speech = JapaneseSpeech()
    @State private var pool: [JapaneseItem] = []
    @State private var queue: [JapaneseItem] = []
    @State private var selected: Set<Int> = []
    @State private var outcome: Bool?
    @State private var due: Date?
    @State private var limit = 5
    @State private var placement = false
    @State private var tested = 0
    @State private var familiar = 0
    @State private var done = 0
    @State private var hinted = false
    @State private var guessed = false
    @State private var error: String?
    @State private var showHistory = false
    @State private var showSettings = false
    @State private var historyCard: String?
    @State private var reviewOnly = false
    @State private var feedbackTarget: StudyFeedbackTarget?
    @State private var adjustmentChanged = false

    private var item: JapaneseItem? { queue.first }
    private var events: [StudyEvent] { JapaneseReview.activeEvents(store.events, course: course) }
    private var configPath: String { "courses/\(course.id.uuidString)/language/daily-limit.json" }
    private var visited: [JapaneseItem] {
        var seen = Set<String>()
        let ids = Set(events.map { $0.details["cardID"] ?? "" })
        return pool.filter { $0.question.kind.isVocabulary && ids.contains($0.cardID) && seen.insert($0.cardID).inserted }
    }

    private var tutorLesson: Lesson? {
        guard let item else { return nil }
        return item.lesson ?? Lesson(id: item.id, title: item.question.term ?? item.question.prompt, revision: item.id)
    }

    var body: some View {
        GeometryReader { proxy in
            let preferred = draggedTutorWidth ?? (tutorWidth > 0 ? CGFloat(tutorWidth) : nil)
            let layout = StudyLayout(width: proxy.size.width, route: false, tutor: showTutor, zen: zenMode,
                                     preferredTutorWidth: preferred)
            HStack(spacing: 0) {
                dailyContent.frame(maxWidth: .infinity, maxHeight: .infinity)
                if showTutor, let ai, let lesson = tutorLesson {
                    TutorResizeHandle(width: layout.tutorWidth, change: { draggedTutorWidth = $0 },
                                      finish: { tutorWidth = Double($0); draggedTutorWidth = nil })
                    TutorPanel(store: store, course: course, lesson: lesson, ai: ai, exerciseContext: currentContext,
                               questionID: item?.id, settings: settings, close: { showTutor = false })
                        .id(TutorScope(courseID: course.id, lesson: lesson))
                        .frame(width: layout.tutorWidth)
                }
            }
        }
        .frame(maxWidth: zenMode ? 1440 : .infinity)
        .frame(maxWidth: .infinity)
        .background(Theme.canvas)
        .sheet(item: $feedbackTarget, onDismiss: {
            guard adjustmentChanged else { return }
            adjustmentChanged = false
            if placement {
                let allowed = JapaneseReview.practicePool(pool, store: store, course: course)
                let previous = item?.id
                let rerouted = queue.compactMap { card in allowed.first { $0.id == card.id } }
                queue = rerouted.filter { !$0.deferred } + rerouted.filter(\.deferred)
                if item?.id != previous { clearSelection() }
            } else { reloadQueue() }
        }) { target in
            StudyFeedbackSheet(store: store, course: course, target: target) { adjustmentChanged = true }
        }
    }

    private var dailyContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                DailyHeader(course: course, summary: sessionSummary, placement: placement, showSettings: $showSettings,
                            showsTutorToggle: ai != nil && item != nil, tutorOn: showTutor,
                            toggleTutor: { showTutor.toggle() }) {
                    sessionSettings
                }
                if let item {
                    card(item)
                } else {
                    finish
                }
                secondaryActions
                if showHistory { historyView }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.danger)
                }
            }
            .padding(.horizontal, zenMode ? Theme.Space.xxxl : Theme.Layout.pageMargin)
            .padding(.top, Theme.Space.xxl)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear { load() }
        .onChange(of: course.id) { _, _ in load() }
        .onChange(of: limit) { _, value in
            do { try store.savePrivateFile(try JSONEncoder().encode(value), relativePath: configPath); if !placement { reloadQueue() } }
            catch { self.error = error.localizedDescription }
        }
        .onChange(of: reviewOnly) { _, _ in reloadQueue() }
        .onChange(of: selected) { _, _ in postContext() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("BoLearnHintUsed"))) { note in
            if let id = tutorLesson?.id, note.userInfo?["lessonID"] as? UUID == id,
               let qid = note.userInfo?["questionID"] as? UUID, qid == item?.id && outcome == nil { hinted = true }
        }
        .onDisappear { clearContext(); speech.stop() }
    }

    // MARK: Header and settings

    /// What today's session holds, worked out from the saved allowance and the cards in the queue.
    private var sessionSummary: DailySummary {
        let counts = JapaneseReview.dailyCounts(store: store, course: course)
        let scene: Int = queue.filter { $0.question.kind == .grammar }.count
        return DailySummary(reviews: counts.dueWords, newWords: reviewOnly ? 0 : counts.newWords, sceneSteps: scene,
                            remaining: queue.count)
    }

    private var sessionSettings: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text(L("practice.daily.settings"))
                .font(Theme.Fonts.title3)
                .foregroundStyle(Theme.ink)
            Stepper(LF("ex.newLimit", limit), value: $limit, in: 0...30)
                .fixedSize()
            Toggle(L("ex.reviewsOnly"), isOn: $reviewOnly).toggleStyle(.checkbox)
            Text(L("practice.daily.settingsNote"))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(placement || outcome != nil)
        .padding(Theme.Space.l)
        .frame(width: 320, alignment: .leading)
    }

    // MARK: Card

    private func card(_ item: JapaneseItem) -> some View {
        let q = item.question
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            DailyCardHeader(kind: placement ? L("ex.placement") : q.kind.title,
                            symbol: placement ? "scope" : "character.book.closed", deferred: item.deferred,
                            remaining: queue.count)
            PracticePrompt(question: q)
            if q.kind == .listening, let text = q.audioText { SpeechControls(text: text, speech: speech) }
            ChoiceRows(question: q, selected: $selected, locked: outcome != nil, reveal: outcome != nil)
            if let outcome {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                result(item, correct: outcome)
            } else {
                checkRow(item)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
        .modifier(ChoiceKeyboard(optionCount: q.options.count, select: { select($0, in: q) }, confirm: { confirm(item) }))
    }

    private func checkRow(_ item: JapaneseItem) -> some View {
        HStack(spacing: Theme.Space.m) {
            Button(L("practice.check")) { grade(item, guessed: guessed) }
                .buttonStyle(.boPrimaryLarge)
                .disabled(selected.isEmpty)
            Button(L("ex.guessed")) { guessed.toggle() }
                .buttonStyle(.boChip(selected: guessed))
                .help(L("practice.guessed.help"))
            Spacer(minLength: 0)
        }
    }

    private func result(_ item: JapaneseItem, correct: Bool) -> some View {
        let q = item.question
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            PracticeOutcomeView(tone: correct ? .correct : .missed, title: L(correct ? "ex.correct" : "ex.incorrect"),
                                detail: answerLine(q), explanation: q.explanation, vocabulary: vocabulary(q), speech: speech)
            if let due {
                Label(L("ex.due") + "  " + Presentation.date(due), systemImage: "calendar")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.inkSecondary)
            }
            HStack(spacing: Theme.Space.m) {
                Button { advance() } label: { Label(L("ex.continue"), systemImage: "arrow.right") }
                    .buttonStyle(.boPrimaryLarge)
                Spacer(minLength: Theme.Space.s)
                StudyRateButton(question: true, saved: savedRating(item)) {
                    feedbackTarget = StudyFeedbackTarget(lesson: item.lesson, question: q)
                }
            }
        }
    }

    private func answerLine(_ q: PracticeQuestion) -> String {
        q.correctIndices.compactMap { q.options.indices.contains($0) ? q.options[$0] : nil }.joined(separator: " · ")
    }

    private func vocabulary(_ q: PracticeQuestion) -> StudyVocabulary? {
        guard let example = q.example else { return nil }
        let speechText: String = q.kind == .grammar ? q.audioText ?? example : example
        return StudyVocabulary(term: q.term, reading: q.reading ?? "", meaning: q.meaning, example: example,
                               speechText: speechText)
    }

    private func savedRating(_ item: JapaneseItem) -> FeedbackDifficulty? {
        CourseProgress(course: course, store: store).adaptation.feedback(lesson: item.lesson, question: item.question)?.difficulty
    }

    // MARK: Finish and secondary actions

    private var finish: some View {
        DailyFinish(placement: placement, done: done, tested: tested, familiar: familiar, nextDue: nextDue) {
            placement = false
            reloadQueue()
        }
    }

    /// The next day a word is due, after today's session.
    private var nextDue: Date? {
        let now = Date()
        let dates: [Date] = JapaneseReview.dailyCounts(store: store, course: course, now: now).dueDates
        return dates.filter { $0 > now }.min()
    }

    private var secondaryActions: some View {
        HStack(spacing: Theme.Space.s) {
            if placement {
                Button(L("ex.endPlacement")) { placement = false; reloadQueue() }
                    .buttonStyle(.boSecondary)
            } else {
                Button { startPlacement() } label: { Label(L("ex.tryPlacement"), systemImage: "scope") }
                    .buttonStyle(.boSecondary)
            }
            Button { showHistory.toggle() } label: {
                Label(L("ex.reviewHistory"), systemImage: "chart.xyaxis.line")
            }
            .buttonStyle(.boChip(selected: showHistory))
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var historyView: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Eyebrow(L("ex.reviewHistory"))
            if visited.isEmpty {
                Text(L("ex.noHistory"))
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.inkSecondary)
            } else {
                Picker(L("ex.word"), selection: Binding(get: { historyCard ?? visited.first?.cardID ?? "" }, set: { historyCard = $0 })) {
                    ForEach(visited, id: \.cardID) { item in Text(verbatim: item.question.term ?? "").tag(item.cardID) }
                }
                .fixedSize()
                DailyHistory(attempts: events.filter { $0.details["cardID"] == (historyCard ?? visited.first?.cardID) })
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: Behavior

    private func select(_ index: Int, in q: PracticeQuestion) {
        guard outcome == nil, q.options.indices.contains(index) else { return }
        selected = [index]
    }

    private func confirm(_ item: JapaneseItem) {
        if outcome != nil { advance() } else if !selected.isEmpty { grade(item, guessed: guessed) }
    }

    private func load() {
        error = nil; placement = false; done = 0
        do {
            if let data = try store.privateFile(relativePath: configPath) { limit = min(30, max(0, try JSONDecoder().decode(Int.self, from: data))) }
            else { limit = 5 }
        } catch { self.error = error.localizedDescription }
        do {
            pool = try JapaneseReview.pool(store: store, course: course, initializeStarter: true, includeKnown: true)
            reloadQueue()
        } catch {
            pool = []; queue = []; self.error = error.localizedDescription
        }
    }

    private func reloadQueue() {
        clearContext()
        let practicePool = JapaneseReview.practicePool(pool, store: store, course: course)
        queue = JapaneseReview.queue(pool: practicePool, events: events, limit: reviewOnly ? 0 : limit)
        if reviewOnly { queue.removeAll { !$0.question.kind.isVocabulary } }
        clearSelection()
    }

    private func clearSelection() {
        speech.stop(); selected = []; outcome = nil; due = nil; hinted = false; guessed = false; postContext()
    }

    private func startPlacement() {
        clearContext(); placement = true; tested = 0; familiar = 0
        var seen = Set<String>()
        let practicePool = JapaneseReview.practicePool(pool, store: store, course: course)
        let candidates = practicePool.filter { $0.question.kind == .placement } + practicePool.filter { $0.question.kind.isVocabulary }
        let ordered = candidates.filter { !$0.deferred } + candidates.filter(\.deferred)
        queue = Array(ordered.filter { seen.insert($0.cardID).inserted }.prefix(8))
        clearSelection()
    }

    private func grade(_ item: JapaneseItem, guessed: Bool) {
        guard outcome == nil, !selected.isEmpty else { return }
        let q = item.question, now = Date()
        let correct = q.matches(selected)
        let previous = events.last { $0.details["cardID"] == item.cardID }
        let sameDay = previous.map { Calendar.current.isDate($0.date, inSameDayAs: now) } ?? false
        var data = ["questionID": q.id.uuidString, "pointID": q.pointID.uuidString, "selectedIndices": selected.sorted().map(String.init).joined(separator: ","),
                    "correct": String(correct), "hinted": String(hinted), "guess": String(guessed), "cardID": item.cardID,
                    "gradeMode": placement ? "placement" : q.kind.rawValue, "term": q.term ?? ""]
        if q.kind == .grammar { data["scene"] = item.scene; data["sceneStep"] = String(q.sceneStep ?? 1) }
        let requeue = !placement && q.kind.isVocabulary && (!correct || guessed) && !(sameDay && previous?.details["retryPending"] == "true")
        var nextDue: Date?
        if q.kind.isVocabulary {
            let knownFromPlacement = placement && correct && !guessed && !hinted && previous == nil
            let prior = knownFromPlacement ? max(1, Int(previous?.details["stage"] ?? "") ?? 1) : Int(previous?.details["stage"] ?? "")
            let next = JapaneseReview.next(previous: prior, correct: correct, guessed: guessed || hinted, sameDay: sameDay && !knownFromPlacement, now: now)
            data["stage"] = String(next.stage); data["due"] = ISO8601DateFormatter().string(from: next.due)
            data["retryPending"] = String(requeue || (placement && !correct))
            data["isNew"] = String(previous == nil && !placement)
            nextDue = next.due
        }
        do {
            try store.record(item.lesson == nil ? "japaneseReview" : "answer", course: course.id, lesson: item.lesson, details: data)
            if requeue { queue.insert(item, at: min(queue.count, 3)) }
            if placement { tested += 1; if correct && !guessed { familiar += 1 } } else { done += 1 }
            due = nextDue; outcome = correct; postContext()
        } catch { self.error = error.localizedDescription }
    }
    private func advance() {
        clearContext()
        if !queue.isEmpty { queue.removeFirst() }
        clearSelection()
    }
    private func clearContext() {
        guard let lesson = tutorLesson else { return }
        NotificationCenter.default.post(name: .practiceAssistantContext, object: nil, userInfo: ["courseID": course.id, "lessonID": lesson.id, "revision": lesson.revision, "context": ""])
    }
    private var currentContext: String {
        guard let q = item?.question else { return "" }
        let chosen = selected.sorted().compactMap { q.options.indices.contains($0) ? q.options[$0] : nil }
        return [q.prompt, q.options.joined(separator: "\n"), chosen.joined(separator: " · "),
                outcome == nil ? "" : q.explanation].joined(separator: "\n")
    }
    private func postContext() {
        guard let lesson = tutorLesson, let item else { return }
        NotificationCenter.default.post(name: .practiceAssistantContext, object: nil, userInfo: ["courseID": course.id, "lessonID": lesson.id, "revision": lesson.revision, "questionID": item.id, "context": currentContext])
    }
}
