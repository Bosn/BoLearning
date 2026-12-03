import Foundation

struct JapaneseItem: Identifiable {
    var question: PracticeQuestion
    var lesson: Lesson?
    var deferred = false
    var id: UUID { question.id }
    var scene: String {
        let scope = lesson?.revision.uuidString ?? "starter"
        return scope + "/" + (question.sceneID ?? id.uuidString)
    }
    var cardID: String {
        guard question.kind.isVocabulary, let word = question.term, let reading = question.reading else { return id.uuidString }
        return "ja/" + word.precomposedStringWithCanonicalMapping + "/" + reading.precomposedStringWithCanonicalMapping
    }
}

enum JapaneseReview {
    static let intervals = [1, 3, 7, 14, 30]

    static func next(previous: Int?, correct: Bool, guessed: Bool, sameDay: Bool, now: Date = .now,
                     calendar: Calendar = .current) -> (stage: Int, due: Date) {
        // A retry within one session can repair a miss, but cannot advance the interval a second time.
        let stage = correct && !guessed ? min(intervals.count - 1, max(0, (previous ?? -1) + (sameDay ? 0 : 1))) : 0
        let due = calendar.date(byAdding: .day, value: intervals[stage], to: calendar.startOfDay(for: now)) ?? now
        return (stage, due)
    }

    static func activeEvents(_ events: [StudyEvent], course: Course) -> [StudyEvent] {
        let revisions = Dictionary(course.chapters.flatMap(\.lessons).map { ($0.id, $0.revision) }, uniquingKeysWith: { _, new in new })
        return events.filter {
            guard $0.courseID == course.id, $0.details["cardID"] != nil,
                  $0.kind == "answer" || $0.kind == "japaneseReview" else { return false }
            guard let lessonID = $0.lessonID else { return true }
            guard let revision = revisions[lessonID] else { return false }
            return revision == $0.revision
        }.sorted { $0.date < $1.date }
    }

    private struct StarterDeck: Codable {
        var language: String
        var questions: [PracticeQuestion]
    }
    static func starterPath(_ course: UUID) -> String {
        "courses/\(course.uuidString)/language/starter-deck.json"
    }

    @MainActor static func pool(store: LearningStore, course: Course, initializeStarter: Bool = false,
                                language: String = AppLanguage.current, includeKnown: Bool = false) throws -> [JapaneseItem] {
        let generated = course.chapters.flatMap(\.lessons).flatMap { lesson in
            store.allPracticeQuestions(course: course.id, lesson: lesson).compactMap { q -> JapaneseItem? in
                guard q.kind.isVocabulary || q.kind == .grammar || q.kind == .placement else { return nil }
                return JapaneseItem(question: q, lesson: lesson)
            }
        }
        let seeds = try starters(store: store, course: course, initializeStarter: initializeStarter, language: language)
        let generatedWords = Set(generated.map(\.cardID))
        let extraWords = seeds.filter { $0.question.kind.isVocabulary && !generatedWords.contains($0.cardID) }
        let scene = generated.contains(where: { $0.question.kind == .grammar }) ? [] : seeds.filter { $0.question.kind == .grammar }
        let items = generated + extraWords + scene
        return includeKnown ? items : practicePool(items, store: store, course: course)
    }

    @MainActor static func starters(store: LearningStore, course: Course, initializeStarter: Bool = false,
                                    language: String = AppLanguage.current) throws -> [JapaneseItem] {
        let path = starterPath(course.id)
        if let data = try store.privateFile(relativePath: path) {
            return try LibraryJSON.decode(StarterDeck.self, from: data).questions.map { JapaneseItem(question: $0) }
        } else if initializeStarter {
            let deck = StarterDeck(language: language, questions: JapaneseSeeds.items(language: language).map(\.question))
            let data = try store.privateFileOrCreate(try LibraryJSON.encode(deck), relativePath: path)
            return try LibraryJSON.decode(StarterDeck.self, from: data).questions.map { JapaneseItem(question: $0) }
        } else {
            // Dashboard preflight can inspect the built-in content without creating a course file.
            return JapaneseSeeds.items(language: language)
        }
    }

