import Foundation

/// Model input, visible turns, and reset events belong to exactly one lesson revision.
struct TutorScope: Hashable {
    let courseID: UUID
    let lessonID: UUID
    let revision: UUID

    init(courseID: UUID, lesson: Lesson) {
        self.courseID = courseID
        lessonID = lesson.id
        revision = lesson.revision
    }

    func contains(_ event: StudyEvent) -> Bool {
        event.courseID == courseID && event.lessonID == lessonID && event.revision == revision
    }
}

struct TutorHistory {
    let resetID: String?
    let exchanges: [StudyEvent]

    init(scope: TutorScope, events: [StudyEvent]) {
        let scoped = events.filter(scope.contains)
        let reset = scoped.last(where: { $0.kind == "tutorCleared" })?.id.uuidString
        resetID = reset
        exchanges = scoped.filter { $0.kind == "tutor" && $0.details["conversationID"] == reset }
    }

    var recentContext: String {
        exchanges.suffix(3)
            .map { ($0.details["question"] ?? "") + "\n" + ($0.details["reply"] ?? "") }
            .joined(separator: "\n")
    }
}
