import Foundation

enum StoreEdition {
    #if APP_STORE
    static let active = true
    #else
    static let active = false
    #endif
}

/// Prepare the complete library next to its destination. A failed or racing first
/// launch must never replace an existing course, progress or learner preferences.
enum StarterLibrary {
    private struct Starter: Decodable {
        struct Material: Decodable {
            let lecture: String
            let questions: [PracticeQuestion]
        }
        let course: Course
        let materials: [String: Material]
    }

    @MainActor static func install(in directory: URL, from source: URL) throws {
        let manager = FileManager.default
        let target = directory.appendingPathComponent("learning-data")
        guard !manager.fileExists(atPath: target.path) else { return }
        let starters = try LibraryJSON.decode([Starter].self, from: Data(contentsOf: source))
        let stage = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: stage) }
        let store = LearningStore()
        try store.open(repository: stage)
        for starter in starters {
            let course = starter.course
            try store.save(course)
            for lesson in course.lessons {
                guard let material = starter.materials[lesson.id.uuidString] else { throw StoreError.malformedData }
                try store.saveLecture(material.lecture, course: course.id, lesson: lesson)
                try store.saveQuestions(material.questions, course: course.id, lesson: lesson)
            }
        }
        try manager.moveItem(at: stage.appendingPathComponent("learning-data"), to: target)
    }
}
