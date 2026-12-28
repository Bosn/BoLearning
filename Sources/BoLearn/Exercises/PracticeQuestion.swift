import Foundation

enum PracticeKind: String, Codable, CaseIterable {
    case single, multiple, boolean, go, word, context, listening, grammar, placement, recall

    var isVocabulary: Bool { self == .word || self == .context || self == .listening }
    /// Answered by picking options; Go is answered with a program and recall from memory.
    var isChoice: Bool { self != .go && self != .recall }
    var title: String { let key = "ex.kind." + rawValue; return L(key) }
}

struct GoCase: Codable, Hashable {
    var input: String
    var expected: String
    var isSample: Bool
}

struct PracticeQuestion: Codable, Identifiable, Hashable {
    var id: UUID
    var pointID: UUID
    var kind: PracticeKind
    var prompt: String
    var options: [String] = []
    var correctIndices: [Int] = []
    var explanation: String
    var starterCode: String?
    var referenceCode: String?
    var inputFormat: String?
    var outputFormat: String?
    var cases: [GoCase]?
    var term: String?
    var reading: String?
    var meaning: String?
    var example: String?
    var audioText: String?
    var sceneID: String?
    var sceneStep: Int?
    var difficultyLevel: Int?
    /// One sentence pointing to the idea needed, without the answer.
    var hint: String?
    /// The model answer of a recall question.
    var answer: String?
    /// Statements a correct recall answer contains, used by the grader and shown with the reference answer.
    var keyPoints: [String]?

    /// Assigned locally to a generated follow-up, linking it to the original missed question.
    var sourceQuestionID: UUID?

    static let supportsExecution = !StoreEdition.active

    static let generationContract = """
    Return {"questions":[...]}. Each question has a new UUID string id, existing pointID UUID, kind
    (single, multiple, boolean, recall, \(supportsExecution ? "go, " : "")word, context, listening, grammar, or placement), prompt, options
    (array of distinct strings), correctIndices (unique zero-based integers), explanation, hint (one sentence
    that points to the idea needed without stating the answer) and difficultyLevel
    from 1 to 5 (recognition, straightforward use, independent application, transfer, advanced synthesis).
    Rate the reasoning demanded by this question independently of the knowledge point's priority.
    Each recall question has options:[], correctIndices:[], answer (a model answer of at most 80 words or
    12 lines of code) and keyPoints (two to four short statements that a correct answer contains).
    Single, boolean, word, context, listening, grammar and placement have one right answer.
    Boolean has 2 options. Multiple has at least 2 correct choices and at least one distractor.
    Japanese exercises are four-choice with natural, unambiguous context, terms/utterances in Japanese
    and explanations in the requested contentLanguage. Include vocabulary fields term, reading
    (kana), meaning, and example; listening requires audioText in Japanese. Only the practice set of a
    Japanese lesson has a dialogue: 2–3 four-choice grammar exercises sharing one sceneID string with
    consecutive sceneStep integers starting from one. Other questions have no sceneID or sceneStep.
    """ + (supportsExecution ? """

    Each Go question has
    a prompt that states valid input constraints and expected behavior, options:[], correctIndices:[], inputFormat, outputFormat, starterCode, referenceCode (complete Go
    programs with package main; use only Go standard library, stdin/stdout, no external resources),
    cases:[{"input":"...","expected":"...","isSample":true}, ...], at least one sample and one unseen case.
    Include distinct edge cases. Return valid JSON including escaped newlines.
    """ : " Do not use the go kind. Return valid JSON including escaped newlines.")

    static func validate(_ questions: [PracticeQuestion], points: [KnowledgePoint], workDirectory: URL? = nil) async throws {
        let pointIDs = Set(points.map(\.id))
        guard !questions.isEmpty, questions.count <= 100, Set(questions.map(\.id)).count == questions.count else {
            throw ExerciseError("ex.error.questions")
        }
        let scenes = Dictionary(grouping: questions.filter { $0.sceneID != nil }, by: { $0.sceneID ?? "" })
        for group in scenes.values {
            guard group.compactMap(\.sceneStep).sorted() == Array(1...group.count) else { throw ExerciseError("ex.error.scene") }
        }
        for (position, question) in questions.enumerated() {
            try Task.checkCancellation()
            do { try question.validateShape(pointIDs: pointIDs) }
            catch let error as ExerciseError { throw error.locating(position + 1) }
            if !supportsExecution && question.kind == .go { throw ExerciseError("ex.error.questions") }
            if question.kind == .go, let code = question.referenceCode, let cases = question.cases {
                let results = try await GoRunner.run(code: code, inputs: cases.map(\.input), workDirectory: workDirectory)
                for (index, pair) in zip(cases, results).enumerated() {
                    guard pair.1.passed, GoRunner.matches(pair.1.stdout, expected: pair.0.expected) else {
                        let reason = "the reference solution of question \(position + 1) did not pass test case \(index + 1)."
                        throw ExerciseError(message: LF("ex.error.reference", index + 1), reason: reason)
                    }
                }
            }
        }
    }

