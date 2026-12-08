import Foundation
import SwiftData
import Testing
@testable import Dose

private let catalog = Catalog.shared
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func curve(_ substance: String, _ amount: Double, route: String = "oral", personal: Personal = .standard, cartID: UUID? = nil) -> DoseCurve {
    CurveFactory.curve(input: DoseInput(substance: substance, product: nil, amount: amount, route: route, takenAt: t0, meal: .empty, cartID: cartID), catalog: catalog, personal: personal)!
}

private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

@Suite("Body profile")
struct BodyProfileTests {
    @Test func watsonTotalBodyWaterMatchesPublishedFormula() {
        let male = Alcohol.watsonTotalBodyWater(weightKg: 80, heightCm: 180, sex: .male, age: 40)
        #expect(abs(male - (2.447 - 0.09516 * 40 + 0.1074 * 180 + 0.3362 * 80)) < 1e-9)
        #expect(abs(male - 44.8686) < 0.001)
        let female = Alcohol.watsonTotalBodyWater(weightKg: 60, heightCm: 165, sex: .female, age: 40)
        #expect(abs(female - 30.3375) < 0.001)
        let older = Alcohol.watsonTotalBodyWater(weightKg: 80, heightCm: 180, sex: .male, age: 70)
        #expect(older < male)
    }

    @Test func alcoholUsesWatsonOnlyWithWeightHeightAndSex() {
        let full = BodyProfile(weightKg: 60, heightCm: 165, sex: .female, birthYear: 1990)
        let d = Alcohol.distribution(full)
        #expect(d.method == .watson)
        #expect(abs(d.liters - 30.3375 / Alcohol.bloodWaterFraction) < 0.001)
        let noSex = BodyProfile(weightKg: 60, heightCm: 165)
        #expect(Alcohol.distribution(noSex).method == .widmark)
        #expect(abs(Alcohol.distribution(noSex).liters - 0.615 * 60) < 1e-9)
        let empty = Alcohol.distribution(BodyProfile())
        #expect(empty.method == .widmark)
        #expect(abs(empty.liters - 0.615 * BodyProfile.defaultWeightKg) < 1e-9)
        #expect(abs(Personal.standard.bodyFactor(for: "Alcohol") - 1) < 1e-12)
    }

    @Test func oneStandardDrinkGivesARealisticBAC() {
        let small = BodyProfile(weightKg: 60, heightCm: 165, sex: .female, birthYear: 1990)
        let large = BodyProfile(weightKg: 95, heightCm: 190, sex: .male, birthYear: 1990)
        let bacSmall = Alcohol.bac(grams: 14, body: small)
        let bacLarge = Alcohol.bac(grams: 14, body: large)
        #expect(bacSmall > 0.03 && bacSmall < 0.045)
        #expect(bacLarge > 0.015 && bacLarge < 0.03)
        let perHour = Alcohol.eliminationPerMin(BodyProfile()) * 60
        #expect(perHour > 5 && perHour < 10)
    }

    @Test func alcoholCurveIsZeroOrderAndPersonal() {
        let small = Personal(body: BodyProfile(weightKg: 55, heightCm: 160, sex: .female))
        let large = Personal(body: BodyProfile(weightKg: 100, heightCm: 190, sex: .male, birthYear: 1990))
        let a = curve("Alcohol", 28, personal: small)
        let b = curve("Alcohol", 28, personal: large)
        #expect(a.profile.eliminationPerMin! < b.profile.eliminationPerMin!)
        #expect(a.clearAt > b.clearAt)
        #expect(a.effectScale > b.effectScale)
        #expect(a.amount(at: at(30)) > 0)
        #expect(a.amount(at: at(12 * 60)) == 0)
        let drop1 = a.amount(at: at(120)) - a.amount(at: at(150))
        let drop2 = a.amount(at: at(150)) - a.amount(at: at(180))
        #expect(abs(drop1 - drop2) < 0.05)
    }

    @Test func stackedDrinksAccumulateInTheCombinedModel() {
        let body = BodyProfile(weightKg: 75, heightCm: 178, sex: .male, birthYear: 1995)
        let one = Alcohol.bodyGrams(doses: [(14, t0)], at: at(60), body: body)
        let two = Alcohol.bodyGrams(doses: [(14, t0), (14, at(20))], at: at(60), body: body)
        #expect(one > 0)
        #expect(two > one + 10)
        #expect(Alcohol.bodyGrams(doses: [(14, t0)], at: at(8 * 60), body: body) == 0)
    }

