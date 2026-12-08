import Foundation

struct ReleaseInput: Codable, Hashable {
    enum Kind: String, Codable {
        case firstOrder = "first_order"
        case zeroOrder = "zero_order"
    }

    var fraction: Double
    var kind: Kind
    var lagMin: Double
    var tmaxMin: Double?
    var absorptionHalfLifeMin: Double?
    var durationMin: Double?

    enum CodingKeys: String, CodingKey {
        case fraction, kind
        case lagMin = "lag_min"
        case tmaxMin = "tmax_min"
        case absorptionHalfLifeMin = "absorption_half_life_min"
        case durationMin = "duration_min"
    }

    init(fraction: Double, kind: Kind, lagMin: Double = 0, tmaxMin: Double? = nil, absorptionHalfLifeMin: Double? = nil, durationMin: Double? = nil) {
        self.fraction = fraction
        self.kind = kind
        self.lagMin = lagMin
        self.tmaxMin = tmaxMin
        self.absorptionHalfLifeMin = absorptionHalfLifeMin
        self.durationMin = durationMin
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fraction = try c.decode(Double.self, forKey: .fraction)
        kind = try c.decode(Kind.self, forKey: .kind)
        lagMin = try c.decodeIfPresent(Double.self, forKey: .lagMin) ?? 0
        tmaxMin = try c.decodeIfPresent(Double.self, forKey: .tmaxMin)
        absorptionHalfLifeMin = try c.decodeIfPresent(Double.self, forKey: .absorptionHalfLifeMin)
        durationMin = try c.decodeIfPresent(Double.self, forKey: .durationMin)
    }
}

struct ReleaseProfile: Hashable {
    var inputs: [ReleaseInput]
    var halfLifeMin: Double
    var defaultTmaxMin: Double
    var approximate: Bool
    var eliminationPerMin: Double? = nil

    var ke: Double { log(2) / halfLifeMin }

    func ka(for input: ReleaseInput) -> Double {
        if let h = input.absorptionHalfLifeMin, h > 0 { return log(2) / h }
        return PK.absorptionRate(tmax: input.tmaxMin ?? defaultTmaxMin, ke: ke)
    }

    func amount(dose: Double, minutes t: Double, extraLag: Double = 0) -> Double {
        if let k0 = eliminationPerMin {
            let elapsed = t - extraLag
            guard elapsed > 0 else { return 0 }
            let absorbed = inputs.reduce(0.0) { acc, input in
                let tau = elapsed - input.lagMin
                return tau > 0 ? acc + dose * input.fraction * (1 - exp(-ka(for: input) * tau)) : acc
            }
            return max(absorbed - k0 * elapsed, 0)
        }
        return inputs.indices.reduce(0) { $0 + component(at: $1, dose: dose, minutes: t, extraLag: extraLag) }
    }

    func component(at i: Int, dose: Double, minutes t: Double, extraLag: Double = 0) -> Double {
        let input = inputs[i]
        let tau = t - input.lagMin - extraLag
        guard tau > 0 else { return 0 }
        let d = dose * input.fraction
        switch input.kind {
        case .firstOrder:
            return PK.firstOrder(dose: d, ka: ka(for: input), ke: ke, t: tau)
        case .zeroOrder:
            return PK.zeroOrder(dose: d, duration: input.durationMin ?? 420, ke: ke, t: tau)
        }
    }
}

enum PK {
    static func firstOrder(dose: Double, ka: Double, ke: Double, t: Double) -> Double {
        if abs(ka - ke) < 1e-9 {
            return dose * ke * t * exp(-ke * t)
        }
        return dose * ka / (ka - ke) * (exp(-ke * t) - exp(-ka * t))
    }

    static func zeroOrder(dose: Double, duration: Double, ke: Double, t: Double) -> Double {
        let rate = dose / duration
        if t <= duration {
            return rate / ke * (1 - exp(-ke * t))
        }
        let atEnd = rate / ke * (1 - exp(-ke * duration))
        return atEnd * exp(-ke * (t - duration))
    }

    static func tmax(ka: Double, ke: Double) -> Double {
        abs(ka - ke) < 1e-12 ? 1 / ke : log(ka / ke) / (ka - ke)
    }

    static func absorptionRate(tmax: Double, ke: Double) -> Double {
        let target = max(tmax, 1)
        let pivot = 1 / ke
        if abs(target - pivot) < 1e-6 { return ke }
        var lo: Double
        var hi: Double
        if target < pivot {
            lo = ke * (1 + 1e-9)
            hi = ke * 1e5
        } else {
            lo = ke * 1e-5
            hi = ke * (1 - 1e-9)
        }
        for _ in 0..<200 {
            let mid = (lo + hi) / 2
            let tm = Self.tmax(ka: mid, ke: ke)
            if target < pivot {
                if tm > target { lo = mid } else { hi = mid }
            } else {
                if tm > target { lo = mid } else { hi = mid }
            }
        }
        return (lo + hi) / 2
    }
}
