import Foundation

enum FeedbackDifficulty: String, CaseIterable, Codable { case easy, appropriate, hard }
enum FeedbackArrangement: String, CaseIterable, Codable { case reasonable, outOfOrder, missingPrerequisite }

struct AdaptationCandidate: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case lesson, question }
    let id: UUID
    let kind: Kind
    let title: String
    let lessonID: UUID?
    let revision: UUID?
    let pointID: UUID?
    let questionKind: PracticeKind?
    let cardID: String?

    init(lesson: Lesson) {
        id = lesson.id; kind = .lesson; title = lesson.title
        lessonID = lesson.id; revision = lesson.revision; pointID = nil; questionKind = nil; cardID = nil
    }

    init(question: PracticeQuestion, lesson: Lesson?) {
        id = question.id; kind = .question; title = question.term ?? question.prompt
        lessonID = lesson?.id; revision = lesson?.revision; pointID = question.pointID; questionKind = question.kind
        cardID = lesson == nil && question.kind.isVocabulary ? JapaneseItem(question: question).cardID : nil
    }
}

struct StudyFeedback: Identifiable {
    let id: UUID
    let date: Date
    let subject: AdaptationCandidate
    let branchIDs: Set<UUID>
    let difficulty: FeedbackDifficulty
    let arrangement: FeedbackArrangement?
}

struct AdaptationProposal: Identifiable, Codable, Equatable {
    let id: UUID
    let difficulty: FeedbackDifficulty
    let branchIDs: Set<UUID>
    let evidenceIDs: [UUID]
    var candidates: [AdaptationCandidate]
    var canAdjustDifficulty: Bool
    var reconsidering: UUID?
}

struct AdaptationDecision: Identifiable {
    let id: UUID
    let date: Date
    /// Position in the course's event sequence, for comparing with the learner's own declarations.
    var sequence = 0
    let approved: Bool
    let adjustDifficulty: Bool
    let proposal: AdaptationProposal
    let candidates: [AdaptationCandidate]
    var difficulty: FeedbackDifficulty { proposal.difficulty }
    var branchIDs: Set<UUID> { proposal.branchIDs }
}

@MainActor
struct CourseAdaptation {
    private let course: Course
    private let store: LearningStore
    private let events: [StudyEvent]
    private(set) var feedbacks: [StudyFeedback] = []
    private(set) var decisions: [AdaptationDecision] = []
    private var undone = Set<UUID>()
    private var consumed = Set<UUID>()
    /// The latest "I already know this" declaration per lesson revision, with its position in the event sequence.
    private var declarations: [String: (known: Bool, sequence: Int)] = [:]

    init(course: Course, store: LearningStore, events: [StudyEvent]) {
        self.course = course
        self.store = store
        self.events = events.filter { $0.courseID == course.id }
        var indexBySubject = [String: Int]()
        for (sequence, event) in self.events.enumerated() {
            switch event.kind {
            case "lessonDeclaredKnown", "lessonDeclarationCleared":
                guard let lessonID = event.lessonID, let revision = event.revision else { continue }
                declarations[Self.declarationKey(lessonID, revision)] = (event.kind == "lessonDeclaredKnown", sequence)
            case "learningFeedback":
                guard let subject: AdaptationCandidate = Self.decode(event.details["subject"]),
                      let difficulty = event.details["difficulty"].flatMap(FeedbackDifficulty.init(rawValue:)) else { continue }
                let key = subject.id.uuidString + (subject.revision?.uuidString ?? "")
                let index = indexBySubject[key]
                let previous = index.map { feedbacks[$0] }
                let feedback = StudyFeedback(id: previous?.id ?? event.id, date: previous?.date ?? event.date,
                    subject: subject, branchIDs: Self.ids(event.details["branchIDs"]), difficulty: difficulty,
                    arrangement: event.details["arrangement"].flatMap(FeedbackArrangement.init(rawValue:)))
                if let index { feedbacks[index] = feedback } else {
                    indexBySubject[key] = feedbacks.count
                    feedbacks.append(feedback)
                }
            case "adaptationAccepted", "adaptationDeclined":
                guard let proposal: AdaptationProposal = Self.decode(event.details["proposal"]) else { continue }
                let selected = Self.ids(event.details["candidateIDs"])
                let approved = event.kind == "adaptationAccepted"
                let adjustDifficulty = approved && proposal.canAdjustDifficulty && event.details["adjustDifficulty"] != "false"
                decisions.append(AdaptationDecision(id: event.id, date: event.date, sequence: sequence, approved: approved,
                    adjustDifficulty: adjustDifficulty, proposal: proposal,
                    candidates: proposal.candidates.filter { selected.contains($0.id) }))
                consumed.formUnion(proposal.evidenceIDs)
            case "adaptationUndone":
                if let id = event.details["decisionID"].flatMap(UUID.init(uuidString:)) { undone.insert(id) }
            default: continue
            }
        }
    }

