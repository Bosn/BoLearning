import Foundation
import WidgetKit

enum RecallPrompt: String, CaseIterable {
    case explain = "widget.prompt.explain"
    case sequence = "widget.prompt.sequence"
    case compare = "widget.prompt.compare"
    case example = "widget.prompt.example"
    case predict = "widget.prompt.predict"
    case exception = "widget.prompt.exception"
    case mistake = "widget.prompt.mistake"

    static func on(_ date: Date, calendar: Calendar) -> Self {
        // Foundation numbers Sunday as one. The sequence starts on Monday.
        let index = (calendar.component(.weekday, from: date) + 5) % 7
        return allCases[index]
    }
}

struct DailyStudyEntry: TimelineEntry {
    let date: Date
    let timeZone: TimeZone
    let prompt: RecallPrompt

    func dayLabel(locale: Locale) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.abbreviated).month(.abbreviated).day())
    }

    init(date: Date, calendar: Calendar = .autoupdatingCurrent) {
        self.date = date
        timeZone = calendar.timeZone
        prompt = .on(date, calendar: calendar)
    }
}

struct DailyStudyProvider: TimelineProvider {
    func placeholder(in context: Context) -> DailyStudyEntry {
        DailyStudyEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (DailyStudyEntry) -> Void) {
        completion(DailyStudyEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DailyStudyEntry>) -> Void) {
        completion(Timeline(entries: Self.entries(from: Date(), calendar: .autoupdatingCurrent), policy: .atEnd))
    }

    /// A week of future entries lets WidgetKit change the prompt at local midnight without waking BoLearn.
    static func entries(from now: Date, calendar: Calendar) -> [DailyStudyEntry] {
        let today = calendar.startOfDay(for: now)
        var entries = [DailyStudyEntry(date: now, calendar: calendar)]
        for offset in 1...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            entries.append(DailyStudyEntry(date: calendar.startOfDay(for: day), calendar: calendar))
        }
        return entries
    }
}
