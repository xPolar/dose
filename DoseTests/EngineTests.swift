import Foundation
import SwiftData
import Testing
@testable import Dose

private let catalog = Catalog.shared
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func curve(_ substance: String, _ product: String?, _ mg: Double, meal: Meal = .empty) -> DoseCurve {
    CurveFactory.curve(input: DoseInput(substance: substance, product: product, amount: mg, route: "oral", takenAt: t0, meal: meal), catalog: catalog)!
}

@Suite("Catalog")
struct CatalogTests {
    @Test func loadsFullPiruCatalog() {
        #expect(catalog.substances.count >= 1_650)
        #expect(catalog.meta.license.hasPrefix("GPL-3.0"))
        #expect(catalog.meta.source == "https://github.com/kageroumado/piru")
    }

    @Test func adderallSearchSurfacesFamilyWithIRAndXR() {
        let hits = catalog.search("Adderall")
        guard case .family(let family) = hits.first else {
            Issue.record("first hit is not a family: \(String(describing: hits.first))")
            return
        }
        #expect(family.name == "Adderall")
        #expect(family.forms.map(\.code) == ["IR", "XR"])
        #expect(catalog.product(named: "Adderall")?.strengths == [5, 7.5, 10, 12.5, 15, 20, 30])
        #expect(catalog.product(named: "Adderall XR")?.strengths == [5, 10, 15, 20, 25, 30])
    }

    @Test func queryWithFormSuffixPreselectsForm() {
        let family = catalog.family(named: "Adderall")!
        #expect(catalog.preferredForm(in: family, query: "adderall xr")?.code == "XR")
        #expect(catalog.preferredForm(in: family, query: "Adderall IR")?.code == "IR")
    }

    @Test func everyFamilyFormResolvesToAProduct() {
        for family in catalog.families {
            for form in family.forms {
                #expect(catalog.product(named: form.product) != nil, "\(family.name) \(form.code)")
            }
        }
    }
}

@Suite("Pharmacokinetics")
struct PKTests {
    @Test func absorptionRateHitsRequestedTmax() {
        let ke = Foundation.log(2.0) / 600
        for tmax in [60.0, 180, 480, 900] {
            let ka = PK.absorptionRate(tmax: tmax, ke: ke)
            #expect(abs(PK.tmax(ka: ka, ke: ke) - tmax) < 0.5)
        }
    }

    @Test func adderallIRHasOnePeakNearThreeHours() {
        let ir = curve("Amphetamine", "Adderall", 10)
        let peaks = ir.plasmaPeaks()
        #expect(peaks.count == 1)
        #expect(abs(peaks[0] - 180) <= 4)
        let effectHours = ir.envelope.total / 60
        #expect(effectHours >= 4 && effectHours <= 7)
        #expect(abs(ir.profile.halfLifeMin - 600) < 1)
    }

    @Test func adderallXRIsBiphasicWithSecondRiseAfterFourHours() {
        let xr = curve("Amphetamine", "Adderall XR", 20)
        let peaks = xr.plasmaPeaks()
        #expect(peaks.count == 2)
        #expect(peaks[0] < 240)
        #expect(peaks[1] > 240 + 120)
        let dip = xr.amount(at: t0.addingTimeInterval(240 * 60))
        let later = xr.amount(at: t0.addingTimeInterval(330 * 60))
        #expect(later > dip)
        #expect(xr.componentCount == 2)
        #expect(xr.component(1, at: t0.addingTimeInterval(239 * 60)) == 0)
        #expect(xr.component(1, at: t0.addingTimeInterval(300 * 60)) > 0)
        let effectHours = xr.envelope.total / 60
        #expect(effectHours >= 10 && effectHours <= 12)
    }

    @Test func xrEffectShowsTwoWavesAndPeakMarkerIsTheMaximum() {
        let xr = curve("Amphetamine", "Adderall XR", 20)
        let samples = stride(from: 0.0, through: xr.envelope.total, by: 5).map { xr.effect(at: t0.addingTimeInterval($0 * 60)) }
        let top = max(samples.max()!, xr.effect(at: xr.peakAt))
        #expect(abs(xr.effect(at: xr.peakAt) - top) < top * 0.01)
        #expect(xr.minutes(xr.peakAt) > 240)
        let firstWave = xr.effect(at: t0.addingTimeInterval(180 * 60))
        #expect(firstWave > 0.3 * top && firstWave < 0.8 * top)
        #expect(xr.peakStartAt <= xr.peakAt && xr.peakAt <= xr.wearOffAt && xr.wearOffAt < xr.effectEndAt)
        let afterPeak = stride(from: xr.minutes(xr.peakAt), through: xr.envelope.total, by: 5).map { xr.effect(at: t0.addingTimeInterval($0 * 60)) }
        #expect(afterPeak.allSatisfy { $0 <= top + 1e-9 })
    }