    private static func decode<T: Decodable>(_ value: String?) -> T? {
        value.flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
    }

    private static func ids(_ value: String?) -> Set<UUID> {
        Set((value ?? "").split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }

    var activeDecisions: [AdaptationDecision] { decisions.filter { $0.approved && !undone.contains($0.id) } }

    func isUndone(_ decisionID: UUID) -> Bool { undone.contains(decisionID) }

    func feedback(lesson: Lesson?, question: PracticeQuestion? = nil) -> StudyFeedback? {
        feedbacks.last { $0.subject.id == (question?.id ?? lesson?.id) && $0.subject.revision == lesson?.revision }
    }

    var courseDifficultyOffset: Int { offset(for: nil) }
    func difficultyOffset(for branchID: UUID) -> Int { offset(for: branchID) }

    private func offset(for branchID: UUID?) -> Int {
        activeDecisions.reduce(0) { level, decision in
            guard decision.adjustDifficulty,
                  decision.branchIDs.isEmpty || branchID.map(decision.branchIDs.contains) == true else { return level }
            return max(-2, min(2, level + (decision.difficulty == .easy ? 1 : -1)))
        }
    }

    private func latestDecision(for subject: AdaptationCandidate) -> AdaptationDecision? {
        activeDecisions.last { decision in
            decision.candidates.contains { candidate in
                guard candidate.lessonID == subject.lessonID, candidate.revision == subject.revision else { return false }
                return candidate.id == subject.id || candidate.kind == .lesson ||
                    (candidate.cardID != nil && candidate.cardID == subject.cardID)
            }
        }
    }

    private func selected(_ subject: AdaptationCandidate, difficulty: FeedbackDifficulty) -> Bool {
        latestDecision(for: subject)?.difficulty == difficulty
    }

    private static func declarationKey(_ lessonID: UUID, _ revision: UUID) -> String {
        lessonID.uuidString + "/" + revision.uuidString
    }

    /// The learner's own word about a lesson revision, when it is newer than every route decision covering the subject.
    /// A newest cleared declaration means "not known", even when an older accepted suggestion said otherwise.
    private func declaration(for subject: AdaptationCandidate) -> Bool? {
        guard let lessonID = subject.lessonID, let revision = subject.revision,
              let declared = declarations[Self.declarationKey(lessonID, revision)] else { return nil }
        if let decision = latestDecision(for: subject), decision.sequence > declared.sequence { return nil }
        return declared.known
    }

    private func known(_ subject: AdaptationCandidate) -> Bool {
        declaration(for: subject) ?? selected(subject, difficulty: .easy)
    }

    private func deferred(_ subject: AdaptationCandidate) -> Bool {
        declaration(for: subject) == true ? false : selected(subject, difficulty: .hard)
    }

    /// The learner said they already know this lesson revision and has not taken it back.
    func isDeclaredKnown(_ lesson: Lesson) -> Bool {
        declarations[Self.declarationKey(lesson.id, lesson.revision)]?.known == true
    }

    func isKnown(_ lesson: Lesson) -> Bool { known(AdaptationCandidate(lesson: lesson)) }
    func isDeferred(_ lesson: Lesson) -> Bool { deferred(AdaptationCandidate(lesson: lesson)) }
    func isKnown(_ question: PracticeQuestion, lesson: Lesson? = nil) -> Bool {
        known(AdaptationCandidate(question: question, lesson: lesson))
    }
    func isDeferred(_ question: PracticeQuestion, lesson: Lesson? = nil) -> Bool {
        deferred(AdaptationCandidate(question: question, lesson: lesson))
    }

    var orderedLessons: [Lesson] {
        let deferred = Set(course.lessons.filter(isLater).map(\.id))
        return course.lessons.filter { !deferred.contains($0.id) } + course.lessons.filter { deferred.contains($0.id) }
    }

    /// A partially studied lesson also moves to the end once only postponed exercises remain.
    func isLater(_ lesson: Lesson) -> Bool {
        if isDeferred(lesson) { return true }
        guard activeDecisions.contains(where: { $0.difficulty == .hard && $0.candidates.contains { $0.lessonID == lesson.id } }) else { return false }
        let passed = Set(events.filter { $0.kind == "answer" && $0.lessonID == lesson.id &&
            $0.revision == lesson.revision && $0.details["correct"] == "true" }.compactMap { $0.details["questionID"] })
        let remaining = store.questions(course: course.id, lesson: lesson).filter {
            !passed.contains($0.id.uuidString) && !isKnown($0, lesson: lesson)
        }
        return !remaining.isEmpty && remaining.allSatisfy { isDeferred($0, lesson: lesson) }
    }

    private func applicableBranches(_ ids: Set<UUID>) -> Set<UUID> {
        ids.intersection(course.branches.map(\.id))
    }

    private func canAdjust(_ difficulty: FeedbackDifficulty, branches: Set<UUID>) -> Bool {
        let offsets = branches.isEmpty ? [courseDifficultyOffset] : branches.map(difficultyOffset)
        return offsets.contains { difficulty == .easy ? $0 < 2 : $0 > -2 }
    }

    fileprivate func current(_ subject: AdaptationCandidate) -> Bool {
        guard let id = subject.lessonID else { return course.targetLanguage == "ja" }
        return course.lessons.contains { $0.id == id && $0.revision == subject.revision }
    }

    var pendingProposal: AdaptationProposal? {
        // Re-rating a past interaction updates its original position. A consumed observation
        // still delimits the streak after an undo or an edit to that observation.
        let boundary = feedbacks.lastIndex { consumed.contains($0.id) }
        let remaining = feedbacks.dropFirst(boundary.map { $0 + 1 } ?? 0).filter { current($0.subject) }
        guard let last = remaining.last, last.difficulty != .appropriate else { return nil }
        let streak = remaining.reversed().prefix { $0.difficulty == last.difficulty }.reversed()
        guard streak.count >= 3 else { return nil }
        let evidence = Array(streak.prefix(3))
        let overlap = evidence.dropFirst().reduce(evidence[0].branchIDs) { $0.intersection($1.branchIDs) }
        let scope = applicableBranches(overlap.isEmpty ? Set(evidence.flatMap(\.branchIDs)) : overlap)
        let proposal = AdaptationProposal(id: evidence[2].id, difficulty: last.difficulty, branchIDs: scope,
            evidenceIDs: evidence.map(\.id), candidates: suggestions(evidence, scope: scope, difficulty: last.difficulty),
            canAdjustDifficulty: canAdjust(last.difficulty, branches: scope))
        return proposal.canAdjustDifficulty || !proposal.candidates.isEmpty ? proposal : nil
    }

    func proposalToReconsider(_ decisionID: UUID) -> AdaptationProposal? {
        guard let decision = decisions.first(where: { $0.id == decisionID }), !decision.approved,
              decisions.last(where: { $0.proposal.id == decision.proposal.id })?.id == decisionID else { return nil }
        var proposal = decision.proposal
        guard proposal.branchIDs.isSubset(of: Set(course.branches.map(\.id))),
              proposal.evidenceIDs.allSatisfy({ id in feedbacks.contains { $0.id == id && current($0.subject) } }) else { return nil }
        proposal.reconsidering = decisionID
        proposal.candidates = proposal.candidates.filter { current($0) && !selected($0, difficulty: proposal.difficulty) }
        proposal.canAdjustDifficulty = canAdjust(proposal.difficulty, branches: proposal.branchIDs)
        return proposal.canAdjustDifficulty || !proposal.candidates.isEmpty ? proposal : nil
    }

    private func suggestions(_ evidence: [StudyFeedback], scope: Set<UUID>, difficulty: FeedbackDifficulty) -> [AdaptationCandidate] {
        let subjects = evidence.map(\.subject)
        let easy = difficulty == .easy
        let sourcePoints = Set(subjects.compactMap(\.pointID))
        let evidenceIDs = Set(subjects.map(\.id))
        let revisions = Dictionary(uniqueKeysWithValues: course.lessons.map { ($0.id, $0.revision) })
        let attempts = events.filter { event in
            guard event.kind == "answer" || event.kind == "japaneseReview" else { return false }
            guard let lessonID = event.lessonID else { return event.kind == "japaneseReview" }
            return revisions[lessonID] == event.revision
        }
        let passed = Set(attempts.filter { $0.details["correct"] == "true" }.compactMap { $0.details["questionID"].flatMap(UUID.init(uuidString:)) })
        let currentFeedback = feedbacks.filter { current($0.subject) }
        let studied = Set(currentFeedback.map(\.subject.id)).union(attempts.compactMap { $0.details["questionID"].flatMap(UUID.init(uuidString:)) })
        let studiedCards = Set(currentFeedback.compactMap(\.subject.cardID)).union(attempts.compactMap { $0.details["cardID"] })
        var result: [AdaptationCandidate] = []
        func offer(_ candidate: AdaptationCandidate) {
            if result.count < 6, result.filter({ $0.kind == candidate.kind }).count < 4,
               !(easy ? known(candidate) : selected(candidate, difficulty: difficulty)),
               !result.contains(where: { $0.id == candidate.id || ($0.cardID != nil && $0.cardID == candidate.cardID) }) {
                result.append(candidate)
            }
        }
        if subjects.allSatisfy({ $0.lessonID == nil }) {
            let starters = (try? JapaneseReview.starters(store: store, course: course)) ?? []
            let kinds = Set(starters.filter { evidenceIDs.contains($0.id) }.map(\.question.kind))
            let related = starters.filter { kinds.contains($0.question.kind) }
            let ordered = related.filter { evidenceIDs.contains($0.id) } + related.filter { !evidenceIDs.contains($0.id) }
            for item in ordered {
                let ratedHard = !easy && evidenceIDs.contains(item.id)
                // The bundled starter course was authored as beginner practice, including old decks without levels.
                let similarStarter = easy && !studied.contains(item.id) && !studiedCards.contains(item.cardID) && (item.question.difficultyLevel ?? 1) <= 2
                if ratedHard || similarStarter {
                    offer(AdaptationCandidate(question: item.question, lesson: nil))
                }
            }
            return result
        }
        let sourceLessons = Set(subjects.compactMap(\.lessonID))
        let anchorIndex = course.lessons.firstIndex { $0.id == subjects.last?.lessonID } ?? 0
        let future = course.lessons.dropFirst(anchorIndex + 1)
        let inspected = course.lessons.filter { sourceLessons.contains($0.id) } + future.filter { !sourceLessons.contains($0.id) }
        for lesson in inspected {
            let branches = Set(lesson.points.map(\.branchID))
            guard !scope.isEmpty, !scope.isDisjoint(with: branches) else { continue }
            let questions = store.allPracticeQuestions(course: course.id, lesson: lesson)
            let ratedLesson = subjects.contains { $0.kind == .lesson && $0.id == lesson.id }
            if !easy && ratedLesson,
               !learned(lesson, passed: passed) { offer(AdaptationCandidate(lesson: lesson)) }
            for question in questions {
                let candidate = AdaptationCandidate(question: question, lesson: lesson)
                if !easy && evidenceIDs.contains(question.id) {
                    offer(candidate)
                } else if !passed.contains(question.id) && !studied.contains(question.id) {
                    let samePoint = sourcePoints.contains(question.pointID)
                    let matchesRating = subjects.contains { subject in
                        subject.pointID == question.pointID && (subject.questionKind == question.kind ||
                            (subject.questionKind == nil && questions.contains { $0.id == subject.id && $0.kind == question.kind }))
                    }
                    let relatedLegacy = easy && question.difficultyLevel == nil && (ratedLesson || matchesRating)
                    if relatedLegacy || (samePoint || ratedLesson) && suitable(question.difficultyLevel, easy: easy) { offer(candidate) }
                }
            }
            if future.contains(where: { $0.id == lesson.id }), branches.isSubset(of: scope), !learned(lesson, passed: passed) {
                if suitable(lesson.difficultyLevel, easy: easy) { offer(AdaptationCandidate(lesson: lesson)) }
            }
            if result.count >= 6 { break }
        }
        return result
    }

    private func suitable(_ level: Int?, easy: Bool) -> Bool {
        guard let level else { return false }
        return easy ? level <= 2 : level >= 3
    }

    private func learned(_ lesson: Lesson, passed: Set<UUID>) -> Bool {
        if isKnown(lesson) { return true }
        let required = store.questions(course: course.id, lesson: lesson)
        return !required.isEmpty && required.allSatisfy { passed.contains($0.id) || isKnown($0, lesson: lesson) }
    }
}

extension LearningStore {
    func recordFeedback(course: Course, lesson: Lesson?, question: PracticeQuestion? = nil,
                        difficulty: FeedbackDifficulty, arrangement: FeedbackArrangement? = nil) throws {
        try updateAdaptation(course: course) { state in
            let subject: AdaptationCandidate
            var branches: Set<UUID> = []
            if let lesson {
                guard state.current(AdaptationCandidate(lesson: lesson)) else { throw StoreError.missingLesson }
                if let question {
                    guard self.allPracticeQuestions(course: course.id, lesson: lesson).contains(where: { $0.id == question.id }),
                          let point = lesson.points.first(where: { $0.id == question.pointID }) else { throw StoreError.missingLesson }
                    subject = AdaptationCandidate(question: question, lesson: lesson)
                    branches = [point.branchID]
                } else {
                    subject = AdaptationCandidate(lesson: lesson)
                    branches = Set(lesson.points.map(\.branchID))
                }
            } else if let question, course.targetLanguage == "ja",
                      try JapaneseReview.starters(store: self, course: course).contains(where: { $0.id == question.id }) {
                subject = AdaptationCandidate(question: question, lesson: nil)
            } else { throw StoreError.missingLesson }
            if let prior = state.feedback(lesson: lesson, question: question), prior.difficulty == difficulty, prior.arrangement == arrangement {
                return nil
            }
            var details = ["difficulty": difficulty.rawValue, "subjectTitle": subject.title,
                           "subject": String(decoding: try JSONEncoder().encode(subject), as: UTF8.self),
                           "branchIDs": branches.map(\.uuidString).sorted().joined(separator: ",")]
            details["arrangement"] = arrangement?.rawValue
            details["questionID"] = question?.id.uuidString
            details["pointID"] = question?.pointID.uuidString
            return StudyEvent(kind: "learningFeedback", courseID: course.id, lessonID: lesson?.id, revision: lesson?.revision, details: details)
        }
    }

