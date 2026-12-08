import Foundation

enum Meal: Int, Codable, CaseIterable, Identifiable {
    case empty = 0
    case light = 1
    case full = 2

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .empty: "Empty"
        case .light: "Light"
        case .full: "Full"
        }
    }

    func delay(full: Double) -> Double {
        switch self {
        case .empty: 0
        case .light: full / 2
        case .full: full
        }
    }
}

enum DosePhase: String, Codable {
    case scheduled, onset, comeup, peak, wearingOff, lingering, clear

    var label: String {
        switch self {
        case .scheduled: "Scheduled"
        case .onset: "Onset"
        case .comeup: "Coming up"
        case .peak: "Peak"
        case .wearingOff: "Wearing off"
        case .lingering: "Winding down"
        case .clear: "Clear"
        }
    }
}

struct DoseInput: Hashable {
    var substance: String
    var product: String?
    var amount: Double
    var route: String
    var takenAt: Date
    var meal: Meal
    var cartID: UUID? = nil
}

struct EffectShape: Hashable {
    var step: Double
    var values: [Double]
    var peakMin: Double
    var peakStartMin: Double
    var wearOffMin: Double

    func value(at m: Double) -> Double {
        guard m > 0, !values.isEmpty else { return 0 }
        let x = m / step
        let i = Int(x)
        guard i + 1 < values.count else { return 0 }
        let f = x - Double(i)
        return values[i] * (1 - f) + values[i + 1] * f
    }

    static func build(envelope: EffectEnvelope, profile: ReleaseProfile, mealDelay: Double) -> EffectShape {
        let step = 2.0
        let end = mealDelay + envelope.total
        let count = Int((end / step).rounded(.up)) + 2
        let usePlasma = envelope.course == nil && !profile.approximate
        let plasma = (0..<count).map { profile.amount(dose: 1, minutes: Double($0) * step, extraLag: mealDelay) }
        let cmax = max(plasma.max() ?? 1, 1e-9)
        var raw = (0..<count).map { i -> Double in
            let t = Double(i) * step
            let env = t >= end ? 0 : envelope.intensity(minutes: t - mealDelay)
            return usePlasma ? env * plasma[i] / cmax : env
        }
        let top = max(raw.max() ?? 1, 1e-9)
        raw = raw.map { $0 / top }
        let peakIndex = raw.firstIndex(of: raw.max() ?? 0) ?? 0
        let firstHigh = raw.firstIndex { $0 >= 0.85 } ?? peakIndex
        let lastHigh = raw.lastIndex { $0 >= 0.85 } ?? peakIndex
        return EffectShape(step: step, values: raw, peakMin: Double(peakIndex) * step, peakStartMin: Double(firstHigh) * step, wearOffMin: Double(lastHigh) * step)
    }
}

struct DoseCurve: Hashable, Identifiable {
    let id: UUID
    let title: String
    let code: String
    let substance: Substance
    let product: Product?
    let amount: Double
    let unit: String
    let takenAt: Date
    let meal: Meal
    let mealDelay: Double
    let profile: ReleaseProfile
    let envelope: EffectEnvelope
    let effectScale: Double
    let shape: EffectShape
    var bioavailability: Double = 1
    var cartID: UUID? = nil
    var peakMinute = 0.0
    var peakAmount = 0.0
    var clearMinute = 0.0

    var systemicDose: Double { amount * bioavailability }
    var isPenHit: Bool { cartID != nil }

    func minutes(_ date: Date) -> Double { date.timeIntervalSince(takenAt) / 60 }
    func date(_ minutes: Double) -> Date { takenAt.addingTimeInterval(minutes * 60) }

    func amount(at date: Date) -> Double {
        profile.amount(dose: systemicDose, minutes: minutes(date), extraLag: mealDelay)
    }

    func component(_ i: Int, at date: Date) -> Double {
        profile.component(at: i, dose: systemicDose, minutes: minutes(date), extraLag: mealDelay)
    }

    func effect(at date: Date) -> Double {
        shape.value(at: minutes(date)) * effectScale
    }

    var onsetAt: Date { date(mealDelay + envelope.onset) }
    var peakAt: Date { date(shape.peakMin) }
    var peakStartAt: Date { date(min(max(shape.peakStartMin, mealDelay + envelope.onset), shape.peakMin)) }
    var wearOffAt: Date { date(max(shape.wearOffMin, shape.peakMin)) }
    var effectEndAt: Date { date(mealDelay + envelope.total) }

