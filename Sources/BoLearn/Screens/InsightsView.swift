import SwiftUI

/// Insights: how consistently the learner studies (Overview) and what they have done (History).
/// The tab follows `nav.destination`, so ⌘5 and the sidebar open Overview and other screens can link to History.
struct InsightsView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject var nav: Navigation

    private var tab: Binding<Destination> {
        Binding(get: { nav.destination == .history ? .history : .dashboard },
                set: { nav.destination = $0 })
    }

    var body: some View {
        if nav.destination == .history {
            HistoryView(store: store, tabs: InsightsTabs(selection: tab))
        } else {
            DashboardView(store: store, tabs: InsightsTabs(selection: tab))
        }
    }
}

/// The Overview and History switch, shown in the page header of both.
struct InsightsTabs: View {
    let selection: Binding<Destination>

    var body: some View {
        Picker(L("nav.insights"), selection: selection) {
            Text(L("nav.overview")).tag(Destination.dashboard)
            Text(L("nav.history")).tag(Destination.history)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier("nav.insights")
    }
}
