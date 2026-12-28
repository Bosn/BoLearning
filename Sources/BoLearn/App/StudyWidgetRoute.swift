import Foundation

/// Public, parameter-free routes shared by the desktop widget and its containing app.
enum StudyWidgetRoute: String {
    #if APP_STORE
    case today = "bolearn-store://study/today"
    case review = "bolearn-store://study/review"
    #else
    case today = "bolearn://study/today"
    case review = "bolearn://study/review"

    #endif

    init?(url: URL) { self.init(rawValue: url.absoluteString) }

    var url: URL { URL(string: rawValue)! }
}
