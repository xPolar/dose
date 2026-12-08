import Foundation
import SwiftData

@Model
final class DoseEntry {
    var id: UUID = UUID()
    var substance: String = ""
    var product: String?
    var releaseCode: String?
    var amount: Double = 0
    var unit: String = "mg"
    var route: String = "oral"
    var takenAt: Date = Date()
    var mealRaw: Int = 0
    var note: String = ""
    var createdAt: Date = Date()
    var routineID: UUID?
    var cartID: UUID?
    var puffs: Double = 0

    init(id: UUID = UUID(), substance: String, product: String?, releaseCode: String?, amount: Double, unit: String, route: String, takenAt: Date, meal: Meal, note: String = "", routineID: UUID? = nil, cartID: UUID? = nil, puffs: Double = 0) {
        self.id = id
        self.substance = substance
        self.product = product
        self.releaseCode = releaseCode
        self.amount = amount
        self.unit = unit
        self.route = route
        self.takenAt = takenAt
        mealRaw = meal.rawValue
        self.note = note
        createdAt = Date()
        self.routineID = routineID
        self.cartID = cartID
        self.puffs = puffs
    }

    var meal: Meal {
        get { Meal(rawValue: mealRaw) ?? .empty }
        set { mealRaw = newValue.rawValue }
    }

    var isPenHit: Bool { cartID != nil }
    var title: String { isPenHit ? "Weed pen" : product ?? substance }

    var input: DoseInput {
        DoseInput(substance: substance, product: product, amount: amount, route: route, takenAt: takenAt, meal: meal, cartID: cartID)
    }
}

@Model
final class VapeCart {
    var id: UUID = UUID()
    var name: String = "My pen"
    var sizeGrams: Double = 1
    var thcPercent: Double = 85
    var oilRaw: String = OilType.distillate.rawValue
    var mgPerPuff: Double = 4
    var calibrated: Bool = false
    var measuredMgPerPuff: Double?
    var createdAt: Date = Date()
    var lastUsedAt: Date = Date()
    var finishedAt: Date?

    init(name: String, sizeGrams: Double = Vape.defaultSizeGrams, thcPercent: Double = Vape.defaultTHCPercent, oil: OilType = .distillate, mgPerPuff: Double, calibrated: Bool = false) {
        self.name = name
        self.sizeGrams = sizeGrams
        self.thcPercent = thcPercent
        oilRaw = oil.rawValue
        self.mgPerPuff = mgPerPuff
        self.calibrated = calibrated
        createdAt = Date()
        lastUsedAt = Date()
    }

    var oil: OilType {
        get { OilType(rawValue: oilRaw) ?? .distillate }
        set { oilRaw = newValue.rawValue }
    }

    var isActive: Bool { finishedAt == nil }
    var totalTHCMg: Double { Vape.totalTHCMg(sizeGrams: sizeGrams, thcPercent: thcPercent) }
    var expectedPuffs: Double { mgPerPuff > 0 ? totalTHCMg / mgPerPuff : 0 }
    var subtitle: String { "\(Fmt.amount(sizeGrams)) g · \(Fmt.amount(thcPercent))% THC · \(oil.label)" }
}

@Model
final class Preset {
    var id: UUID = UUID()
    var title: String = ""
    var substance: String = ""
    var product: String?
    var releaseCode: String?
    var amount: Double = 0
    var unit: String = "mg"
    var route: String = "oral"
    var mealRaw: Int = 0
    var order: Int = 0

    init(title: String, substance: String, product: String?, releaseCode: String?, amount: Double, unit: String = "mg", route: String = "oral", meal: Meal = .empty, order: Int) {
        self.title = title
        self.substance = substance
        self.product = product
        self.releaseCode = releaseCode
        self.amount = amount
        self.unit = unit
        self.route = route
        mealRaw = meal.rawValue
        self.order = order
    }

    var meal: Meal { Meal(rawValue: mealRaw) ?? .empty }
}

@Model
final class Routine {
    var id: UUID = UUID()
    var title: String = ""
    var substance: String = ""
    var product: String?
    var releaseCode: String?
    var amount: Double = 0
    var unit: String = "mg"
    var route: String = "oral"
    var timesMinutes: [Int] = []
    var weekdays: [Int] = [1, 2, 3, 4, 5, 6, 7]
    var enabled: Bool = true
    var remind: Bool = true
    var stock: Double = 0
    var unitStrength: Double = 0
    var lowStockDays: Double = 5
    var refillReminder: Bool = true
    var createdAt: Date = Date()

    init(title: String, substance: String, product: String?, releaseCode: String?, amount: Double, unit: String = "mg", route: String = "oral", timesMinutes: [Int], stock: Double, unitStrength: Double, lowStockDays: Double = 5) {
        self.title = title
        self.substance = substance
        self.product = product
        self.releaseCode = releaseCode
        self.amount = amount
        self.unit = unit
        self.route = route
        self.timesMinutes = timesMinutes
        self.stock = stock
        self.unitStrength = unitStrength
        self.lowStockDays = lowStockDays
        createdAt = Date()
    }

    var unitsPerDose: Double { unitStrength > 0 ? amount / unitStrength : 1 }
    var unitsPerDay: Double { Double(max(timesMinutes.count, 1)) * unitsPerDose * Double(max(weekdays.count, 1)) / 7 }
    var daysLeft: Double { unitsPerDay > 0 ? stock / unitsPerDay : 0 }
    var isLow: Bool { daysLeft <= lowStockDays }

    func matches(_ entry: DoseEntry) -> Bool {
        if let routineID = entry.routineID { return routineID == id }
        return entry.substance == substance && entry.product == product
    }
}

@Model
final class CustomSubstance {
    var id: UUID = UUID()
    var name: String = ""
    var category: String = "Custom"
    var unit: String = "mg"
    var halfLifeMin: Double = 240
    var tmaxMin: Double = 60
    var onsetMin: Double = 30
    var totalMin: Double = 360
    var commonDose: Double = 0
    var interactionClass: String = ""
    var notes: String = ""

    init(name: String, category: String = "Custom", unit: String = "mg", halfLifeMin: Double, tmaxMin: Double, onsetMin: Double, totalMin: Double, commonDose: Double, interactionClass: String = "", notes: String = "") {
        self.name = name
        self.category = category
        self.unit = unit
        self.halfLifeMin = halfLifeMin
        self.tmaxMin = tmaxMin
        self.onsetMin = onsetMin
        self.totalMin = totalMin
        self.commonDose = commonDose
        self.interactionClass = interactionClass
        self.notes = notes
    }

    var substance: Substance {
        let common = commonDose > 0 ? commonDose : nil
        let tiers: [Double?]? = common.map { [nil, nil, nil, $0, $0, nil, nil, nil] }
        let route = RouteData(route: "oral", unit: unit, tiers: tiers, doseSource: "custom", phases: ["onset": [onsetMin, onsetMin], "total": [totalMin, totalMin]], phaseSource: "custom")
        return Substance(name: name, category: category, halfLifeMin: halfLifeMin, tmaxMin: tmaxMin, routes: [route], interactionClasses: interactionClass.isEmpty ? [] : [interactionClass], mechanism: notes.isEmpty ? nil : notes)
    }
}

enum DoseSchema {
    static let models: [any PersistentModel.Type] = [DoseEntry.self, Preset.self, Routine.self, CustomSubstance.self, VapeCart.self]
}
