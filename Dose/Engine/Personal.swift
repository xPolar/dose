import Foundation

enum BiologicalSex: String, Codable, CaseIterable, Identifiable {
    case female, male

    var id: String { rawValue }
    var label: String { self == .female ? "Female" : "Male" }
}

enum Tolerance: String, Codable, CaseIterable, Identifiable {
    case low, normal, high

    var id: String { rawValue }
    var label: String {
        switch self {
        case .low: "Low"
        case .normal: "Normal"
        case .high: "High"
        }
    }

    var factor: Double {
        switch self {
        case .low: 0.7
        case .normal: 1
        case .high: 1.6
        }
    }
}

enum CaffeineMetabolism: String, Codable, CaseIterable, Identifiable {
    case slow, average, fast

    var id: String { rawValue }
    var label: String {
        switch self {
        case .slow: "Slow"
        case .average: "Average"
        case .fast: "Fast"
        }
    }

    var halfLifeMin: Double {
        switch self {
        case .slow: 420
        case .average: 300
        case .fast: 210
        }
    }
}

struct BodyProfile: Codable, Hashable {
    static let defaultWeightKg = 75.0
    static let defaultHeightCm = 175.0
    static let assumedAge = 30

    var weightKg: Double?
    var heightCm: Double?
    var sex: BiologicalSex?
    var birthYear: Int?

    var isEmpty: Bool { weightKg == nil && heightCm == nil && sex == nil && birthYear == nil }
    var weight: Double { weightKg ?? Self.defaultWeightKg }
    var height: Double { heightCm ?? Self.defaultHeightCm }

    func age(at date: Date) -> Int? {
        birthYear.map { max(Calendar.current.component(.year, from: date) - $0, 0) }
    }
}

struct Personal: Codable, Hashable {
    var body = BodyProfile()
    var tolerances: [String: Tolerance] = [:]
    var caffeine: CaffeineMetabolism = .average
    var penOilMgPerPuff: Double?
    var usUnits = false

    static let standard = Personal()
    static let storageKey = "personal.v1"
    static let toleranceSubstances = ["THC", "Nicotine", "Caffeine", "Alcohol"]

    static func toleranceKey(_ substance: String) -> String {
        substance == "Cannabis" ? "THC" : substance
    }

    func tolerance(for substance: String) -> Tolerance {
        tolerances[Self.toleranceKey(substance)] ?? .normal
    }

    func halfLife(for substance: String) -> Double? {
        substance == "Caffeine" ? caffeine.halfLifeMin : nil
    }

    func bodyFactor(for substance: String) -> Double {
        switch substance {
        case "Caffeine": body.weight / BodyProfile.defaultWeightKg
        case "Alcohol": Alcohol.distribution(body).liters / Alcohol.referenceLiters
        default: 1
        }
    }

    func tierScale(for substance: String) -> Double {
        tolerance(for: substance).factor * bodyFactor(for: substance)
    }

    func scaled(tiers: [Double?]?, for substance: String) -> [Double?]? {
        let s = tierScale(for: substance)
        return tiers?.map { $0.map { $0 * s } }
    }

    static func load(_ defaults: UserDefaults = .standard) -> Personal {
        guard let data = defaults.data(forKey: storageKey), let p = try? JSONDecoder().decode(Personal.self, from: data) else { return .standard }
        return p
    }

    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }
}

enum Alcohol {
    enum Method: String {
        case watson = "Watson"
        case widmark = "Widmark"
    }

    static let bloodWaterFraction = 0.8065
    static let eliminationGramsPerLiterHour = 0.15
    static let absorptionHalfLifeMin = 9.0
    static let standardDrinkGrams = 14.0

    static func watsonTotalBodyWater(weightKg: Double, heightCm: Double, sex: BiologicalSex, age: Int) -> Double {
        switch sex {
        case .male: 2.447 - 0.09516 * Double(age) + 0.1074 * heightCm + 0.3362 * weightKg
        case .female: -2.097 + 0.1069 * heightCm + 0.2466 * weightKg
        }
    }

    static func widmarkR(_ sex: BiologicalSex?) -> Double {
        switch sex {
        case .male: 0.68
        case .female: 0.55
        case nil: 0.615
        }
    }

    static func distribution(_ body: BodyProfile, at date: Date = Date()) -> (liters: Double, method: Method) {
        if let w = body.weightKg, let h = body.heightCm, let sex = body.sex {
            let tbw = watsonTotalBodyWater(weightKg: w, heightCm: h, sex: sex, age: body.age(at: date) ?? BodyProfile.assumedAge)
            return (max(tbw, 10) / bloodWaterFraction, .watson)
        }
        return (widmarkR(body.sex) * body.weight, .widmark)
    }

    static let referenceLiters = distribution(BodyProfile()).liters

    static func eliminationPerMin(_ body: BodyProfile) -> Double {
        eliminationGramsPerLiterHour * distribution(body).liters / 60
    }

    static func bac(grams: Double, body: BodyProfile) -> Double {
        max(grams, 0) / distribution(body).liters / 10
    }

    static func bodyGrams(doses: [(grams: Double, start: Date)], at now: Date, body: BodyProfile) -> Double {
        guard let first = doses.map(\.start).min(), now > first else { return 0 }
        let ka = log(2) / absorptionHalfLifeMin
        let k0 = eliminationPerMin(body)
        var grams = 0.0
        var t = first
        while t < now {
            let next = min(t.addingTimeInterval(60), now)
            let absorbed = doses.reduce(0.0) { acc, d in
                let a = t.timeIntervalSince(d.start) / 60
                let b = next.timeIntervalSince(d.start) / 60
                guard b > 0 else { return acc }
                return acc + d.grams * (exp(-ka * max(a, 0)) - exp(-ka * b))
            }
            grams = max(grams + absorbed - k0 * next.timeIntervalSince(t) / 60, 0)
            t = next
        }
        return grams
    }
}