    func validateShape(pointIDs: Set<UUID>) throws {
        func has(_ s: String?) -> Bool { !(s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard pointIDs.contains(pointID), has(prompt), has(explanation),
              difficultyLevel.map({ (1...5).contains($0) }) ?? true else { throw ExerciseError("ex.error.question") }
        if kind == .go {
            guard has(referenceCode), has(starterCode), has(inputFormat), has(outputFormat),
                  options.isEmpty, correctIndices.isEmpty,
                  let cases, (2...20).contains(cases.count), cases.contains(where: \.isSample),
                  cases.contains(where: { !$0.isSample }),
                  cases.allSatisfy({ $0.input.utf8.count <= GoRunner.maxInput && $0.expected.utf8.count <= GoRunner.maxOutput }) else {
                throw ExerciseError("ex.error.goschema")
            }
            return
        }
        if kind == .recall {
            let points = keyPoints ?? []
            guard options.isEmpty, correctIndices.isEmpty, has(answer), (1...6).contains(points.count),
                  points.allSatisfy(has) else { throw ExerciseError("ex.error.recall") }
            return
        }
        let uniqueAnswers = Set(correctIndices)
        guard (2...8).contains(options.count), options.allSatisfy(has), Set(options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }).count == options.count,
              uniqueAnswers.count == correctIndices.count, !uniqueAnswers.isEmpty, uniqueAnswers.allSatisfy(options.indices.contains),
              (kind == .multiple ? (2..<options.count).contains(correctIndices.count) : correctIndices.count == 1),
              kind != .boolean || options.count == 2 else { throw ExerciseError("ex.error.options") }
        if kind.isVocabulary || kind == .grammar || kind == .placement {
            guard options.count == 4 else { throw ExerciseError("ex.error.options") }
        }
        if sceneID != nil || sceneStep != nil {
            guard kind == .grammar, has(sceneID), let step = sceneStep, (1...3).contains(step) else {
                throw ExerciseError("ex.error.scene")
            }
        }
        if kind.isVocabulary {
            guard [term, reading, meaning, example].allSatisfy(has) else { throw ExerciseError("ex.error.word") }
        }
        if kind == .listening && !has(audioText) { throw ExerciseError("ex.error.word") }
    }

    /// The question with placeholder values a model writes when it fills every key ("", 0, []) read as absent, so they
    /// are judged like missing fields. Key points are trimmed and blank ones dropped. A recall question without a real
    /// answer or key points still fails validation.
    func normalized() -> PracticeQuestion {
        func text(_ value: String?) -> String? {
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return value
        }
        var copy = self
        copy.sourceQuestionID = nil
        copy.sceneID = text(sceneID)
        copy.sceneStep = sceneStep.flatMap { $0 >= 1 ? $0 : nil }
        copy.hint = text(hint)
        copy.term = text(term)
        copy.reading = text(reading)
        copy.meaning = text(meaning)
        copy.example = text(example)
        copy.audioText = text(audioText)
        copy.answer = text(answer)
        let points: [String] = (keyPoints ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        copy.keyPoints = points.isEmpty ? nil : points
        return copy
    }

    func matches(_ selected: Set<Int>) -> Bool {
        !selected.isEmpty && selected == Set(correctIndices)
    }
}

struct ExerciseError: LocalizedError {
    let message: String
    /// The problem with a generated reply in plain English, for the automatic repair request. Nil for failures of this
    /// Mac (no Go toolchain, no sandbox), which a new reply cannot fix.
    let reason: String?
    init(_ key: String) {
        message = L(key)
        reason = Self.reasons[key]
    }
    init(message: String, reason: String? = nil) {
        self.message = message
        self.reason = reason
    }
    var errorDescription: String? { message }

    /// The same failure, naming the question it was found in.
    func locating(_ position: Int) -> ExerciseError {
        ExerciseError(message: message, reason: reason.map { "question \(position): " + $0 })
    }

    private static let reasons: [String: String] = [
        "ex.error.questions": "the question list was empty, longer than 100 items, or reused an id.",
        "ex.error.scene": "dialogue questions must be grammar questions sharing one sceneID with consecutive sceneStep numbers from 1 to at most 3.",
        "ex.error.question": "every question needs a supplied pointID, a non-empty prompt and explanation, and a difficultyLevel from 1 to 5.",
        "ex.error.goschema": "a go question needs starterCode, referenceCode, inputFormat, outputFormat, empty options and correctIndices, and 2 to 20 cases including at least one sample and one hidden case.",
        "ex.error.options": "choice questions need 2 to 8 distinct non-empty options and valid correctIndices: exactly one for single and boolean, at least two but not all for multiple, two options for boolean, and four options for Japanese kinds.",
        "ex.error.word": "word, context and listening questions need term, reading, meaning and example, and listening also needs audioText.",
        "ex.error.recall": "a recall question needs empty options and correctIndices, a non-empty answer and one to six non-empty keyPoints.",
    ]
}

extension Notification.Name {
    static let practiceAssistantContext = Notification.Name("org.bolearn.practice-context")
}