    func decide(_ proposal: AdaptationProposal, course: Course, approve: Bool, candidateIDs: Set<UUID> = [],
                adjustDifficulty: Bool = true) throws {
        try updateAdaptation(course: course) { state in
            let current = proposal.reconsidering.flatMap(state.proposalToReconsider) ?? state.pendingProposal
            guard let current, current.id == proposal.id, current.reconsidering == proposal.reconsidering,
                  current.evidenceIDs == proposal.evidenceIDs, current.branchIDs == proposal.branchIDs,
                  current.difficulty == proposal.difficulty, current.canAdjustDifficulty == proposal.canAdjustDifficulty,
                  candidateIDs.isSubset(of: Set(current.candidates.map(\.id))),
                  current.candidates.filter({ candidateIDs.contains($0.id) }).allSatisfy(proposal.candidates.contains),
                  !approve || (adjustDifficulty && current.canAdjustDifficulty) || !candidateIDs.isEmpty else { throw StoreError.changedElsewhere }
            let selected = approve ? candidateIDs : []
            return StudyEvent(kind: approve ? "adaptationAccepted" : "adaptationDeclined", courseID: course.id,
                details: ["difficulty": current.difficulty.rawValue, "proposalID": current.id.uuidString,
                          "adjustDifficulty": String(approve && adjustDifficulty && current.canAdjustDifficulty),
                          "proposal": String(decoding: try JSONEncoder().encode(current), as: UTF8.self),
                          "candidateIDs": selected.map(\.uuidString).sorted().joined(separator: ",")])
        }
    }

