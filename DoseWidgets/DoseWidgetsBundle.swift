import SwiftUI
import WidgetKit

@main
struct DoseWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CurveWidget()
        DoseLiveActivity()
    }
}

enum WFmt {
    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return f
    }()

    static func mg(_ v: Double) -> String {
        v >= 100 ? String(format: "%.0f", v) : v >= 10 ? String(format: "%.1f", v) : String(format: "%.2f", v)
    }
}