    var delayedReleaseAt: [Date] {
        profile.inputs.filter { $0.lagMin > 0 && $0.kind == .firstOrder }.map { date($0.lagMin + mealDelay) }
    }

    var plasmaPeak: (date: Date, amount: Double) { (date(peakMinute), peakAmount) }

    mutating func cacheKinetics() {
        let horizon = max(envelope.total + mealDelay, 24 * 60)
        var best = (minute: 0.0, amount: 0.0)
        var t = 0.0
        while t <= horizon {
            let a = profile.amount(dose: systemicDose, minutes: t, extraLag: mealDelay)
            if a > best.amount { best = (t, a) }
            t += 2
        }
        peakMinute = best.minute
        peakAmount = best.amount
        let floor = best.amount * 0.05
        t = best.minute
        while t < 7 * 24 * 60, profile.amount(dose: systemicDose, minutes: t, extraLag: mealDelay) >= floor {
            t += 10
        }
        clearMinute = t
    }

    func plasmaPeaks(step: Double = 2, horizon: Double = 24 * 60) -> [Double] {
        var peaks: [Double] = []
        var prev2 = 0.0
        var prev = profile.amount(dose: systemicDose, minutes: 0, extraLag: mealDelay)
        var t = step
        while t <= horizon {
            let a = profile.amount(dose: systemicDose, minutes: t, extraLag: mealDelay)
            if prev > prev2 && prev >= a && prev > 1e-6 { peaks.append(t - step) }
            prev2 = prev
            prev = a
            t += step
        }
        return peaks
    }

    var clearAt: Date { date(clearMinute) }

    func phase(at now: Date) -> DosePhase {
        if now < takenAt { return .scheduled }
        if now < onsetAt { return .onset }
        if now < peakStartAt { return .comeup }
        if now < wearOffAt { return .peak }
        if now < effectEndAt { return .wearingOff }
        if amount(at: now) > plasmaPeak.amount * 0.25 { return .lingering }
        return .clear
    }

    func nextPhaseChange(after now: Date) -> Date? {
        switch phase(at: now) {
        case .scheduled: return takenAt
        case .onset: return onsetAt
        case .comeup: return peakStartAt
        case .peak: return wearOffAt
        case .wearingOff: return effectEndAt
        case .lingering:
            let floor = plasmaPeak.amount * 0.25
            let limit = takenAt.addingTimeInterval(7 * 24 * 3600)
            guard let coarse = sequence(first: now.addingTimeInterval(600), next: { $0.addingTimeInterval(600) })
                .prefix(while: { $0 < limit })
                .first(where: { amount(at: $0) <= floor }) else { return limit }
            var lo = max(coarse.addingTimeInterval(-600), now)
            var hi = coarse
            while hi.timeIntervalSince(lo) > 1 {
                let mid = lo.addingTimeInterval(hi.timeIntervalSince(lo) / 2)
                if amount(at: mid) > floor { lo = mid } else { hi = mid }
            }
            return hi
        case .clear: return nil
        }
    }

    func isActive(at now: Date) -> Bool {
        let p = phase(at: now)
        return p != .clear && p != .scheduled
    }

    var componentCount: Int { profile.inputs.count }
}

enum CurveFactory {
    static let cannabinoids: Set<String> = ["THC", "Cannabis"]

    static func inhaledCannabinoid(_ substance: String, route: String) -> Bool {
        cannabinoids.contains(substance) && route == Vape.route
    }

