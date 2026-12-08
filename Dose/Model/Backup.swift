import CommonCrypto
import CryptoKit
import Foundation
import SwiftData

struct BackupFile: Codable, Equatable {
    struct Dose: Codable, Equatable {
        var id: UUID
        var substance: String
        var product: String?
        var releaseCode: String?
        var amount: Double
        var unit: String
        var route: String
        var takenAt: Date
        var meal: Int
        var note: String
        var routineID: UUID?
        var cartID: UUID?
        var puffs: Double?
    }

    struct CartItem: Codable, Equatable {
        var id: UUID
        var name: String
        var sizeGrams: Double
        var thcPercent: Double
        var oil: String
        var mgPerPuff: Double
        var calibrated: Bool
        var measuredMgPerPuff: Double?
        var createdAt: Date
        var lastUsedAt: Date
        var finishedAt: Date?
    }

    struct PresetItem: Codable, Equatable {
        var title: String
        var substance: String
        var product: String?
        var releaseCode: String?
        var amount: Double
        var unit: String
        var route: String
        var meal: Int
        var order: Int
    }

    struct RoutineItem: Codable, Equatable {
        var id: UUID
        var title: String
        var substance: String
        var product: String?
        var releaseCode: String?
        var amount: Double
        var unit: String
        var route: String
        var timesMinutes: [Int]
        var weekdays: [Int]
        var enabled: Bool
        var remind: Bool
        var stock: Double
        var unitStrength: Double
        var lowStockDays: Double
        var refillReminder: Bool
    }

    struct CustomItem: Codable, Equatable {
        var name: String
        var category: String
        var unit: String
        var halfLifeMin: Double
        var tmaxMin: Double
        var onsetMin: Double
        var totalMin: Double
        var commonDose: Double
        var interactionClass: String
        var notes: String
    }

    var app = "Dose"
    var version = 1
    var exportedAt: Date
    var doses: [Dose]
    var presets: [PresetItem]
    var routines: [RoutineItem]
    var customSubstances: [CustomItem]
    var carts: [CartItem]?
    var personal: Personal?
}

struct EncryptedBackup: Codable {
    var app = "Dose"
    var format = "aes-256-gcm+pbkdf2-sha256"
    var iterations: Int
    var salt: Data
    var sealed: Data
}

enum BackupError: LocalizedError {
    case wrongPassword
    case notABackup

    var errorDescription: String? {
        switch self {
        case .wrongPassword: "Wrong password, or the file is damaged."
        case .notABackup: "This file is not a Dose backup."
        }
    }
}

enum Backup {
    static let iterations = 210_000