    @MainActor static func practicePool(_ pool: [JapaneseItem], store: LearningStore, course: Course) -> [JapaneseItem] {
        let adaptation = CourseProgress(course: course, store: store).adaptation
        return pool.compactMap { item in
            guard !adaptation.isKnown(item.question, lesson: item.lesson) else { return nil }
            var routed = item
            routed.deferred = adaptation.isDeferred(item.question, lesson: item.lesson)
            return routed
        }
    }

    static func queue(pool: [JapaneseItem], events: [StudyEvent], limit: Int, now: Date = .now,
                      calendar: Calendar = .current) -> [JapaneseItem] {
        let history = Dictionary(grouping: events) { $0.details["cardID"] ?? "" }
        let orderedPool = pool.filter { !$0.deferred } + pool.filter(\.deferred)
        let vocab = orderedPool.filter { $0.question.kind.isVocabulary }
        let grouped = Dictionary(grouping: vocab, by: \.cardID)
        var seen = Set<String>(), due: [(JapaneseItem, Date)] = [], fresh: [JapaneseItem] = [], retries: [JapaneseItem] = []
        let fmt = ISO8601DateFormatter()
        for item in vocab where seen.insert(item.cardID).inserted {
            let variants = grouped[item.cardID] ?? [item]
            let prior = history[item.cardID] ?? []
            let next = variants[prior.count % variants.count]
            if let last = prior.last {
                if last.details["retryPending"] == "true", calendar.isDate(last.date, inSameDayAs: now) { retries.append(next) }
                else if let d = last.details["due"].flatMap(fmt.date), d <= now { due.append((next, d)) }
            } else { fresh.append(next) }
        }
        let used = Set(events.filter { calendar.isDate($0.date, inSameDayAs: now) && $0.details["isNew"] == "true" }.compactMap { $0.details["cardID"] }).count
        var queue = due.sorted { $0.1 < $1.1 }.map(\.0) + fresh.prefix(max(0, limit - used)) + retries
        let sceneItems = pool.filter { $0.question.kind == .grammar }
        var seenScenes = Set<String>()
        let ordered = sceneItems.map(\.scene).filter { seenScenes.insert($0).inserted }
        let past = events.filter { $0.details["gradeMode"] == "grammar" }
        let today = past.filter { calendar.isDate($0.date, inSameDayAs: now) }
        if !ordered.isEmpty {
            let days = Set(past.filter { !calendar.isDate($0.date, inSameDayAs: now) }.map { calendar.startOfDay(for: $0.date) })
            let picked = today.last?.details["scene"] ?? ordered[days.count % ordered.count]
            let answered = Set(today.compactMap { $0.details["questionID"] })
            queue += sceneItems.filter { $0.scene == picked && !answered.contains($0.id.uuidString) }
                .sorted { ($0.question.sceneStep ?? 0) < ($1.question.sceneStep ?? 0) }
        }
        return queue.filter { !$0.deferred } + queue.filter(\.deferred)
    }

    /// Words due now, new words still allowed today under the course's saved daily allowance, and the next due day of every
    /// scheduled word, for planning. The schedule itself is the one `queue` uses.
    struct DailyCounts: Equatable {
        var dueWords = 0
        var newWords = 0
        var dueDates: [Date] = []
    }

    static func dailyLimitPath(_ course: UUID) -> String { "courses/\(course.uuidString)/language/daily-limit.json" }

    /// The new-word allowance the daily session saves, 0...30, 5 until the learner changes it.
    @MainActor static func dailyLimit(store: LearningStore, course: Course) -> Int {
        guard let data = try? store.privateFile(relativePath: dailyLimitPath(course.id)),
              let value = try? JSONDecoder().decode(Int.self, from: data) else { return 5 }
        return min(30, max(0, value))
    }

