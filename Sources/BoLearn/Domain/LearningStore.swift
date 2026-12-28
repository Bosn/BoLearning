import BoLearnCore
import Combine
import Foundation

@MainActor
final class LearningStore: ObservableObject {
    @Published private(set) var courses: [Course] = []
    @Published private(set) var events: [StudyEvent] = []
    @Published private(set) var root: URL?

    let materialQueue = MaterialQueue()

    static let schemaVersion = 2
    private let historyScope = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    private(set) var library: LibraryFiles?
    private var generations: [UUID: UUID] = [:]
    private var eventChunks: [String: EventChunk] = [:]
    private var questionCache: [String: [PracticeQuestion]] = [:]
    private var practiceCache: [String: [PracticeQuestion]] = [:]
    private var planSettingsCache: PlanSettings?
    private var coursePlanCache: [UUID: CoursePlan] = [:]

    var visibleEvents: [StudyEvent] {
        guard let last = events.lastIndex(where: { $0.kind == "historyCleared" && $0.courseID == historyScope })
        else { return events }
        return Array(events.suffix(from: events.index(after: last)))
    }

    func open(repository: URL) throws {
        // Workers use this store and its private directory until their provider has unwound.
        if materialQueue.hasUnfinishedWork {
            let requested = repository.standardizedFileURL.resolvingSymlinksInPath().appendingPathComponent("learning-data", isDirectory: true)
            if requested.path == root?.path { return }
            throw StoreError.materialTasksPending
        }
        let files = try LibraryFiles(repository: repository)
        let (records, history) = try files.withLock {
            try Self.prepare(files)
            try Self.recover(files)
            let records = try Self.readCourses(files)
            try Self.rebuildIndex(records, files: files)
            return (records, try Self.refreshEventChunks(files, previous: [:]))
        }
        if files.root != root { materialQueue.discardFinished() }
        library = files
        root = files.root
        generations = Dictionary(uniqueKeysWithValues: records.map { ($0.course.id, $0.generation) })
        courses = records.map(\.snapshot)
        setHistory(history)
        questionCache = [:]
        practiceCache = [:]
        planSettingsCache = nil
        coursePlanCache = [:]
    }

    // MARK: The learner's plan

    /// The learner's daily budget and study days; the default until they choose. A file that cannot be read counts as absent.
    var planSettings: PlanSettings {
        if let planSettingsCache { return planSettingsCache }
        guard let files = library else { return PlanSettings() }
        let saved: Data? = try? files.read(Self.planSettingsPath)
        let value: PlanSettings = saved.flatMap { try? LibraryJSON.decode(PlanSettings.self, from: $0) } ?? PlanSettings()
        planSettingsCache = value
        return value
    }

    func setPlanSettings(_ settings: PlanSettings) throws {
        guard let files = library else { throw StoreError.unopened }
        let data = try LibraryJSON.encode(settings)
        try files.withLock { try files.write(data, to: Self.planSettingsPath) }
        objectWillChange.send()
        planSettingsCache = settings
    }

    /// The plan for a course; active without a target date until the learner changes it.
    func coursePlan(_ id: UUID) -> CoursePlan {
        if let cached = coursePlanCache[id] { return cached }
        guard let files = library else { return CoursePlan() }
        let saved: Data? = try? files.read(Self.planPath(id))
        let value: CoursePlan = saved.flatMap { try? LibraryJSON.decode(CoursePlan.self, from: $0) } ?? CoursePlan()
        coursePlanCache[id] = value
        return value
    }

    /// Kept beside the course rather than in it, so a plan change creates no course generation, archive or `updatedAt`.
    func setCoursePlan(_ plan: CoursePlan, for id: UUID) throws {
        guard let files = library else { throw StoreError.unopened }
        let data = try LibraryJSON.encode(plan)
        try files.withLock {
            try Self.recover(files)
            // Writing into a missing course folder would leave a folder without course.json, which the library rejects.
            guard try Self.courseRecord(id, files: files) != nil else { throw StoreError.changedElsewhere }
            try files.write(data, to: Self.planPath(id))
        }
        objectWillChange.send()
        coursePlanCache[id] = plan
    }