    static func snapshot(context: ModelContext, personal: Personal? = nil) throws -> BackupFile {
        let doses = try context.fetch(FetchDescriptor<DoseEntry>(sortBy: [SortDescriptor(\.takenAt)]))
        let presets = try context.fetch(FetchDescriptor<Preset>(sortBy: [SortDescriptor(\.order)]))
        let routines = try context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))
        let customs = try context.fetch(FetchDescriptor<CustomSubstance>(sortBy: [SortDescriptor(\.name)]))
        let carts = try context.fetch(FetchDescriptor<VapeCart>(sortBy: [SortDescriptor(\.createdAt)]))
        return BackupFile(
            exportedAt: Date(),
            doses: doses.map { .init(id: $0.id, substance: $0.substance, product: $0.product, releaseCode: $0.releaseCode, amount: $0.amount, unit: $0.unit, route: $0.route, takenAt: $0.takenAt, meal: $0.mealRaw, note: $0.note, routineID: $0.routineID, cartID: $0.cartID, puffs: $0.cartID == nil ? nil : $0.puffs) },
            presets: presets.map { .init(title: $0.title, substance: $0.substance, product: $0.product, releaseCode: $0.releaseCode, amount: $0.amount, unit: $0.unit, route: $0.route, meal: $0.mealRaw, order: $0.order) },
            routines: routines.map { .init(id: $0.id, title: $0.title, substance: $0.substance, product: $0.product, releaseCode: $0.releaseCode, amount: $0.amount, unit: $0.unit, route: $0.route, timesMinutes: $0.timesMinutes, weekdays: $0.weekdays, enabled: $0.enabled, remind: $0.remind, stock: $0.stock, unitStrength: $0.unitStrength, lowStockDays: $0.lowStockDays, refillReminder: $0.refillReminder) },
            customSubstances: customs.map { .init(name: $0.name, category: $0.category, unit: $0.unit, halfLifeMin: $0.halfLifeMin, tmaxMin: $0.tmaxMin, onsetMin: $0.onsetMin, totalMin: $0.totalMin, commonDose: $0.commonDose, interactionClass: $0.interactionClass, notes: $0.notes) },
            carts: carts.map { .init(id: $0.id, name: $0.name, sizeGrams: $0.sizeGrams, thcPercent: $0.thcPercent, oil: $0.oilRaw, mgPerPuff: $0.mgPerPuff, calibrated: $0.calibrated, measuredMgPerPuff: $0.measuredMgPerPuff, createdAt: $0.createdAt, lastUsedAt: $0.lastUsedAt, finishedAt: $0.finishedAt) },
            personal: personal
        )
    }

    static func restore(_ file: BackupFile, into context: ModelContext) throws {
        try context.delete(model: DoseEntry.self)
        try context.delete(model: Preset.self)
        try context.delete(model: Routine.self)
        try context.delete(model: CustomSubstance.self)
        try context.delete(model: VapeCart.self)
        for d in file.doses {
            context.insert(DoseEntry(id: d.id, substance: d.substance, product: d.product, releaseCode: d.releaseCode, amount: d.amount, unit: d.unit, route: d.route, takenAt: d.takenAt, meal: Meal(rawValue: d.meal) ?? .empty, note: d.note, routineID: d.routineID, cartID: d.cartID, puffs: d.puffs ?? 0))
        }
        for c in file.carts ?? [] {
            let cart = VapeCart(name: c.name, sizeGrams: c.sizeGrams, thcPercent: c.thcPercent, oil: OilType(rawValue: c.oil) ?? .distillate, mgPerPuff: c.mgPerPuff, calibrated: c.calibrated)
            cart.id = c.id
            cart.measuredMgPerPuff = c.measuredMgPerPuff
            cart.createdAt = c.createdAt
            cart.lastUsedAt = c.lastUsedAt
            cart.finishedAt = c.finishedAt
            context.insert(cart)
        }
        for p in file.presets {
            context.insert(Preset(title: p.title, substance: p.substance, product: p.product, releaseCode: p.releaseCode, amount: p.amount, unit: p.unit, route: p.route, meal: Meal(rawValue: p.meal) ?? .empty, order: p.order))
        }
        for r in file.routines {
            let routine = Routine(title: r.title, substance: r.substance, product: r.product, releaseCode: r.releaseCode, amount: r.amount, unit: r.unit, route: r.route, timesMinutes: r.timesMinutes, stock: r.stock, unitStrength: r.unitStrength, lowStockDays: r.lowStockDays)
            routine.id = r.id
            routine.weekdays = r.weekdays
            routine.enabled = r.enabled
            routine.remind = r.remind
            routine.refillReminder = r.refillReminder
            context.insert(routine)
        }
        for c in file.customSubstances {
            context.insert(CustomSubstance(name: c.name, category: c.category, unit: c.unit, halfLifeMin: c.halfLifeMin, tmaxMin: c.tmaxMin, onsetMin: c.onsetMin, totalMin: c.totalMin, commonDose: c.commonDose, interactionClass: c.interactionClass, notes: c.notes))
        }
        try context.save()
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func encode(_ file: BackupFile) throws -> Data {
        try encoder().encode(file)
    }

    static func decode(_ data: Data, password: String?) throws -> BackupFile {
        if let sealed = try? decoder().decode(EncryptedBackup.self, from: data), sealed.app == "Dose" {
            guard let password else { throw BackupError.wrongPassword }
            return try decrypt(sealed, password: password)
        }
        guard let file = try? decoder().decode(BackupFile.self, from: data) else { throw BackupError.notABackup }
        return file
    }

    static func isEncrypted(_ data: Data) -> Bool {
        (try? decoder().decode(EncryptedBackup.self, from: data)) != nil
    }

    static func encrypt(_ file: BackupFile, password: String) throws -> Data {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        let key = deriveKey(password: password, salt: salt, iterations: iterations)
        let box = try AES.GCM.seal(try encode(file), using: key)
        return try encoder().encode(EncryptedBackup(iterations: iterations, salt: salt, sealed: box.combined!))
    }

    static func decrypt(_ sealed: EncryptedBackup, password: String) throws -> BackupFile {
        let key = deriveKey(password: password, salt: sealed.salt, iterations: sealed.iterations)
        guard let box = try? AES.GCM.SealedBox(combined: sealed.sealed), let plain = try? AES.GCM.open(box, using: key) else {
            throw BackupError.wrongPassword
        }
        return try decoder().decode(BackupFile.self, from: plain)
    }

    static func deriveKey(password: String, salt: Data, iterations: Int) -> SymmetricKey {
        let pw = Array(password.utf8)
        var out = [UInt8](repeating: 0, count: 32)
        salt.withUnsafeBytes { saltPtr in
            _ = CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                pw.map { Int8(bitPattern: $0) }, pw.count,
                saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations),
                &out, out.count
            )
        }
        return SymmetricKey(data: out)
    }
}