    static func profile(substance: Substance, product: Product?, envelope: EffectEnvelope, route: String = "oral", personal: Personal = .standard) -> ReleaseProfile {
        if substance.name == "Alcohol" {
            let input = ReleaseInput(fraction: 1, kind: .firstOrder, absorptionHalfLifeMin: Alcohol.absorptionHalfLifeMin)
            return ReleaseProfile(inputs: [input], halfLifeMin: 60, defaultTmaxMin: substance.tmaxMin ?? 45, approximate: true, eliminationPerMin: Alcohol.eliminationPerMin(personal.body))
        }
        if inhaledCannabinoid(substance.name, route: route) {
            return ReleaseProfile(inputs: [ReleaseInput(fraction: 1, kind: .firstOrder, tmaxMin: Vape.plasmaTmaxMin)], halfLifeMin: Vape.activeHalfLifeMin, defaultTmaxMin: Vape.plasmaTmaxMin, approximate: false)
        }
        let hl = personal.halfLife(for: substance.name) ?? substance.halfLifeMin
        let halfLife = hl ?? max(envelope.total / 2.5, 60)
        let fallbackTmax = substance.tmaxMin ?? max(envelope.peakStart, 30)
        if let product, let inputs = product.inputs, !inputs.isEmpty {
            return ReleaseProfile(inputs: inputs, halfLifeMin: halfLife, defaultTmaxMin: fallbackTmax, approximate: hl == nil)
        }
        if let product, product.isExtended {
            let tmax = max(envelope.peakStart, fallbackTmax)
            return ReleaseProfile(inputs: [ReleaseInput(fraction: 1, kind: .firstOrder, tmaxMin: tmax)], halfLifeMin: halfLife, defaultTmaxMin: tmax, approximate: true)
        }
        return ReleaseProfile(inputs: [ReleaseInput(fraction: 1, kind: .firstOrder)], halfLifeMin: halfLife, defaultTmaxMin: fallbackTmax, approximate: hl == nil || substance.tmaxMin == nil)
    }

    static func envelope(substance: Substance, product: Product?, route: String) -> EffectEnvelope {
        let routeData = substance.route(route) ?? substance.primaryRoute
        let fallbackTotal = substance.halfLifeMin.map { min(max($0 * 1.2, 120), 16 * 60) } ?? 360
        if let product, let dur = product.duration {
            var env = EffectEnvelope.from(phases: dur, fallbackTotal: fallbackTotal)
            env.course = product.effectCourse
            return env
        }
        if let product, product.isExtended, let phases = routeData?.phases {
            var env = EffectEnvelope.from(phases: phases, fallbackTotal: fallbackTotal)
            env.peak *= 1.6
            env.offset *= 1.3
            env.approximate = true
            return env
        }
        return EffectEnvelope.from(phases: routeData?.phases, fallbackTotal: fallbackTotal)
    }

    static func curve(id: UUID = UUID(), input: DoseInput, catalog: Catalog, personal: Personal = .standard) -> DoseCurve? {
        guard let substance = catalog.substance(named: input.substance) else { return nil }
        let product = input.product.flatMap { catalog.product(named: $0) }
        let envelope = envelope(substance: substance, product: product, route: input.route)
        let profile = profile(substance: substance, product: product, envelope: envelope, route: input.route, personal: personal)
        let inhaled = inhaledCannabinoid(substance.name, route: input.route)
        let oral = input.route == "oral"
        let delay = oral ? input.meal.delay(full: catalog.foodDelay(substance: substance.name, product: product?.name)) : 0
        let common = substance.route(input.route)?.commonMid ?? substance.primaryRoute?.commonMid
        let reference = personal.tierScale(for: substance.name)
        let scale = common.map { min(max(input.amount / ($0 * reference), 0.15), 2.5) } ?? 1
        var curve = DoseCurve(
            id: id,
            title: input.cartID != nil ? "Weed pen" : product?.name ?? substance.title,
            code: input.cartID != nil ? Vape.code : product?.code ?? "",
            substance: substance,
            product: product,
            amount: input.amount,
            unit: substance.route(input.route)?.unit ?? substance.unit,
            takenAt: input.takenAt,
            meal: input.meal,
            mealDelay: delay,
            profile: profile,
            envelope: envelope,
            effectScale: scale,
            shape: EffectShape.build(envelope: envelope, profile: profile, mealDelay: delay),
            bioavailability: inhaled ? Vape.bioavailability : 1,
            cartID: input.cartID
        )
        curve.cacheKinetics()
        return curve
    }
}

struct CurvePoint: Hashable, Identifiable {
    let date: Date
    let amount: Double
    let effect: Double
    var id: Date { date }
}

enum Timeline {
    static func sample(_ curves: [DoseCurve], from: Date, to: Date, step: TimeInterval = 300) -> [CurvePoint] {
        var out: [CurvePoint] = []
        var t = from
        while t <= to {
            out.append(CurvePoint(date: t, amount: curves.reduce(0) { $0 + $1.amount(at: t) }, effect: curves.reduce(0) { $0 + $1.effect(at: t) }))
            t = t.addingTimeInterval(step)
        }
        return out
    }
}
