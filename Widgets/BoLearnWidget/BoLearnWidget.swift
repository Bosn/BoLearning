import SwiftUI
import WidgetKit

@main
struct BoLearnWidgetBundle: WidgetBundle {
    var body: some Widget {
        DailyStudyWidget()
    }
}

struct DailyStudyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BoLearnDailyStudy", provider: DailyStudyProvider()) { entry in
            DailyStudyWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("widget.name"))
        .description(Text("widget.description"))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
