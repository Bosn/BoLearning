import Foundation

enum HistoryLessonKind: Hashable { case lesson, dailyJapanese, challenge }
enum HistoryChapterKind: Hashable { case chapter, archived, dailyJapanese, challenge }
enum HistoryLessonStatus { case inProgress, earned, known, mixed, deferred }

struct HistoryLessonID: Hashable {
    let kind: HistoryLessonKind
    let subjectID: UUID?
    let revision: UUID?
}
struct HistoryChapterID: Hashable {
    let kind: HistoryChapterKind
    let chapterID: UUID?
}

struct HistoryLessonSummary: Identifiable {
    let id: HistoryLessonID
    var kind: HistoryLessonKind { id.kind }
    let title: String?
    let lesson: Lesson?
    let isArchived: Bool
    let status: HistoryLessonStatus
    let read: Bool
    let openedOnly: Bool
    let attempted: Int
    let requiredAttempted: Int
    let passed: Int
    let required: Int?
    let knownQuestions: Int
    let supplementalPassed: Int
    let reviewCount: Int
    let masteredLevel: Int?
    let lastStudied: Date
    let seconds: Double
}

struct HistoryChapterSummary: Identifiable {
    let id: HistoryChapterID
    var kind: HistoryChapterKind { id.kind }
    let title: String?
    let lessons: [HistoryLessonSummary]
    let totalLessons: Int?
    let completedLessons: Int?
    let knownOrMixedLessons: Int?
    let lastStudied: Date
    let seconds: Double
}

struct HistoryCourseSummary: Identifiable {
    let course: Course
    var id: UUID { course.id }
    let chapters: [HistoryChapterSummary]
    let lastStudied: Date
    let seconds: Double
    var studiedLessons: Int { chapters.flatMap(\.lessons).filter { $0.kind == .lesson && !$0.openedOnly }.count }
}

@MainActor
enum HistorySummary {
    private struct Location {
        let chapter: Chapter
        let lesson: Lesson
        let archived: Bool
    }
    private struct AssessmentID: Decodable { let id: UUID }

    static func courses(in store: LearningStore, includeCleared: Bool = false, now: Date = .now) throws -> [HistoryCourseSummary] {
        let visible = Dictionary(grouping: includeCleared ? store.events : store.visibleEvents, by: \.courseID)
        let history = Dictionary(grouping: store.events, by: \.courseID)
        let summaries = try store.courses.compactMap { course -> HistoryCourseSummary? in
            guard let window = visible[course.id], let full = history[course.id] else { return nil }
            return try summarize(course: course, store: store, visible: window, full: full, now: now)
        }
        return summaries.sorted { $0.lastStudied > $1.lastStudied }
    }

