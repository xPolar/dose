import Foundation

struct WidgetSnapshot: Codable, Hashable {
    struct Point: Codable, Hashable {
        var t: Date
        var amount: Double
        var effect: Double
    }

    struct Marker: Codable, Hashable {
        var label: String
        var t: Date
    }

    var generatedAt: Date
    var title: String
    var code: String
    var doseLabel: String
    var points: [Point]
    var markers: [Marker]
    var phases: [PhaseWindow]

    struct PhaseWindow: Codable, Hashable {
        var phase: String
        var label: String
        var start: Date
        var end: Date
        var nextLabel: String
        var nextAt: Date?
    }

    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "DoseAppGroup") as? String ?? "group.com.doseapp.dose"

    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appendingPathComponent("widget-snapshot.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let url = Self.url else { return }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        if let data = try? e.encode(self) { try? data.write(to: url, options: .atomic) }
    }

    func amount(at date: Date) -> Double {
        guard let i = points.firstIndex(where: { $0.t >= date }) else { return points.last?.amount ?? 0 }
        guard i > 0 else { return points[i].amount }
        let a = points[i - 1]
        let b = points[i]
        let f = date.timeIntervalSince(a.t) / max(b.t.timeIntervalSince(a.t), 1)
        return a.amount + (b.amount - a.amount) * f
    }

    func window(at date: Date) -> PhaseWindow? {
        phases.first { $0.start <= date && date < $0.end }
    }
}

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

struct DoseActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: String
        var phaseLabel: String
        var nextLabel: String
        var nextAt: Date?
        var nextIcon: String
        var endAt: Date
        var mgInBody: Double
        var effect: Double
        var updatedAt: Date
        var curve: [Double]
        var curveStart: Date
        var curveEnd: Date
        var estimate: Bool? = nil
        var detail: String? = nil
    }

    var title: String
    var code: String
    var doseLabel: String
    var takenAt: Date
    var cartID: String? = nil
}
#endif
