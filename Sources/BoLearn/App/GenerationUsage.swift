import SwiftUI

extension TokenUsage {
    init?(eventDetails: [String: String]) {
        guard let usage = Self.reported(
            input: eventDetails["inputTokens"].flatMap(Int.init),
            output: eventDetails["outputTokens"].flatMap(Int.init))
        else { return nil }
        self = usage
    }
}

struct BatchUsageSummary {
    let planned: Int
    let completed: Int
    let reports: [TokenUsage]
    let requests: Int
    let partialReports: Int

    init?(events: [StudyEvent], courseID: UUID, scopeID: UUID, runID requestedRun: UUID? = nil) {
        guard let run = events.last(where: {
            $0.kind == "batchGenerationStarted" && $0.courseID == courseID
                && $0.details["batchScopeID"] == scopeID.uuidString
                && (requestedRun == nil || $0.details["batchRunID"] == requestedRun?.uuidString)
        }), let runID = run.details["batchRunID"],
            let planned = run.details["plannedRequests"].flatMap(Int.init), planned > 0
        else { return nil }
        let scoped = events.filter { $0.courseID == courseID && $0.details["batchRunID"] == runID }
        let results = scoped.filter { $0.kind == "generatedLecture" || $0.kind == "generatedExercises" }
        let attempts = scoped.filter { $0.kind == "batchMaterialAttempt" }
        let logged = Dictionary(attempts.compactMap { event in event.details["attemptID"].map { ($0, event) } },
                                uniquingKeysWith: { _, last in last })
        // Older runs and a completion written just before interruption still have a generated-material event.
        let legacy = results.filter { event in
            guard let id = event.details["batchAttemptID"] else { return true }
            return logged[id] == nil
        }
        let accounted = Array(logged.values) + legacy
        self.planned = planned
        completed = results.count
        requests = accounted.count
        reports = accounted.compactMap { TokenUsage(eventDetails: $0.details) }
        partialReports = accounted.filter {
            $0.details["usageComplete"] == "false" && TokenUsage(eventDetails: $0.details) != nil
        }.count
    }
}

/// Decimal accumulation preserves a full reported total even when several Int-sized counts are added.
struct ReportedTokens: Equatable {
    let input: Decimal
    let output: Decimal
    var total: Decimal { input + output }

    init?(_ reports: [TokenUsage]) {
        guard !reports.isEmpty else { return nil }
        input = reports.reduce(Decimal.zero) { $0 + Decimal($1.input) }
        output = reports.reduce(Decimal.zero) { $0 + Decimal($1.output) }
    }

    private func number(_ amount: Decimal) -> String {
        amount.formatted(Decimal.FormatStyle.number.locale(Presentation.locale))
    }
    var totalText: String { number(total) }
    var breakdownText: String { LF("app.tokenUsageCounts", number(input), number(output)) }
    var combinedText: String { LF("tasks.tokensCombined", number(input), number(output), number(total)) }
}

struct TokenUsageLabel: View {
    let reports: [TokenUsage]

    init(eventDetails: [String: String]) {
        reports = TokenUsage(eventDetails: eventDetails).map { [$0] } ?? []
    }

    init(reports: [TokenUsage]) {
        self.reports = reports
    }

    private var caption: String {
        ReportedTokens(reports)?.combinedText ?? L("app.tokenUsageUnavailable")
    }

    var body: some View {
        Text(verbatim: caption).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }
}