    private static let planSettingsPath = "preferences/study-plan.json"
    private static func planPath(_ course: UUID) -> String { folder(course) + "/plan.json" }

    func save(_ course: Course) throws {
        try commit(course, request: nil)
    }

    func save(_ course: Course, regenerationRequest: String) throws {
        try commit(course, request: regenerationRequest)
    }

    private func commit(_ value: Course, request: String?) throws {
        guard let files = library else { throw StoreError.unopened }
        try Self.validate(value)
        let (newRecords, history) = try files.withLock {
            try Self.recover(files)
            let old = try Self.courseRecord(value.id, files: files)
            guard old?.generation == generations[value.id] else { throw StoreError.changedElsewhere }
            if let captured = value.snapshotGeneration, captured != old?.generation { throw StoreError.changedElsewhere }
            var revised = value
            let now = Date()
            revised.updatedAt = now
            let oldLessons = old?.course.chapters.flatMap(\.lessons) ?? []
            let versions = Dictionary(uniqueKeysWithValues: oldLessons.map { ($0.id, $0) })
            for chapter in revised.chapters.indices {
                for index in revised.chapters[chapter].lessons.indices {
                    let lesson = revised.chapters[chapter].lessons[index]
                    if let prior = versions[lesson.id], prior != lesson, prior.revision == lesson.revision {
                        revised.chapters[chapter].lessons[index].revision = UUID()
                    }
                }
            }
            let retained = Set(revised.chapters.flatMap(\.lessons).map(\.revision))
            let replaced = oldLessons.contains(where: { !retained.contains($0.revision) })
            let archive = old.flatMap { prior in
                request != nil || replaced ? OutlineArchive(date: now, request: request ?? "", course: prior.course) : nil
            }
            let event = archive.map { snapshot in
                StudyEvent(id: snapshot.id, date: now, kind: "outlineRegenerated", courseID: revised.id,
                           details: ["archiveID": snapshot.id.uuidString, "request": snapshot.request])
            }
            let transaction = CourseTransaction(record: StoredCourse(course: revised), archive: archive, event: event)
            let journal = "transactions/\(transaction.record.generation.uuidString).json"
            try files.write(LibraryJSON.encode(transaction), to: journal)
            try Self.apply(transaction, journal: journal, files: files)
            return (try Self.readCourses(files), try Self.refreshEventChunks(files, previous: eventChunks))
        }
        courses = newRecords.map(\.snapshot)
        generations = Dictionary(uniqueKeysWithValues: newRecords.map { ($0.course.id, $0.generation) })
        setHistory(history)
    }

    func archives(course: UUID) throws -> [OutlineArchive] {
        guard let files = library else { throw StoreError.unopened }
        let directory = "\(Self.folder(course))/archives"
        return try files.withLock {
            try Self.recover(files)
            return try files.names(in: directory).filter { $0.hasSuffix(".json") }.map { name in
                guard let data = try files.read("\(directory)/\(name)") else { throw StoreError.malformedData }
                return try LibraryJSON.decode(OutlineArchive.self, from: data)
            }.sorted { $0.date > $1.date }
        }
    }

