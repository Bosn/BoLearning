import Foundation

/// Public, parameter-free routes shared by the desktop widget and its containing app.
enum StudyWidgetRoute: String {
    case today = "bolearn://study/today"
    case review = "bolearn://study/review"

    init?(url: URL) { self.init(rawValue: url.absoluteString) }

    var url: URL { URL(string: rawValue)! }
}
