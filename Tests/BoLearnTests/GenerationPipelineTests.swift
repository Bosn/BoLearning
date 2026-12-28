import BoLearnCore
import XCTest
@testable import BoLearn

/// The request side of AIService: Core prompts, lenient outline enrichments, refinement, option order and the one repair.
@MainActor
final class GenerationPipelineTests: XCTestCase {
    private func defaults(_ language: String = "en") -> UserDefaults {
        let name = "BoLearn.GenerationPipelineTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defaults.set(language, forKey: "uiLanguage")
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testRecallAssessmentRepairsAnUnknownGradeAndReportsBothRequests() async throws {
        let question = PracticeQuestion(id: UUID(), pointID: UUID(), kind: .recall, prompt: "What makes the tiles congruent?",
                                        explanation: "Their shape and size match.", answer: "They have the same shape and size.",
                                        keyPoints: ["Same shape", "Same size"])
        var calls = 0
        let ai = AIService(defaults: defaults("ja")) { system, input in
            calls += 1
            XCTAssertTrue(system.contains("Japanese (日本語)"))
            XCTAssertFalse(system.contains("public \"approach\""))
            XCTAssertTrue(input.contains(#""learnerAnswer":"Same shape.""#))
            if calls == 1 {
                return ProviderResponse(data: Data(#"{"grade":"maybe","feedback":"Try again."}"#.utf8),
                                        usage: TokenUsage(input: 30, output: 12))
            }
            XCTAssertTrue(input.contains("was rejected"))
            return ProviderResponse(data: Data(#"{"grade":"partly","feedback":"  大きさも説明しましょう。  "}"#.utf8),
                                    usage: TokenUsage(input: 40, output: 15))
        }
        let assessed = try await ai.assessRecall(question: question, learnerAnswer: "Same shape.")
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(assessed.value.grade, .partly)
        XCTAssertEqual(assessed.value.feedback, "大きさも説明しましょう。")
        XCTAssertEqual(assessed.usage, TokenUsage(input: 70, output: 27))
        XCTAssertTrue(RecallGrade.got.passes)
        XCTAssertFalse(assessed.value.grade.passes)
        XCTAssertFalse(RecallGrade.missed.passes)
    }

    func testBackgroundJobKeepsProviderAndLanguageWhileSettingsChange() async throws {
        let preferences = defaults("ja")
        let reply = outline(lessons: legacyLessons)
        var prompts: [String] = []
        let service = AIService(defaults: preferences) { _, input in
            prompts.append(input)
            return ProviderResponse(data: Data(reply.utf8))
        }
        service.selection = .codex
        service.workDirectory = FileManager.default.temporaryDirectory
        let captured = service.forMaterialTask()
        preferences.set("en", forKey: "uiLanguage")
        service.selection = .deepseek
        _ = try await captured.outline(goal: "Tie knots", background: "")
        _ = try await service.outline(goal: "Tie knots", background: "")
        XCTAssertEqual(captured.selection, .codex)
        XCTAssertEqual(captured.workDirectory, service.workDirectory)
        XCTAssertTrue(prompts[0].contains(#""contentLanguage":"ja""#))
        XCTAssertTrue(prompts[1].contains(#""contentLanguage":"en""#))
    }

    private let branches = #"[{"title":"Knots","targetLevel":2,"levels":["Name","Tie","Choose","Adapt","Teach"]},{"title":"Safety","targetLevel":1,"levels":["Spot","Check","Test","Judge","Teach"]}]"#

    private func outline(lessons: String, chapterExtras: String = "", courseExtras: String = "") -> String {
        #"{"title":"Sample knots","targetLanguage":null,"criteria":["Tie a bowline under load"],"branches":"# + branches
            + #","chapters":[{"title":"Loops","summary":"Fixed loops""# + chapterExtras + #","lessons":"# + lessons + "}]"
            + courseExtras + "}"
    }

    private let legacyLessons = #"[{"title":"Bowline","points":[{"title":"Rabbit and tree","priority":0,"branchIndex":0}]},{"title":"Checking a knot","points":[{"title":"Dress and set","priority":1,"branchIndex":1}]}]"#

    func testEnrichedOutlineUsesTheCorePromptAndKeepsTheBrief() async throws {
        let lessons = #"[{"title":"Bowline","objective":"Tie a bowline from memory","kind":"concept","estimatedMinutes":25,"difficultyLevel":1,"points":[{"title":"Rabbit and tree","priority":0,"branchIndex":0}]},{"title":"Rescue loop lab","objective":"Tie a loop around yourself","kind":"lab","estimatedMinutes":30,"difficultyLevel":2,"points":[{"title":"Dress and set","priority":1,"branchIndex":1}]}]"#
        let reply = outline(lessons: lessons, chapterExtras: #","outcome":"Tie two fixed loops""#,
                            courseExtras: #","summary":"Two loops, then a lab.","rationale":"You start from the bowline.""#)
        let brief = LearnerBrief(level: .new, depth: .essentials, style: .practice, minutesPerDay: 30, purpose: "Sailing")
        let ai = AIService(defaults: defaults()) { system, prompt in
            XCTAssertTrue(system.contains("You are designing a course"))
            XCTAssertTrue(system.contains("plan 6 to 10 lessons"))
            XCTAssertTrue(prompt.contains(#""depth":"essentials""#))
            XCTAssertTrue(prompt.contains(#""purpose":"Sailing""#))
            return ProviderResponse(data: Data(reply.utf8), usage: TokenUsage(input: 40, output: 12))
        }
        let result = try await ai.outline(goal: "Tie sailing knots", background: "", brief: brief)
        let course = result.value
        XCTAssertEqual(course.summary, "Two loops, then a lab.")
        XCTAssertEqual(course.rationale, "You start from the bowline.")
        XCTAssertEqual(course.brief, brief)
        XCTAssertEqual(course.chapters[0].outcome, "Tie two fixed loops")
        XCTAssertEqual(course.lessons.map(\.kind), [.concept, .lab])
        XCTAssertEqual(course.lessons.map(\.estimatedMinutes), [25, 30])
        XCTAssertEqual(course.lessons[0].objective, "Tie a bowline from memory")
        XCTAssertEqual(result.usage, TokenUsage(input: 40, output: 12))
        XCTAssertNil(result.metadata["repairAttempts"])
        XCTAssertEqual(CurriculumLint.stats(course.outlineSummary).minutes, 55)
        XCTAssertEqual(course.lintFindings, CurriculumLint.review(course.outlineSummary, brief: brief))
    }

    func testLegacyOutlineAndMalformedEnrichmentsBecomeNil() async throws {
        let legacyReply = outline(lessons: legacyLessons)
        let legacy = AIService(defaults: defaults()) { _, _ in ProviderResponse(data: Data(legacyReply.utf8)) }
        let course = try await legacy.outline(goal: "Tie knots", background: "")
        XCTAssertNil(course.value.summary)
        XCTAssertNil(course.value.brief)
        XCTAssertNil(course.value.chapters[0].outcome)
        XCTAssertEqual(course.value.lessons.map(\.kind), [nil, nil])
        XCTAssertEqual(course.value.lessons.map(\.estimatedMinutes), [nil, nil])

        let odd = #"[{"title":"Bowline","objective":["Not text"],"kind":"lecture","estimatedMinutes":"lots","points":[{"title":"Rabbit and tree","priority":0,"branchIndex":0}]},{"title":"Long","objective":"  ","kind":"LAB","estimatedMinutes":200,"points":[{"title":"Dress","priority":1,"branchIndex":1}]},{"title":"Short","estimatedMinutes":"2","points":[{"title":"Set","priority":1,"branchIndex":1}]}]"#
        let reply = outline(lessons: odd, chapterExtras: #","outcome":7"#, courseExtras: #","summary":{"a":1},"rationale":null"#)
        var calls = 0
        let lenient = AIService(defaults: defaults()) { _, _ in
            calls += 1
            return ProviderResponse(data: Data(reply.utf8))
        }
        let value = try await lenient.outline(goal: "Tie knots", background: "").value
        XCTAssertEqual(calls, 1, "malformed enrichments never trigger a repair")
        XCTAssertNil(value.summary)
        XCTAssertNil(value.rationale)
        XCTAssertNil(value.chapters[0].outcome)
        XCTAssertEqual(value.lessons.map(\.objective), [nil, nil, nil])
        XCTAssertEqual(value.lessons.map(\.kind), [nil, .lab, nil])
        XCTAssertEqual(value.lessons.map(\.estimatedMinutes), [nil, 90, 5])
    }

    func testRefineKeepsTheDraftIdentityAndSendsTheLintNotes() async throws {
        let legacyReply = outline(lessons: legacyLessons)
        let first = AIService(defaults: defaults()) { _, _ in ProviderResponse(data: Data(legacyReply.utf8)) }
        let brief = LearnerBrief(level: .basics, depth: .working)
        var draft = try await first.outline(goal: "Tie knots", background: "Scout", brief: brief).value
        draft.language = "ja"
        let findings = CurriculumLint.review(draft.outlineSummary, brief: brief)
        XCTAssertTrue(findings.contains { $0.rule == .scopeTooSmall })
        let revisedLessons = #"[{"title":"Bowline","objective":"Tie it","kind":"concept","estimatedMinutes":20,"points":[{"title":"Rabbit and tree","priority":0,"branchIndex":0}]},{"title":"Figure eight","points":[{"title":"Follow through","priority":0,"branchIndex":0}]},{"title":"Checking a knot","kind":"checkpoint","points":[{"title":"Dress and set","priority":1,"branchIndex":1}]}]"#
        let revisedReply = outline(lessons: revisedLessons)
        let ai = AIService(defaults: defaults("ko")) { system, prompt in
            XCTAssertTrue(system.contains("You are revising a course outline"))
            XCTAssertTrue(system.contains("Japanese (日本語)"))
            XCTAssertTrue(prompt.contains(#""request":"Add a figure eight""#))
            XCTAssertTrue(prompt.contains("fewer than the chosen depth calls for"))
            XCTAssertTrue(prompt.contains("\nDraft: "))
            XCTAssertTrue(prompt.contains(#""branchIndex":1"#))
            return ProviderResponse(data: Data(revisedReply.utf8))
        }
        let result = try await ai.refineOutline(draft: draft, request: "Add a figure eight", findings: findings).value
        XCTAssertEqual(result.id, draft.id)
        XCTAssertEqual(result.goal, "Tie knots")
        XCTAssertEqual(result.background, "Scout")
        XCTAssertEqual(result.brief, brief)
        XCTAssertEqual(result.language, "ja")
        XCTAssertEqual(result.lessons.map(\.title), ["Bowline", "Figure eight", "Checking a knot"])
        XCTAssertEqual(result.lessons.last?.kind, .checkpoint)
    }

    func testRepairSucceedsOnTheSecondReplyAndReportsBothAttempts() async throws {
        var prompts: [String] = []
        let valid = outline(lessons: legacyLessons)
        let ai = AIService(defaults: defaults()) { _, prompt in
            prompts.append(prompt)
            if prompts.count == 1 {
                return ProviderResponse(data: Data(#"{"title":"Sample knots","criteria":"one"}"#.utf8), usage: TokenUsage(input: 10, output: 5))
            }
            return ProviderResponse(data: Data(valid.utf8), usage: TokenUsage(input: 20, output: 7))
        }
        var stages: [AIGenerationStage] = []
        let result = try await ai.outline(goal: "Tie knots", background: "") { stages.append($0) }
        XCTAssertEqual(prompts.count, 2)
        XCTAssertFalse(prompts[0].contains("rejected"))
        XCTAssertTrue(prompts[1].hasPrefix(prompts[0]))
        XCTAssertTrue(prompts[1].contains("Your previous reply was rejected: "))
        XCTAssertTrue(prompts[1].hasSuffix("Return the complete corrected JSON object."))
        // Requests are stateless: the rejected reply is quoted before the reason.
        let quoted = try XCTUnwrap(prompts[1].range(of: "Your previous reply:\n" + #"{"title":"Sample knots","criteria":"one"}"#))
        let reason = try XCTUnwrap(prompts[1].range(of: "was rejected: the field \"criteria\""))
        XCTAssertLessThan(quoted.lowerBound, reason.lowerBound)
        let long = RepairPolicy.repairNote(reply: Data(repeating: 0x7A, count: 20_000), reason: "x.")
        XCTAssertTrue(long.contains(String(repeating: "z", count: RepairPolicy.quotedReplyLimit) + "\n[The reply is cut off here.]"))
        XCTAssertFalse(long.contains(String(repeating: "z", count: RepairPolicy.quotedReplyLimit + 1)))
        XCTAssertTrue(stages.contains(.repairing))
        let snapshots = stages.compactMap { stage -> TokenUsage? in
            if case .usage(let counts) = stage { return counts }
            return nil
        }
        XCTAssertEqual(snapshots, [TokenUsage(input: 10, output: 5), TokenUsage(input: 30, output: 12)])
        XCTAssertEqual(result.usage, TokenUsage(input: 30, output: 12))
        XCTAssertEqual(result.metadata["inputTokens"], "30")
        XCTAssertEqual(result.metadata["outputTokens"], "12")
        XCTAssertEqual(result.metadata["repairAttempts"], "1")
        XCTAssertEqual(AIGenerationStage.repairing.estimate, 0.92...0.97)
        XCTAssertTrue(catalogContains("progress.stage.repairing"))
    }

    func testRepairFailingTwiceSurfacesTheOrdinaryError() async throws {
        let legacyReply = outline(lessons: legacyLessons)
        let course = try await AIService(defaults: defaults()) { _, _ in
            ProviderResponse(data: Data(legacyReply.utf8))
        }.outline(goal: "Tie knots", background: "").value
        let lesson = course.lessons[0]
        var calls = 0
        let ai = AIService(defaults: defaults()) { _, prompt in
            calls += 1
            if calls == 2 { XCTAssertTrue(prompt.contains("question 1: choice questions need")) }
            let broken = PracticeQuestion(id: UUID(), pointID: lesson.points[0].id, kind: .single, prompt: "Which?",
                                          options: ["Only"], correctIndices: [0], explanation: "Because.")
            return ProviderResponse(data: try JSONEncoder().encode(["questions": [broken]]))
        }
        do {
            _ = try await ai.exercises(course: course, lesson: lesson)
            XCTFail("An invalid set was accepted")
        } catch let error as ExerciseError {
            XCTAssertNotNil(error.reason)
        }
        XCTAssertEqual(calls, 2)

        var outlineCalls = 0
        let invalid = AIService(defaults: defaults()) { _, _ in
            outlineCalls += 1
            return ProviderResponse(data: Data("not json".utf8))
        }
        do { _ = try await invalid.outline(goal: "Tie knots", background: ""); XCTFail("Accepted invalid JSON") }
        catch ProviderFailure.message(let key) { XCTAssertEqual(key, "ai.invalid") }
        XCTAssertEqual(outlineCalls, 2)
    }

    func testNoRepairAfterCancellationOrTransportFailure() async throws {
        for failure in [CancellationError() as Error, ProviderFailure.message("ai.network"), ProviderFailure.http(401)] {
            var calls = 0
            let ai = AIService(defaults: defaults()) { _, _ in
                calls += 1
                throw failure
            }
            do { _ = try await ai.outline(goal: "Tie knots", background: ""); XCTFail("No reply was accepted") }
            catch {}
            XCTAssertEqual(calls, 1)
        }
    }

    func testChoiceOrderIsDeterministicAndRecallIsUntouched() async throws {
        let legacyReply = outline(lessons: legacyLessons)
        let course = try await AIService(defaults: defaults()) { _, _ in
            ProviderResponse(data: Data(legacyReply.utf8))
        }.outline(goal: "Tie knots", background: "").value
        let lesson = course.lessons[0]
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000042")!
        let options = ["Rabbit out of the hole", "Around the tree", "Back down the hole", "Pull the tail"]
        let choice = PracticeQuestion(id: id, pointID: lesson.points[0].id, kind: .single, prompt: "Which step comes first?",
                                      options: options, correctIndices: [0], explanation: "The rabbit comes out first.")
        let recall = PracticeQuestion(id: UUID(), pointID: lesson.points[0].id, kind: .recall, prompt: "Describe the steps.",
                                      explanation: "Out, around, back.", answer: "Out of the hole, around the tree, back in.",
                                      keyPoints: ["Out", "Around", "Back"])
        let ai = AIService(defaults: defaults()) { _, _ in
            ProviderResponse(data: try JSONEncoder().encode(["questions": [choice, recall]]))
        }
        let first = try await ai.exercises(course: course, lesson: lesson).value
        let second = try await ai.exercises(course: course, lesson: lesson).value
        let expected = OptionShuffle.shuffled(options: options, correctIndices: [0], seed: id)
        XCTAssertEqual(first[0].options, expected.options)
        XCTAssertEqual(first[0].correctIndices, expected.correctIndices)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first[0].correctIndices.map { first[0].options[$0] }, ["Rabbit out of the hole"])
        XCTAssertEqual(first[1], recall)
    }

    func testRepairAfterAnUnreportedAttemptLeavesUsageUnknown() async throws {
        let valid = outline(lessons: legacyLessons)
        var prompts: [String] = []
        let ai = AIService(defaults: defaults()) { _, prompt in
            prompts.append(prompt)
            if prompts.count == 1 { throw ProviderFailure.message("ai.invalid") }
            return ProviderResponse(data: Data(valid.utf8), usage: TokenUsage(input: 20, output: 7))
        }
        let result = try await ai.outline(goal: "Tie knots", background: "")
        XCTAssertEqual(prompts.count, 2)
        XCTAssertFalse(prompts[1].contains("Your previous reply:\n"), "no reply arrived to quote")
        XCTAssertNil(result.usage)
        XCTAssertNil(result.metadata["inputTokens"])
        XCTAssertEqual(result.metadata["repairAttempts"], "1")
        XCTAssertNil(RepairPolicy.total([nil, TokenUsage(input: 20, output: 7)]))
    }

    func testOutlineDifficultyAndLanguageAreLenient() async throws {
        let lessons = #"[{"title":"Bowline","difficultyLevel":9,"points":[{"title":"Rabbit and tree","priority":0,"branchIndex":0}]},{"title":"Checking","difficultyLevel":"3","points":[{"title":"Dress","priority":1,"branchIndex":1}]},{"title":"Start","difficultyLevel":0,"points":[{"title":"Set","priority":1,"branchIndex":1}]}]"#
        for language in [#""""#, "42"] {
            let reply = outline(lessons: lessons).replacingOccurrences(of: #""targetLanguage":null"#, with: #""targetLanguage":"# + language)
            var calls = 0
            let ai = AIService(defaults: defaults()) { _, _ in
                calls += 1
                return ProviderResponse(data: Data(reply.utf8))
            }
            let course = try await ai.outline(goal: "Tie knots", background: "").value
            XCTAssertEqual(calls, 1, language)
            XCTAssertNil(course.targetLanguage, language)
            XCTAssertEqual(course.lessons.map(\.difficultyLevel), [5, 3, 1])
        }
        let legacyReply = outline(lessons: legacyLessons)
        let base = try await AIService(defaults: defaults()) { _, _ in
            ProviderResponse(data: Data(legacyReply.utf8))
        }.outline(goal: "Tie knots", background: "").value
        let reviser = AIService(defaults: defaults()) { _, _ in
            ProviderResponse(data: Data(#"{"title":"Bowline again","difficultyLevel":"hard","points":[{"title":"Loop","priority":0,"branchIndex":0}]}"#.utf8))
        }
        let revised = try await reviser.revise(course: base, chapter: base.chapters[0], lesson: base.lessons[0],
                                               instruction: "Simpler", expand: false).value
        XCTAssertEqual(revised.lessons[0].title, "Bowline again")
        XCTAssertNil(revised.lessons[0].difficultyLevel)
    }

    func testPlaceholderValuesReadAsAbsent() async throws {
        let legacyReply = outline(lessons: legacyLessons)
        let course = try await AIService(defaults: defaults()) { _, _ in
            ProviderResponse(data: Data(legacyReply.utf8))
        }.outline(goal: "Tie knots", background: "").value
        let lesson = course.lessons[0]
        let point = lesson.points[0].id
        let filled = #"{"questions":[{"id":"\#(UUID())","pointID":"\#(point)","kind":"single","prompt":"Which end moves?","options":["Working end","Standing part","Bight"],"correctIndices":[0],"explanation":"The working end moves.","hint":"","sceneID":"","sceneStep":0,"term":"","reading":" ","meaning":"","example":"","audioText":"","answer":"","keyPoints":[]},{"id":"\#(UUID())","pointID":"\#(point)","kind":"recall","prompt":"Name the steps.","options":[],"correctIndices":[],"explanation":"Out, around, back.","answer":"Out, around, back in.","keyPoints":["Out"," ","Back"],"sceneID":""}]}"#
        let ai = AIService(defaults: defaults()) { _, _ in ProviderResponse(data: Data(filled.utf8)) }
        let result = try await ai.exercises(course: course, lesson: lesson).value
        XCTAssertNil(result[0].hint)
        XCTAssertNil(result[0].sceneID)
        XCTAssertNil(result[0].sceneStep)
        XCTAssertNil(result[0].term)
        XCTAssertNil(result[0].answer)
        XCTAssertNil(result[0].keyPoints)
        XCTAssertEqual(result[1].keyPoints, ["Out", "Back"])

        let empty = #"{"questions":[{"id":"\#(UUID())","pointID":"\#(point)","kind":"recall","prompt":"Name the steps.","options":[],"correctIndices":[],"explanation":"Out.","answer":"","keyPoints":[]}]}"#
        var calls = 0
        let strict = AIService(defaults: defaults()) { _, _ in
            calls += 1
            return ProviderResponse(data: Data(empty.utf8))
        }
        do { _ = try await strict.exercises(course: course, lesson: lesson); XCTFail("A recall without an answer was accepted") }
        catch let error as ExerciseError { XCTAssertNotNil(error.reason) }
        XCTAssertEqual(calls, 2)
    }

    func testChallengesAcceptOnlyQuestionsTheAppGrades() async throws {
        let legacyReply = outline(lessons: legacyLessons)
        var course = try await AIService(defaults: defaults()) { _, _ in
            ProviderResponse(data: Data(legacyReply.utf8))
        }.outline(goal: "Tie knots", background: "").value
        let point = course.lessons[0].points[0].id
        let single = PracticeQuestion(id: UUID(), pointID: point, kind: .single, prompt: "Which loop holds?",
                                      options: ["Bowline", "Slip knot", "Granny"], correctIndices: [0], explanation: "It locks.")
        let recall = PracticeQuestion(id: UUID(), pointID: point, kind: .recall, prompt: "Explain the bowline.",
                                      explanation: "It locks.", answer: "The loop locks.", keyPoints: ["Locks"])
        let context = PracticeQuestion(id: UUID(), pointID: point, kind: .context, prompt: "（　）を結びます。",
                                       options: ["ロープ", "水", "駅", "朝"], correctIndices: [0], explanation: "Rope.",
                                       term: "ロープ", reading: "ろーぷ", meaning: "rope", example: "ロープを結びます。")
        var grammar = context
        grammar.id = UUID()
        grammar.kind = .grammar
        func run(_ items: [PracticeQuestion]) async throws -> (Int, Result<[PracticeQuestion], Error>) {
            var calls = 0
            let ai = AIService(defaults: defaults()) { system, _ in
                calls += 1
                XCTAssertTrue(system.contains("no sceneID"))
                return ProviderResponse(data: try JSONEncoder().encode(["questions": items]))
            }
            // Read `calls` only after the request: a tuple evaluates its elements in order.
            let outcome: Result<[PracticeQuestion], Error>
            do { outcome = .success(try await ai.challenge(course: course, branch: course.branches[0], level: 1)) }
            catch { outcome = .failure(error) }
            return (calls, outcome)
        }
        let accepted = try await run([single])
        XCTAssertEqual(accepted.0, 1)
        XCTAssertEqual(try accepted.1.get().map(\.kind), [.single])
        let rejected = try await run([single, recall])
        XCTAssertEqual(rejected.0, 2, "the repair is tried once")
        if case .failure(let error) = rejected.1, case .message(let key)? = error as? ProviderFailure {
            XCTAssertEqual(key, "ai.invalid")
        } else {
            XCTFail("A self-graded recall question was accepted in a challenge")
        }
        let cardElsewhere = try await run([context])
        XCTAssertThrowsError(try cardElsewhere.1.get(), "a vocabulary card outside a Japanese course")

        course.targetLanguage = "ja"
        let japanese = try await run([context])
        XCTAssertEqual(try japanese.1.get().map(\.kind), [.context])
        let dialogue = try await run([grammar])
        XCTAssertThrowsError(try dialogue.1.get())
    }

    func testLessonContextPlacesTheLessonInItsCourse() throws {
        let branch = SkillBranch(title: "Knots", targetLevel: 2, levels: ["a", "b", "c", "d", "e"])
        let lessons = ["One", "Two", "Three"].map {
            Lesson(title: $0, points: [KnowledgePoint(title: $0 + " point", priority: 0, branchID: branch.id)], objective: $0 + " aim")
        }
        let course = Course(title: "Sample", chapters: [Chapter(title: "First", lessons: Array(lessons.prefix(2)), outcome: "Two knots"),
                                                        Chapter(title: "Second", lessons: [lessons[2]])], branches: [branch])
        let context = course.lessonContext(for: lessons[1])
        XCTAssertEqual(context.chapterTitle, "First")
        XCTAssertEqual(context.chapterOutcome, "Two knots")
        XCTAssertEqual(context.earlier, [LessonMention(title: "One", objective: "One aim")])
        XCTAssertEqual(context.next, LessonMention(title: "Three", objective: "Three aim"))
        XCTAssertEqual(context.kind, .concept)
        XCTAssertEqual(context.points.first?.skill, "Knots")
        let outside = course.lessonContext(for: Lesson(title: "Challenge", points: lessons[0].points))
        XCTAssertEqual(outside.chapterTitle, "")
        XCTAssertTrue(outside.earlier.isEmpty)
        XCTAssertNil(outside.next)
    }
}