    /// Records the learner's own "I already know this" for one lesson revision, or takes it back; the latest one wins, so
    /// afterwards `isKnown(lesson) == known` until a newer route decision covers the lesson. It changes the route only: it
    /// never awards a skill level and never counts as passed answers.
    func declareKnown(_ lesson: Lesson, in course: Course, known: Bool) throws {
        try updateAdaptation(course: course) { state in
            guard state.current(AdaptationCandidate(lesson: lesson)) else { throw StoreError.missingLesson }
            if state.isKnown(lesson) == known && state.isDeclaredKnown(lesson) == known { return nil }
            return StudyEvent(kind: known ? "lessonDeclaredKnown" : "lessonDeclarationCleared", courseID: course.id,
                              lessonID: lesson.id, revision: lesson.revision, details: ["lessonTitle": lesson.title])
        }
    }

    func undoAdaptation(_ decisionID: UUID, course: Course) throws {
        try updateAdaptation(course: course) { state in
            if state.isUndone(decisionID) { return nil }
            guard let decision = state.activeDecisions.first(where: { $0.id == decisionID }) else { throw StoreError.changedElsewhere }
            return StudyEvent(kind: "adaptationUndone", courseID: course.id,
                details: ["decisionID": decisionID.uuidString, "difficulty": decision.difficulty.rawValue,
                          "proposalID": decision.proposal.id.uuidString])
        }
    }
}