    private static func summarize(course: Course, store: LearningStore, visible: [StudyEvent], full: [StudyEvent], now: Date) throws -> HistoryCourseSummary? {
        var sessions = Set<UUID>()
        for event in full where event.kind == "challenge" || event.kind == "mastery" {
            if let id = event.lessonID { sessions.insert(id) }
        }
        var starterIDs = Set<UUID>()
        if course.targetLanguage == "ja", visible.contains(where: { $0.kind == "tutor" && $0.lessonID != nil && $0.lessonID == $0.revision }) {
            starterIDs = Set(try JapaneseReview.starters(store: store, course: course).map(\.id))
        }
        func key(_ event: StudyEvent) -> HistoryLessonID? {
            switch event.kind {
            case "japaneseReview" where event.lessonID == nil,
                 "studyTime" where event.lessonID == nil && event.details["activity"] == "dailyPractice",
                 "tutor" where event.lessonID == event.revision && event.lessonID.map(starterIDs.contains) == true:
                return HistoryLessonID(kind: .dailyJapanese, subjectID: nil, revision: nil)
            case "mastery", "challenge":
                return HistoryLessonID(kind: .challenge, subjectID: event.lessonID ?? branchID(event) ?? event.id, revision: event.revision)
            case "read", "answer", "studyTime", "sessionOpened", "codeRun", "tutor":
                guard let id = event.lessonID else { return nil }
                let challenge = sessions.contains(id) || event.details["activity"] == "challenge"
                return HistoryLessonID(kind: challenge ? .challenge : .lesson, subjectID: id, revision: event.revision)
            default: return nil
            }
        }
        var displayed: [HistoryLessonID: [StudyEvent]] = [:]
        for event in visible where event.kind != "challenge" { // A generated assessment alone has no study evidence.
            if event.kind == "studyTime" && duration(event) == nil { continue }
            if let id = key(event) { displayed[id, default: []].append(event) }
        }
        guard !displayed.isEmpty else { return nil }
        var evidence: [HistoryLessonID: [StudyEvent]] = [:]
        for event in full {
            if let id = key(event), displayed[id] != nil { evidence[id, default: []].append(event) }
        }
        var locations: [HistoryLessonID: Location] = [:]
        var branchTitles: [UUID: String] = [:]
        func index(_ outline: Course, archived: Bool) {
            for branch in outline.branches where branchTitles[branch.id] == nil { branchTitles[branch.id] = branch.title }
            for chapter in outline.chapters {
                for lesson in chapter.lessons {
                    let id = HistoryLessonID(kind: .lesson, subjectID: lesson.id, revision: lesson.revision)
                    if locations[id] == nil { locations[id] = Location(chapter: chapter, lesson: lesson, archived: archived) }
                }
            }
        }
        index(course, archived: false)
        let missingLesson = displayed.keys.contains { $0.kind == .lesson && locations[$0] == nil }
        let missingBranch = evidence.values.flatMap { $0 }.compactMap(branchID).contains { branchTitles[$0] == nil }
        if missingLesson || missingBranch {
            for archive in try store.archives(course: course.id) { index(archive.course, archived: true) }
        }
        let adaptation = CourseAdaptation(course: course, store: store, events: full)
        var rows: [HistoryChapterID: [HistoryLessonSummary]] = [:]
        var chapterTitles: [HistoryChapterID: String] = [:]
        var chapterActivity: [HistoryChapterID: [StudyEvent]] = [:]
        for (id, activity) in displayed {
            let records = evidence[id] ?? activity
            let location = locations[id]
            let chapterKind: HistoryChapterKind
            switch id.kind {
            case .lesson: chapterKind = location?.archived == false ? .chapter : .archived
            case .dailyJapanese: chapterKind = .dailyJapanese
            case .challenge: chapterKind = .challenge
            }
            let chapterID = HistoryChapterID(kind: chapterKind, chapterID: location?.chapter.id)
            chapterTitles[chapterID] = location?.chapter.title
            let row = summarizeRow(id: id, activity: activity, records: records, location: location,
                                   branchTitles: branchTitles, course: course, store: store, adaptation: adaptation, now: now)
            rows[chapterID, default: []].append(row)
            chapterActivity[chapterID, default: []].append(contentsOf: activity)
        }
        let chapters = rows.map { id, values in
            let sorted = values.sorted { $0.lastStudied > $1.lastStudied }
            let current = id.kind == .chapter ? course.chapters.first { $0.id == id.chapterID } : nil
            let counts = current.map { chapterCounts($0, course: course, store: store, adaptation: adaptation) }
            return HistoryChapterSummary(id: id, title: chapterTitles[id], lessons: sorted,
                                         totalLessons: current?.lessons.count, completedLessons: counts?.completed,
                                         knownOrMixedLessons: counts?.known,
                                         lastStudied: sorted[0].lastStudied, seconds: effectiveDuration(chapterActivity[id] ?? []))
        }.sorted { $0.lastStudied > $1.lastStudied }
        return HistoryCourseSummary(course: course, chapters: chapters, lastStudied: chapters[0].lastStudied,
                                    seconds: effectiveDuration(displayed.values.flatMap { $0 }))
    }

    private static func chapterCounts(_ chapter: Chapter, course: Course, store: LearningStore,
                                      adaptation: CourseAdaptation) -> (completed: Int, known: Int) {
        let progress = CourseProgress(course: course, store: store)
        var completed = 0, known = 0
        for lesson in chapter.lessons {
            let required = store.questions(course: course.id, lesson: lesson)
            let passed = progress.passedQuestions(lesson)
            if !required.isEmpty && required.allSatisfy({ passed.contains($0.id.uuidString) }) {
                completed += 1
            } else if adaptation.isKnown(lesson) ||
                        (!required.isEmpty && required.allSatisfy({ passed.contains($0.id.uuidString) || adaptation.isKnown($0, lesson: lesson) })) {
                completed += 1
                known += 1
            }
        }
        return (completed, known)
    }