    @MainActor static func dailyCounts(store: LearningStore, course: Course, now: Date = .now,
                                       calendar: Calendar = .current) -> DailyCounts {
        guard course.targetLanguage == "ja", let items = try? pool(store: store, course: course) else { return DailyCounts() }
        let events = activeEvents(store.events, course: course)
        let limit = dailyLimit(store: store, course: course)
        let reviewing = queue(pool: items, events: events, limit: 0, now: now, calendar: calendar)
        let withNew = queue(pool: items, events: events, limit: limit, now: now, calendar: calendar)
        let due = reviewing.filter { $0.question.kind.isVocabulary }.count
        let total = withNew.filter { $0.question.kind.isVocabulary }.count
        var latest: [String: StudyEvent] = [:]
        for event in events { if let card = event.details["cardID"] { latest[card] = event } }
        let cards = Set(items.filter { $0.question.kind.isVocabulary }.map(\.cardID))
        let formatter = ISO8601DateFormatter()
        var dates: [Date] = []
        for card in cards.sorted() {
            guard let last = latest[card] else { continue }
            if last.details["retryPending"] == "true", calendar.isDate(last.date, inSameDayAs: now) { dates.append(now) }
            else if let date = last.details["due"].flatMap(formatter.date) { dates.append(date) }
        }
        return DailyCounts(dueWords: due, newWords: max(0, total - due), dueDates: dates)
    }

    @MainActor static func dueCount(store: LearningStore, course: Course, now: Date = .now) -> Int {
        guard course.targetLanguage == "ja" else { return 0 }
        let events = activeEvents(store.events, course: course)
        guard !events.isEmpty else { return 0 }
        guard let items = try? pool(store: store, course: course) else { return 0 }
        return queue(pool: items, events: events, limit: 0, now: now)
            .filter { $0.question.kind.isVocabulary }.count
    }
}

// Public starter content covers only a short station/café visit. New material comes from the learner's own course.
enum JapaneseSeeds {
    private struct Word {
        let term: String, kana: String, sentence: String
        let meanings: [String]
    }
    private static let words = [
        Word(term: "水", kana: "みず", sentence: "水をください。", meanings: ["water", "水", "飲む水", "물"]),
        Word(term: "切符", kana: "きっぷ", sentence: "切符を二枚ください。", meanings: ["ticket", "车票", "乗車券", "승차권"]),
        Word(term: "駅", kana: "えき", sentence: "駅はどこですか。", meanings: ["station", "车站", "電車に乗る場所", "역"]),
        Word(term: "店", kana: "みせ", sentence: "この店で買います。", meanings: ["shop", "商店", "買い物をする場所", "가게"]),
        Word(term: "朝", kana: "あさ", sentence: "朝、駅に行きます。", meanings: ["morning", "早晨", "一日の早い時間", "아침"]),
        Word(term: "出口", kana: "でぐち", sentence: "出口はこちらです。", meanings: ["exit", "出口", "外へ出る所", "출구"])
    ]