    func lecture(course: UUID, lesson: Lesson) -> String? {
        guard let files = library, let data = try? files.read(Self.material(course, lesson) + "/lecture.md") else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func saveLecture(_ text: String, course: UUID, lesson: Lesson) throws {
        try writeMaterial(Data(text.utf8), named: "lecture.md", course: course, lesson: lesson)
        objectWillChange.send()
    }

    func questions(course: UUID, lesson: Lesson) -> [PracticeQuestion] {
        let path = Self.material(course, lesson) + "/questions.json"
        if let cached = questionCache[path] { return cached }
        guard let files = library, let data = try? files.read(path),
              let items = try? LibraryJSON.decode([PracticeQuestion].self, from: data) else { return [] }
        questionCache[path] = items
        return items
    }

    func saveQuestions(_ values: [PracticeQuestion], course: UUID, lesson: Lesson) throws {
        try writeMaterial(LibraryJSON.encode(values), named: "questions.json", course: course, lesson: lesson)
        questionCache[Self.material(course, lesson) + "/questions.json"] = values
        practiceCache[Self.material(course, lesson)] = nil
        objectWillChange.send()
    }

    func adjustedPractice(course: UUID, lesson: Lesson, profile: PracticeDifficultyProfile) -> AdjustedPracticeSet? {
        let path = Self.material(course, lesson) + "/adjustments/" + profile.cacheKey + ".json"
        guard let data = try? library?.read(path),
              let saved = try? LibraryJSON.decode(AdjustedPracticeSet.self, from: data),
              saved.profile == profile else { return nil }
        return saved
    }

    func saveAdjustedPractice(_ set: AdjustedPracticeSet, course: UUID, lesson: Lesson) throws {
        let name = "adjustments/" + set.profile.cacheKey + ".json"
        try writeMaterial(LibraryJSON.encode(set), named: name, course: course, lesson: lesson)
        practiceCache[Self.material(course, lesson)] = nil
        objectWillChange.send()
    }

    func followUp(course: UUID, lesson: Lesson, attempt: UUID) throws -> PracticeQuestion? {
        let path = Self.material(course, lesson) + "/follow-ups/" + attempt.uuidString + ".json"
        guard let data = try library?.read(path) else { return nil }
        guard let saved = try LibraryJSON.decode(SupplementalPracticeSet.self, from: data).questions.first else {
            throw StoreError.malformedData
        }
        return saved
    }

    func saveFollowUp(_ set: SupplementalPracticeSet, course: UUID, lesson: Lesson, attempt: UUID) throws -> PracticeQuestion {
        guard let question = set.questions.first else { throw StoreError.malformedData }
        let name = "follow-ups/" + attempt.uuidString + ".json"
        do {
            try writeMaterial(LibraryJSON.encode(set), named: name, course: course, lesson: lesson)
        } catch StoreError.changedElsewhere {
            // Another window finished the same request. Use the question that won the immutable write.
            guard let existing = try followUp(course: course, lesson: lesson, attempt: attempt) else { throw StoreError.changedElsewhere }
            practiceCache[Self.material(course, lesson)] = nil
            return existing
        }
        practiceCache[Self.material(course, lesson)] = nil
        objectWillChange.send()
        return question
    }

    /// All reviewable material. Only the original questions are required for lesson completion.
    func allPracticeQuestions(course: UUID, lesson: Lesson) -> [PracticeQuestion] {
        let material = Self.material(course, lesson)
        if let cached = practiceCache[material] { return cached }
        let base = questions(course: course, lesson: lesson)
        guard let library else { return base }
        var all = base
        var seen = Set(base.map(\.id))
        for kind in ["adjustments", "follow-ups"] {
            let folder = material + "/" + kind
            for name in (try? library.names(in: folder)) ?? [] where name.hasSuffix(".json") {
                guard let data = try? library.read(folder + "/" + name),
                      let set = try? LibraryJSON.decode(SupplementalPracticeSet.self, from: data) else { continue }
                all += set.questions.filter { seen.insert($0.id).inserted }
            }
        }
        if !base.isEmpty { practiceCache[material] = all }
        return all
    }

    private func writeMaterial(_ data: Data, named name: String, course: UUID, lesson: Lesson) throws {
        guard let files = library else { throw StoreError.unopened }
        try files.withLock {
            try Self.recover(files)
            let current = try Self.courseRecord(course, files: files)?.course
            guard current?.chapters.flatMap(\.lessons).contains(where: { $0.id == lesson.id && $0.revision == lesson.revision }) == true
            else { throw StoreError.missingLesson }
            let path = Self.material(course, lesson) + "/" + name
            if let existing = try files.read(path) {
                guard existing == data else { throw StoreError.changedElsewhere }
            } else {
                try files.write(data, to: path)
            }
        }
    }

    func record(_ kind: String, course: UUID, lesson: Lesson?, details: [String: String] = [:]) throws {
        let event = StudyEvent(kind: kind, courseID: course, lessonID: lesson?.id, revision: lesson?.revision, details: details)
        try append(event)
    }

    func clearVisibleHistory() throws {
        try append(StudyEvent(kind: "historyCleared", courseID: historyScope))
    }

    /// Recheck the course and feedback ledger under the same lock as the decision write.
    func updateAdaptation(course: Course, _ change: (CourseAdaptation) throws -> StudyEvent?) throws {
        guard let files = library else { throw StoreError.unopened }
        let chunks = try files.withLock {
            try Self.recover(files)
            guard let record = try Self.courseRecord(course.id, files: files),
                  record.generation == generations[course.id],
                  course.snapshotGeneration == nil || course.snapshotGeneration == record.generation else {
                throw StoreError.changedElsewhere
            }
            let latest = try Self.refreshEventChunks(files, previous: eventChunks)
            let state = CourseAdaptation(course: record.course, store: self, events: Self.orderedEvents(latest))
            guard let event = try change(state) else { return latest }
            try Self.appendEvent(event, files: files)
            return try Self.refreshEventChunks(files, previous: latest)
        }
        setHistory(chunks)
    }

    private func append(_ event: StudyEvent) throws {
        guard let files = library else { throw StoreError.unopened }
        let chunks = try files.withLock {
            try Self.recover(files)
            var entry = event
            if event.kind == "answer", let source = event.details["sourceQuestionID"] {
                let prior = try Self.refreshEventChunks(files, previous: eventChunks)
                let seen = prior.values.contains { chunk in
                    chunk.events.contains { $0.kind == "answer" && $0.courseID == event.courseID
                        && $0.lessonID == event.lessonID && $0.revision == event.revision
                        && $0.details["questionID"] == event.details["questionID"] }
                }
                let assisted = event.details["hinted"] == "true" || event.details["guess"] == "true"
                if FollowUpPractice.confirmsSource(firstAttempt: !seen, correct: event.details["correct"] == "true", assisted: assisted) {
                    entry.details["confirmedSourceID"] = source
                }
            }
            try Self.appendEvent(entry, files: files)
            return try Self.refreshEventChunks(files, previous: eventChunks)
        }
        setHistory(chunks)
    }

    func privateFile(relativePath: String) throws -> Data? {
        guard let files = library else { throw StoreError.unopened }
        return try files.read(relativePath)
    }

    /// Runner and model jobs each create a private, disposable subdirectory here.
    func workDirectory() throws -> URL {
        guard let files = library else { throw StoreError.unopened }
        return try files.withLock {
            let directory = try files.url("work")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            return directory
        }
    }

    func savePrivateFile(_ data: Data, relativePath: String) throws {
        guard let files = library else { throw StoreError.unopened }
        try files.withLock { try files.write(data, to: relativePath) }
    }

    /// First writer installs the seed; other windows use the same persisted content.
    func privateFileOrCreate(_ seed: Data, relativePath: String) throws -> Data {
        guard let files = library else { throw StoreError.unopened }
        return try files.withLock {
            if let existing = try files.read(relativePath) { return existing }
            try files.write(seed, to: relativePath)
            return seed
        }
    }

    @discardableResult
    func export(course: UUID? = nil) throws -> URL {
        guard let files = library else { throw StoreError.unopened }
        return try files.withLock {
            try Self.recover(files)
            let available = try Self.readCourses(files)
            let selected = available.filter { course == nil || $0.course.id == course }
            if course != nil, selected.isEmpty { throw StoreError.malformedData }
            let id = UUID().uuidString
            let staging = "exports/.partial-" + id
            let destination = "exports/" + id
            do {
                let metadata = ExportManifest(schemaVersion: Self.schemaVersion, exportedAt: Date(),
                                              courseIDs: selected.map(\.course.id))
                try files.write(LibraryJSON.encode(metadata), to: staging + "/manifest.json")
                for item in selected {
                    let path = Self.folder(item.course.id)
                    try files.copyTree(path, to: staging + "/" + path)
                }
                let chunks = try Self.refreshEventChunks(files, previous: eventChunks)
                let history = Self.orderedEvents(chunks).filter { course == nil || $0.courseID == course }
                var jsonl = Data()
                for event in history {
                    jsonl.append(try LibraryJSON.encode(event, pretty: false))
                    jsonl.append(0x0a)
                }
                try files.write(jsonl, to: staging + "/events.jsonl")
                // Learner-wide preferences travel with a whole-library export; a course's plan.json travels in its folder.
                if course == nil, let settings = try files.read(Self.planSettingsPath) {
                    try files.write(settings, to: staging + "/" + Self.planSettingsPath)
                }
                try files.move(staging, to: destination)
                return try files.url(destination)
            } catch {
                try? files.remove(staging)
                throw error
            }
        }
    }

    private static func folder(_ course: UUID) -> String { "courses/" + course.uuidString }

    private static func material(_ course: UUID, _ lesson: Lesson) -> String {
        "\(folder(course))/lessons/\(lesson.id.uuidString)/\(lesson.revision.uuidString)"
    }

    private static func validate(_ course: Course) throws {
        let lessons = course.chapters.flatMap(\.lessons)
        let points = lessons.flatMap(\.points)
        let branches = Set(course.branches.map(\.id))
        guard Set(course.chapters.map(\.id)).count == course.chapters.count,
              Set(lessons.map(\.id)).count == lessons.count,
              Set(lessons.map(\.revision)).count == lessons.count,
              Set(points.map(\.id)).count == points.count,
              branches.count == course.branches.count,
              points.allSatisfy({ (0...3).contains($0.priority) && branches.contains($0.branchID) }),
              course.branches.allSatisfy({ (1...5).contains($0.targetLevel) && $0.levels.count == 5 })
        else { throw StoreError.invalidOutline }
    }

    private struct LibraryMetadata: Codable { var schemaVersion: Int }
    private struct StoredCourse: Codable {
        var generation = UUID()
        var course: Course
        var snapshot: Course {
            var value = course
            value.snapshotGeneration = generation
            return value
        }
    }
    private struct CourseTransaction: Codable { var record: StoredCourse; var archive: OutlineArchive?; var event: StudyEvent? }
    private struct IndexItem: Encodable { var id: UUID; var title: String; var language: String; var updatedAt: Date }
    private struct ExportManifest: Encodable { var schemaVersion: Int; var exportedAt: Date; var courseIDs: [UUID] }
    private struct EventChunk { var bytes: UInt64 = 0; var events: [StudyEvent] = [] }

    private func setHistory(_ chunks: [String: EventChunk]) {
        eventChunks = chunks
        events = Self.orderedEvents(chunks)
    }

    private static func orderedEvents(_ chunks: [String: EventChunk]) -> [StudyEvent] {
        chunks.keys.sorted().flatMap { chunks[$0]?.events ?? [] }
    }

    private static func prepare(_ files: LibraryFiles) throws {
        if let metadata = try files.read("library.json") {
            let version = try LibraryJSON.decode(LibraryMetadata.self, from: metadata).schemaVersion
            if version == schemaVersion { return }
            guard version == 1 else { throw StoreError.unsupportedVersion }
            try migrateFirstVersion(files)
        } else {
            let contents = try files.names(in: nil).filter { $0 != ".writer.lock" && $0 != ".DS_Store" }
            guard contents.isEmpty else { throw StoreError.malformedData }
        }
        try files.write(LibraryJSON.encode(LibraryMetadata(schemaVersion: schemaVersion)), to: "library.json")
    }

    /// Version 1 stored a bare Course in each course.json. Version 2 adds a generation token for conflict detection.
    private static func migrateFirstVersion(_ files: LibraryFiles) throws {
        let backup = "backups/schema-1-before-2"
        if !(try files.names(in: "backups")).contains("schema-1-before-2") {
            let partial = "backups/.partial-" + UUID().uuidString
            do {
                for name in try files.names(in: nil) where !["backups", "work", ".writer.lock"].contains(name) {
                    try files.copyTree(name, to: partial + "/" + name)
                }
                try files.move(partial, to: backup)
            } catch {
                try? files.remove(partial)
                throw error
            }
        }
        for name in try files.names(in: "courses") where UUID(uuidString: name) != nil {
            let path = "courses/" + name + "/course.json"
            guard let data = try files.read(path) else { throw StoreError.malformedData }
            // Migrations can resume after interruption with some envelopes already converted.
            if (try? LibraryJSON.decode(StoredCourse.self, from: data)) != nil { continue }
            let course = try LibraryJSON.decode(Course.self, from: data)
            try validate(course)
            try files.write(LibraryJSON.encode(StoredCourse(course: course)), to: path)
        }
        struct Migration: Encodable { let date: Date; let fromVersion: Int; let toVersion: Int; let backup: String }
        try files.write(LibraryJSON.encode(Migration(date: Date(), fromVersion: 1, toVersion: 2, backup: backup)),
                        to: "maintenance/schema-1-to-2.json")
    }

    private static func courseRecord(_ id: UUID, files: LibraryFiles) throws -> StoredCourse? {
        guard let data = try files.read(folder(id) + "/course.json") else { return nil }
        let record = try LibraryJSON.decode(StoredCourse.self, from: data)
        guard record.course.id == id else { throw StoreError.malformedData }
        try validate(record.course)
        return record
    }

    private static func readCourses(_ files: LibraryFiles) throws -> [StoredCourse] {
        var result: [StoredCourse] = []
        for name in try files.names(in: "courses") {
            guard let id = UUID(uuidString: name) else { continue }
            guard let record = try courseRecord(id, files: files) else { throw StoreError.malformedData }
            result.append(record)
        }
        guard Set(result.map(\.course.id)).count == result.count else { throw StoreError.malformedData }
        return result.sorted { $0.course.updatedAt > $1.course.updatedAt }
    }

    private static func rebuildIndex(_ records: [StoredCourse], files: LibraryFiles) throws {
        let index = records.map { IndexItem(id: $0.course.id, title: $0.course.title, language: $0.course.language,
                                            updatedAt: $0.course.updatedAt) }
        try files.write(LibraryJSON.encode(index), to: "course-index.json")
    }

    private static func apply(_ change: CourseTransaction, journal: String, files: LibraryFiles) throws {
        let directory = folder(change.record.course.id)
        if let archive = change.archive {
            try files.write(LibraryJSON.encode(archive), to: "\(directory)/archives/\(archive.id.uuidString).json")
        }
        try files.write(LibraryJSON.encode(change.record), to: directory + "/course.json")
        if let event = change.event { try appendEvent(event, files: files, deduplicate: true) }
        try rebuildIndex(readCourses(files), files: files)
        try files.remove(journal)
    }

    private static func recover(_ files: LibraryFiles) throws {
        for name in try files.names(in: "transactions") where name.hasSuffix(".json") {
            let path = "transactions/" + name
            guard let data = try files.read(path) else { throw StoreError.malformedData }
            let transaction = try LibraryJSON.decode(CourseTransaction.self, from: data)
            try validate(transaction.record.course)
            try apply(transaction, journal: path, files: files)
        }
    }

    private static func appendEvent(_ event: StudyEvent, files: LibraryFiles, deduplicate: Bool = false) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.dateComponents([.year, .month], from: event.date)
        let path = String(format: "events/%04d-%02d.jsonl", date.year!, date.month!)
        var data = try files.read(path) ?? Data()
        if deduplicate {
            for line in data.split(separator: 0x0a) {
                let existing = try LibraryJSON.decode(StudyEvent.self, from: Data(line))
                if existing.id == event.id { return }
            }
        }
        // The physical update atomically replaces a monthly shard. Its logical records are append-only.
        data.append(try LibraryJSON.encode(event, pretty: false))
        data.append(0x0a)
        try files.write(data, to: path)
    }

    /// Existing shards are append-only. An active session decodes only the new lines.
    private static func refreshEventChunks(_ files: LibraryFiles, previous: [String: EventChunk]) throws -> [String: EventChunk] {
        var result: [String: EventChunk] = [:]
        for name in try files.names(in: "events") where name.hasSuffix(".jsonl") {
            let handle = try FileHandle(forReadingFrom: files.url("events/" + name))
            defer { try? handle.close() }
            let size = try handle.seekToEnd()
            var chunk = previous[name] ?? EventChunk()
            if size < chunk.bytes { chunk = EventChunk() }
            if size > chunk.bytes {
                try handle.seek(toOffset: chunk.bytes)
                let suffix = try handle.readToEnd() ?? Data()
                guard suffix.last == 0x0a else { throw StoreError.malformedData }
                for line in suffix.split(separator: 0x0a) {
                    chunk.events.append(try LibraryJSON.decode(StudyEvent.self, from: Data(line)))
                }
                chunk.bytes = size
            }
            result[name] = chunk
        }
        return result
    }
}