    @Test func caffeineMetabolismSetsHalfLife() {
        for m in CaffeineMetabolism.allCases {
            let c = curve("Caffeine", 200, personal: Personal(caffeine: m))
            #expect(c.profile.halfLifeMin == m.halfLifeMin)
        }
        #expect(CaffeineMetabolism.slow.halfLifeMin == 420 && CaffeineMetabolism.fast.halfLifeMin == 210)
        #expect(curve("Caffeine", 200).profile.halfLifeMin == catalog.substance(named: "Caffeine")!.halfLifeMin)
        let slow = curve("Caffeine", 200, personal: Personal(caffeine: .slow))
        let fast = curve("Caffeine", 200, personal: Personal(caffeine: .fast))
        #expect(slow.amount(at: at(10 * 60)) > 2 * fast.amount(at: at(10 * 60)))
    }

    @Test func caffeineThresholdsScaleWithWeight() {
        let light = Personal(body: BodyProfile(weightKg: 50))
        let heavy = Personal(body: BodyProfile(weightKg: 100))
        #expect(abs(light.bodyFactor(for: "Caffeine") - 50.0 / 75) < 1e-12)
        let tiers = catalog.substance(named: "Caffeine")!.route("oral")!.tiers
        #expect(abs(light.scaled(tiers: tiers, for: "Caffeine")![3]! - 50) < 1e-9)
        #expect(abs(heavy.scaled(tiers: tiers, for: "Caffeine")![3]! - 100) < 1e-9)
        #expect(curve("Caffeine", 200, personal: light).effectScale > curve("Caffeine", 200, personal: heavy).effectScale)
        #expect(curve("Amphetamine", 10, personal: light).effectScale == curve("Amphetamine", 10).effectScale)
    }

    @Test func toleranceScalesEffectZonesPerSubstance() {
        let p = Personal(tolerances: ["THC": .high, "Nicotine": .low])
        #expect(p.tolerance(for: "Cannabis") == .high)
        #expect(p.tolerance(for: "Caffeine") == .normal)
        let tiers = catalog.substance(named: "THC")!.route("inhalation")!.tiers
        let scaled = p.scaled(tiers: tiers, for: "THC")!
        #expect(scaled[3]! == tiers![3]! * 1.6)
        let base = curve("THC", 4, route: "inhalation")
        let tolerant = curve("THC", 4, route: "inhalation", personal: p)
        #expect(tolerant.effectScale < base.effectScale)
        #expect(curve("Nicotine", 2, route: "inhalation", personal: p).effectScale > curve("Nicotine", 2, route: "inhalation").effectScale)
        #expect(tolerant.amount(at: at(10)) == base.amount(at: at(10)))
    }

    @Test func standardProfileLeavesExistingCurvesUnchanged() {
        let input = DoseInput(substance: "Amphetamine", product: "Adderall XR", amount: 20, route: "oral", takenAt: t0, meal: .light)
        let a = CurveFactory.curve(input: input, catalog: catalog)!
        let b = CurveFactory.curve(input: input, catalog: catalog, personal: Personal(body: BodyProfile(weightKg: 60, heightCm: 160, sex: .female), caffeine: .slow))!
        for m in stride(from: 0.0, through: 900, by: 45) {
            #expect(a.amount(at: at(m)) == b.amount(at: at(m)))
            #expect(a.effect(at: at(m)) == b.effect(at: at(m)))
        }
    }

    @Test func personalRoundTripsThroughDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "dose.tests.\(UUID())"))
        let p = Personal(body: BodyProfile(weightKg: 68, heightCm: 178, sex: .male, birthYear: 1998), tolerances: ["THC": .high], caffeine: .fast, penOilMgPerPuff: 4.2, usUnits: true)
        p.save(defaults)
        #expect(Personal.load(defaults) == p)
        #expect(Personal.load(UserDefaults(suiteName: "dose.tests.empty.\(UUID())")!) == .standard)
    }
}