    private static func summarizeRow(id: HistoryLessonID, activity: [StudyEvent], records: [StudyEvent],
                                     location: Location?, branchTitles: [UUID: String], course: Course, store: LearningStore,
                                     adaptation: CourseAdaptation, now: Date) -> HistoryLessonSummary {
        let answers = records.filter { $0.kind == "answer" || $0.kind == "japaneseReview" }
        var attempted = Set<UUID>(), passed = Set<UUID>(), latest: [String: StudyEvent] = [:]
        for event in answers {
            guard let q = event.details["questionID"].flatMap(UUID.init(uuidString:)) else { continue }
            attempted.insert(q)
            if event.details["correct"] == "true" { passed.insert(q) }
            if let source = event.details["confirmedSourceID"].flatMap(UUID.init(uuidString:)) {
                passed.insert(source)
                latest = latest.filter { id, entry in id != source.uuidString && entry.details["sourceQuestionID"] != source.uuidString }
            }
            let subject = event.details["cardID"] ?? q.uuidString
            if latest[subject].map({ $0.date <= event.date }) != false { latest[subject] = event }
        }
        var required = Set<UUID>(), known = Set<UUID>(), supplementary = Set<UUID>(), exemptFromReview = Set<UUID>()
        var title = location?.lesson.title, archived = id.kind == .lesson && location?.archived != false
        var markedLesson = false, deferred = false, masteredLevel: Int?
        if let lesson = location?.lesson {
            let base = store.questions(course: course.id, lesson: lesson)
            required = Set(base.map(\.id))
            markedLesson = adaptation.isKnown(lesson)
            deferred = adaptation.isLater(lesson)
            let allQuestions = store.allPracticeQuestions(course: course.id, lesson: lesson)
            exemptFromReview = Set(allQuestions.filter { adaptation.isKnown($0, lesson: lesson) }.map(\.id))
            known = exemptFromReview.intersection(required).subtracting(passed)
            supplementary = Set(allQuestions.map(\.id)).subtracting(required)
        } else if id.kind == .dailyJapanese {
            let starters = (try? JapaneseReview.starters(store: store, course: course)) ?? []
            exemptFromReview = Set(starters.filter { adaptation.isKnown($0.question) }.map(\.id))
        } else if id.kind == .challenge {
            let branch = records.compactMap(branchID).first
            title = branch.flatMap { branchTitles[$0] }
            archived = branch.map { id in !course.branches.contains { $0.id == id } } ?? false
            let awards = records.filter { $0.kind == "mastery" }
            if !awards.isEmpty {
                let supported = course.branches.first(where: { $0.id == branch }).map {
                    Set(CourseProgress(course: course, store: store).evidence($0).map(\.id))
                } ?? []
                archived = !awards.contains { supported.contains($0.id) }
            }
            for event in records where event.kind == "mastery" || event.kind == "challenge" {
                if let raw = event.details["assessment"], let ids = try? JSONDecoder().decode([AssessmentID].self, from: Data(raw.utf8)) {
                    required.formUnion(ids.map(\.id))
                }
                if event.kind == "mastery", let level = Int(event.details["level"] ?? ""), (1...5).contains(level) {
                    masteredLevel = max(masteredLevel ?? 0, level)
                }
            }
        }
        let passedRequired = passed.intersection(required)
        let status: HistoryLessonStatus
        if masteredLevel != nil || (id.kind == .lesson && !required.isEmpty && required == passedRequired) { status = .earned }
        else if markedLesson || (!required.isEmpty && known == required) { status = .known }
        else if !known.isEmpty && required.isSubset(of: known.union(passedRequired)) { status = .mixed }
        else if deferred { status = .deferred }
        else { status = .inProgress }

        let needsReview = latest.values.filter { event in
            guard !archived, !markedLesson,
                  let questionID = event.details["questionID"].flatMap(UUID.init(uuidString:)),
                  !exemptFromReview.contains(questionID) else { return false }
            if event.details["stage"] != nil, let raw = event.details["due"], let due = ISO8601DateFormatter().date(from: raw) {
                return due <= now || (event.details["retryPending"] == "true" && Calendar.current.isDate(event.date, inSameDayAs: now))
            }
            return event.details["correct"] != "true" || event.details["guess"] == "true" || event.details["hinted"] == "true"
        }.count
        return HistoryLessonSummary(id: id, title: title, lesson: location?.lesson, isArchived: archived, status: status,
            read: records.contains { $0.kind == "read" }, openedOnly: activity.allSatisfy { $0.kind == "sessionOpened" },
            attempted: attempted.count, requiredAttempted: attempted.intersection(required).count,
            passed: required.isEmpty ? passed.count : passedRequired.count, required: required.isEmpty ? nil : required.count,
            knownQuestions: known.count, supplementalPassed: passed.intersection(supplementary).count, reviewCount: needsReview,
            masteredLevel: masteredLevel, lastStudied: activity.map(\.date).max()!, seconds: effectiveDuration(activity))
    }

    private static func branchID(_ event: StudyEvent) -> UUID? { event.details["branchID"].flatMap(UUID.init(uuidString:)) }

    private static func duration(_ event: StudyEvent) -> TimeInterval? {
        guard event.kind == "studyTime", let value = event.details["seconds"].flatMap(Double.init),
              value.isFinite && value > 0 else { return nil }
        return value
    }

    private static func effectiveDuration(_ events: [StudyEvent]) -> Double {
        let intervals = events.compactMap { event -> DateInterval? in
            guard duration(event) != nil else { return nil }
            return CourseLedger.studyInterval(event)
        }.sorted { $0.start < $1.start }
        var total = 0.0, end = Date.distantPast
        for interval in intervals {
            total += max(0, interval.end.timeIntervalSince(max(end, interval.start)))
            end = max(end, interval.end)
        }
        return total
    }
}
