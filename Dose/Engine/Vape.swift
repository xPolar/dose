import Foundation

enum PuffSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case light, normal, heavy

    var id: String { rawValue }
    var label: String {
        switch self {
        case .light: "Light"
        case .normal: "Normal"
        case .heavy: "Heavy"
        }
    }

    var seconds: Double {
        switch self {
        case .light: 2
        case .normal: 4
        case .heavy: 6
        }
    }

    var puffs: Double { seconds / Vape.normalPuffSeconds }
}

enum OilType: String, Codable, CaseIterable, Identifiable {
    case distillate, liveResin, rosin

    var id: String { rawValue }
    var label: String {
        switch self {
        case .distillate: "Distillate"
        case .liveResin: "Live Resin"
        case .rosin: "Rosin"
        }
    }
}

struct CartCalibration: Hashable {
    var loggedPuffs: Double
    var totalTHCMg: Double
    var mgPerPuff: Double
    var previousMgPerPuff: Double
    var clamped: Bool
}

enum Vape {
    static let substance = "THC"
    static let route = "inhalation"
    static let code = "PEN"
    static let normalPuffSeconds = 4.0
    static let defaultTHCPercent = 85.0
    static let defaultSizeGrams = 1.0
    static let defaultMgPerPuff = 4.0
    static let bioavailability = 0.35
    static let plasmaTmaxMin = 8.0
    static let activeHalfLifeMin = 75.0
    static let sizes: [Double] = [0.5, 1, 2]
    static let mgPerPuffRange: ClosedRange<Double> = 1...12
    static let holdSecondsRange: ClosedRange<Double> = 0.5...12
    static let minPuffsToCalibrate = 20.0

    static func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }

    static func totalTHCMg(sizeGrams: Double, thcPercent: Double) -> Double {
        sizeGrams * 1000 * thcPercent / 100
    }

    static func defaultMgPerPuff(thcPercent: Double, baselineOilMgPerPuff: Double?) -> Double {
        let oil = baselineOilMgPerPuff ?? defaultMgPerPuff / (defaultTHCPercent / 100)
        return clamp(oil * thcPercent / 100, mgPerPuffRange)
    }

    static func puffs(holdSeconds: Double) -> Double {
        clamp(holdSeconds, holdSecondsRange) / normalPuffSeconds
    }

    static func mg(puffs: Double, mgPerPuff: Double) -> Double {
        puffs * mgPerPuff
    }

    static func absorbed(_ mg: Double) -> Double { mg * bioavailability }

    static func backfillTimes(hits: Int, minutes: Double, endingAt end: Date) -> [Date] {
        guard hits > 0 else { return [] }
        let span = max(minutes, 0) * 60
        guard hits > 1 else { return [end.addingTimeInterval(-span / 2)] }
        let start = end.addingTimeInterval(-span)
        return (0..<hits).map { start.addingTimeInterval(span * Double($0) / Double(hits - 1)) }
    }

    static func calibrate(totalTHCMg: Double, loggedPuffs: Double, previousMgPerPuff: Double) -> CartCalibration? {
        guard loggedPuffs >= minPuffsToCalibrate, totalTHCMg > 0 else { return nil }
        let raw = totalTHCMg / loggedPuffs
        let v = clamp(raw, mgPerPuffRange)
        return CartCalibration(loggedPuffs: loggedPuffs, totalTHCMg: totalTHCMg, mgPerPuff: v, previousMgPerPuff: previousMgPerPuff, clamped: v != raw)
    }

    static func range(_ mg: Double) -> (lo: Double, hi: Double) {
        (mg * 0.7, mg * 1.3)
    }

    static func rangeLabel(_ mg: Double) -> String {
        guard mg >= 0.5 else { return mg > 0.05 ? "<1" : "0" }
        let r = range(mg)
        let lo = r.lo < 2 ? (r.lo * 2).rounded() / 2 : r.lo.rounded()
        let hi = r.hi < 2 ? (r.hi * 2).rounded() / 2 : r.hi.rounded()
        if lo == hi { return "~" + Fmt.amount(lo) }
        return Fmt.amount(lo) + "–" + Fmt.amount(hi)
    }

    static func approx(_ mg: Double) -> String {
        mg < 0.5 ? (mg > 0.05 ? "<1" : "0") : "~" + Fmt.amount(mg < 2 ? (mg * 2).rounded() / 2 : mg.rounded())
    }
}