    @Test func irEffectPeaksBeforeFourHours() {
        let ir = curve("Amphetamine", "Adderall", 10)
        #expect(ir.minutes(ir.peakAt) < 240)
        #expect(ir.minutes(ir.peakAt) > ir.envelope.onset)
    }

    @Test func xrOutlastsIRAtEqualDose() {
        let ir = curve("Amphetamine", "Adderall", 20)
        let xr = curve("Amphetamine", "Adderall XR", 20)
        #expect(xr.effectEndAt > ir.effectEndAt.addingTimeInterval(3 * 3600))
        #expect(xr.plasmaPeak.date > ir.plasmaPeak.date.addingTimeInterval(2 * 3600))
        let at8h = t0.addingTimeInterval(8 * 3600)
        #expect(xr.effect(at: at8h) > ir.effect(at: at8h))
    }

    @Test func massBalanceEveryInputIsAbsorbed() {
        for name in ["Adderall XR", "Concerta", "Mydayis", "Ritalin LA", "Focalin XR", "Azstarys", "Jornay PM"] {
            let p = catalog.product(named: name)!
            let total = p.inputs!.reduce(0) { $0 + $1.fraction }
            #expect(abs(total - 1) < 0.01, "\(name) fractions sum to \(total)")
        }
    }

    @Test func concertaOROSIsTwentyTwoPercentIRPlusSevenHourZeroOrder() {
        let c = curve("Methylphenidate", "Concerta", 36)
        let inputs = c.profile.inputs
        #expect(inputs.count == 2)
        #expect(abs(inputs[0].fraction - 0.22) < 1e-9 && inputs[0].kind == .firstOrder)
        #expect(abs(inputs[1].fraction - 0.78) < 1e-9 && inputs[1].kind == .zeroOrder && inputs[1].durationMin == 420)
        let peak = c.minutes(c.plasmaPeak.date)
        #expect(peak > 5 * 60 && peak < 8 * 60)
        let ir = curve("Methylphenidate", "Ritalin", 36)
        #expect(c.minutes(c.plasmaPeak.date) > ir.minutes(ir.plasmaPeak.date) + 180)
        #expect(c.effectEndAt.timeIntervalSince(t0) / 3600 >= 11)
    }

    @Test func fullMealDelaysOnsetAndPeak() {
        let empty = curve("Amphetamine", "Adderall XR", 20, meal: .empty)
        let light = curve("Amphetamine", "Adderall XR", 20, meal: .light)
        let full = curve("Amphetamine", "Adderall XR", 20, meal: .full)
        #expect(full.mealDelay == 150)
        #expect(light.mealDelay == 75)
        #expect(full.onsetAt == empty.onsetAt.addingTimeInterval(150 * 60))
        #expect(full.plasmaPeak.date > empty.plasmaPeak.date)
        let ir = curve("Amphetamine", "Adderall", 10, meal: .full)
        #expect(ir.mealDelay == catalog.food.generic)
    }

    @Test func phasesProgressInOrder() {
        let xr = curve("Amphetamine", "Adderall XR", 20)
        #expect(xr.phase(at: t0.addingTimeInterval(-60)) == .scheduled)
        #expect(xr.phase(at: t0.addingTimeInterval(10 * 60)) == .onset)
        #expect(xr.phase(at: xr.peakAt.addingTimeInterval(60)) == .peak)
        #expect(xr.phase(at: xr.wearOffAt.addingTimeInterval(60)) == .wearingOff)
        #expect(xr.phase(at: t0.addingTimeInterval(72 * 3600)) == .clear)
    }

    @Test func nextPhaseChangeIsTheBoundaryWherePhaseFlips() {
        let xr = curve("Amphetamine", "Adderall XR", 20)
        #expect(xr.nextPhaseChange(after: t0.addingTimeInterval(-60)) == t0)
        #expect(xr.nextPhaseChange(after: t0.addingTimeInterval(60)) == xr.onsetAt)
        #expect(xr.nextPhaseChange(after: xr.onsetAt.addingTimeInterval(1)) == xr.peakStartAt)
        #expect(xr.nextPhaseChange(after: xr.peakAt) == xr.wearOffAt)
        #expect(xr.nextPhaseChange(after: xr.wearOffAt.addingTimeInterval(60)) == xr.effectEndAt)
        #expect(xr.nextPhaseChange(after: t0.addingTimeInterval(72 * 3600)) == nil)
        var t = t0
        while t < t0.addingTimeInterval(48 * 3600) {
            let phase = xr.phase(at: t)
            if let next = xr.nextPhaseChange(after: t) {
                #expect(next > t)
                #expect(xr.phase(at: next.addingTimeInterval(-1)) == phase)
                #expect(xr.phase(at: next) != phase)
            } else {
                #expect(phase == .clear)
            }
            t = t.addingTimeInterval(20 * 60)
        }
    }