    static func items(language: String) -> [JapaneseItem] {
        let languages = ["en", "zh-Hans", "ja", "ko"]
        let i = languages.firstIndex(of: language) ?? 1
        let asks = ["What does this word mean here?", "这个词在句中是什么意思？", "文中のこの言葉はどんな意味ですか。", "문장에서 이 단어는 무슨 뜻인가요?"]
        let point = UUID(uuidString: "731F42E8-A1A2-4140-878B-000000000000")!
        let clozes = [
            "のどが渇いたので、（　）を飲みます。", "電車に乗るため、（　）を一枚買います。", "電車が止まり、乗り降りする場所は（　）です。",
            "お客さんが商品を買う場所は（　）です。", "夜が明けて一日が始まる時間は（　）です。", "建物の外へ出るドアには（　）と書いてあります。"
        ]
        let fill = ["Choose a word to complete the sentence.", "选择适合句意的词。", "文に合う言葉を選んでください。", "문맥에 맞는 단어를 고르세요."]
        let listen = ["Listen and choose the meaning.", "听日语，选择它的意思。", "聞こえた言葉の意味を選んでください。", "일본어를 듣고 맞는 뜻을 고르세요."]
        func seedID(_ n: Int) -> UUID { UUID(uuidString: String(format: "731F42E8-A1A2-4140-878B-%012d", n))! }
        var items: [JapaneseItem] = []
        for (position, w) in words.enumerated() {
            let kinds: [PracticeKind] = [.word, .context, .listening]
            for variant in 0..<3 {
                let kind = kinds[(position + variant) % kinds.count]
                let option: (Word) -> String = { kind == .context ? $0.term : $0.meanings[i] }
                let correctSlot = (position + variant) % 4
                var options = (1...3).map { option(words[(position + $0) % words.count]) }
                options.insert(option(w), at: correctSlot)
                let prompt = kind == .listening ? listen[i] : kind == .context ? fill[i] + "\n" + clozes[position] :
                    asks[i] + "\n" + w.term + "　·　" + w.sentence
                let legacyIndex = kind == .word ? position + 1 : 100 + 3 * position + variant
                let q = PracticeQuestion(id: seedID(legacyIndex), pointID: point, kind: kind, prompt: prompt, options: options,
                                         correctIndices: [correctSlot], explanation: w.term + "（" + w.kana + "）＝ " + w.meanings[i],
                                         term: w.term, reading: w.kana, meaning: w.meanings[i], example: w.sentence, audioText: w.term,
                                         difficultyLevel: kind == .word ? 1 : 2)
                items.append(JapaneseItem(question: q))
            }
        }
        func addScene(id: Int, scene: String, step: Int, prompts: [String], dialogue: String, options: [String], right: Int, explanations: [String]) {
            let q = PracticeQuestion(id: seedID(id), pointID: point, kind: .grammar,
                                     prompt: prompts[i] + "\n" + dialogue, options: options, correctIndices: [right], explanation: explanations[i],
                                     example: dialogue + "\n" + options[right],
                                     audioText: dialogue.components(separatedBy: "\n").map { String($0.split(separator: "：").last ?? "") }.joined() + options[right],
                                     sceneID: scene, sceneStep: step, difficultyLevel: 2)
            items.append(JapaneseItem(question: q))
        }
        addScene(id: 20, scene: "cafe", step: 1,
                 prompts: ["At a café, order water politely.", "在咖啡店，礼貌地点水。", "カフェで水を丁寧に頼みましょう。", "카페에서 물을 정중하게 주문하세요."],
                 dialogue: "店員：何になさいますか。", options: ["駅へ行きます。", "水をください。", "出口です。", "朝です。"], right: 1,
                 explanations: ["〜をください requests an item politely.", "「〜をください」用于礼貌地索取物品。", "「〜をください」は物を丁寧に頼む表現です。", "「〜をください」는 물건을 정중하게 요청하는 표현입니다."])
        addScene(id: 21, scene: "cafe", step: 2,
                 prompts: ["Ask for two glasses.", "告诉店员要两杯。", "グラス二杯分を頼みましょう。", "두 잔 달라고 하세요."], dialogue: "客：水をください。\n店員：何杯お持ちしましょうか。",
                 options: ["二枚お願いします。", "二時です。", "二杯お願いします。", "二人です。"], right: 2,
                 explanations: ["杯 (はい) counts glasses of a drink. Two glasses is 二杯 (にはい).", "「杯」是饮品的量词，两杯读作「にはい」。", "飲み物は「杯」で数えます。二杯は「にはい」と読みます。", "음료는 「杯」로 셉니다. 두 잔인 「二杯」는 にはい라고 읽습니다."])
        addScene(id: 22, scene: "station", step: 1,
                 prompts: ["At the station, request one ticket to Kyoto.", "在车站买一张去京都的票。", "駅で京都までの切符を一枚頼みましょう。", "역에서 교토행 표 한 장을 요청하세요."],
                 dialogue: "駅員：どちらまでですか。", options: ["京都まで一枚ください。", "二人です。", "水を一杯ください。", "朝です。"], right: 0,
                 explanations: ["まで marks the destination. 枚 counts tickets.", "「まで」表示终点，「枚」用于数车票。", "「まで」は目的地を表します。切符は「枚」で数えます。", "「まで」는 목적지를, 「枚」는 표의 수량을 나타냅니다."])
        addScene(id: 23, scene: "station", step: 2,
                 prompts: ["Confirm that you want a one-way ticket.", "确认只买单程票。", "片道切符を希望すると答えましょう。", "편도 승차권을 원한다고 답하세요."],
                 dialogue: "客：京都まで一枚ください。\n駅員：片道ですか、往復ですか。", options: ["明日です。", "一杯ください。", "出口です。", "片道でお願いします。"], right: 3,
                 explanations: ["片道 (かたみち) is one way. 往復 (おうふく) is a return trip.", "「片道」是单程，「往復」是往返。", "「片道」は行きだけ、「往復」は行きと帰りのことです。", "「片道」는 편도, 「往復」는 왕복입니다."])
        return items
    }
}