    @Test func amountScalesLinearlyWithDose() {
        let a = curve("Amphetamine", "Adderall", 10)
        let b = curve("Amphetamine", "Adderall", 7.5)
        let t = t0.addingTimeInterval(3 * 3600)
        #expect(abs(b.amount(at: t) / a.amount(at: t) - 0.75) < 1e-9)
    }
}

@Suite("Interactions")
struct InteractionTests {
    @Test func adderallWithAlcoholIsCaution() {
        let w = InteractionChecker.check(["Amphetamine", "Alcohol"], catalog: catalog)
        #expect(w.count == 1)
        #expect(w.first?.severity == .caution)
    }

    @Test func amphetamineWithMAOIIsDangerous() {
        let w = InteractionChecker.check("Amphetamine", "Phenelzine", catalog: catalog)
        #expect(w?.severity == .dangerous)
    }

    @Test func opioidWithBenzodiazepineIsDangerous() {
        let w = InteractionChecker.check("Oxycodone", "Alprazolam", catalog: catalog)
        #expect(w?.severity == .dangerous)
    }

    @Test func sameSubstanceDifferentFormsDoesNotWarn() {
        #expect(InteractionChecker.check(["Amphetamine", "Amphetamine"], catalog: catalog).isEmpty)
    }

    @Test func twoStimulantsWarn() {
        let w = InteractionChecker.check("Amphetamine", "Methylphenidate", catalog: catalog)
        #expect(w?.severity == .caution)
    }
}

@Suite("Backup")
@MainActor
struct BackupTests {
    private func container() throws -> ModelContainer {
        try ModelContainer(for: Schema(DoseSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func seed(_ ctx: ModelContext) throws {
        ctx.insert(DoseEntry(substance: "Amphetamine", product: "Adderall XR", releaseCode: "XR", amount: 20, unit: "mg", route: "oral", takenAt: t0, meal: .light, note: "with coffee"))
        ctx.insert(DoseEntry(substance: "Amphetamine", product: "Adderall", releaseCode: "IR", amount: 7.5, unit: "mg", route: "oral", takenAt: t0.addingTimeInterval(5 * 3600), meal: .empty))
        ctx.insert(Preset(title: "Adderall IR", substance: "Amphetamine", product: "Adderall", releaseCode: "IR", amount: 10, order: 0))
        ctx.insert(Routine(title: "Adderall XR", substance: "Amphetamine", product: "Adderall XR", releaseCode: "XR", amount: 20, timesMinutes: [510], stock: 28, unitStrength: 20))
        ctx.insert(CustomSubstance(name: "Theanine", halfLifeMin: 70, tmaxMin: 50, onsetMin: 30, totalMin: 300, commonDose: 200))
        try ctx.save()
    }

    @Test func plainJSONRoundTrip() throws {
        let a = try container()
        try seed(a.mainContext)
        let file = try Backup.snapshot(context: a.mainContext)
        let data = try Backup.encode(file)
        let b = try container()
        try Backup.restore(try Backup.decode(data, password: nil), into: b.mainContext)
        let again = try Backup.snapshot(context: b.mainContext)
        #expect(again.doses == file.doses)
        #expect(again.presets == file.presets)
        #expect(again.routines == file.routines)
        #expect(again.customSubstances == file.customSubstances)
        #expect(file.doses.count == 2)
    }

    @Test func encryptedRoundTripAndWrongPassword() throws {
        let a = try container()
        try seed(a.mainContext)
        let file = try Backup.snapshot(context: a.mainContext)
        let sealed = try Backup.encrypt(file, password: "correct horse")
        #expect(Backup.isEncrypted(sealed))
        #expect(String(data: sealed, encoding: .utf8)?.contains("Adderall") == false)
        let opened = try Backup.decode(sealed, password: "correct horse")
        #expect(opened.doses == file.doses)
        #expect(throws: BackupError.self) { try Backup.decode(sealed, password: "wrong") }
    }
}
