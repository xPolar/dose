import Foundation
#if os(iOS) && canImport(HealthKit)
import HealthKit
#endif

enum HealthSyncError: LocalizedError {
    case unavailable
    case notEntitled
    case nothingShared

    var errorDescription: String? {
        switch self {
        case .unavailable: "Apple Health is not available on this device. Enter your details below."
        case .notEntitled: "This build of Dose is not signed for Apple Health. Enter your details below."
        case .nothingShared: "Apple Health shared nothing. Allow access in Settings → Health → Data Access & Devices → Dose, or enter your details below."
        }
    }
}

enum HealthSync {
    static var isSupported: Bool {
        #if os(iOS) && canImport(HealthKit)
        HKHealthStore.isHealthDataAvailable()
        #else
        false
        #endif
    }

    #if os(iOS) && canImport(HealthKit)
    private static let store = HKHealthStore()

    static func read(into profile: BodyProfile) async throws -> BodyProfile {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthSyncError.unavailable }
        let mass = HKQuantityType(.bodyMass)
        let height = HKQuantityType(.height)
        let types: Set<HKObjectType> = [mass, height, HKCharacteristicType(.biologicalSex), HKCharacteristicType(.dateOfBirth)]
        do {
            try await store.requestAuthorization(toShare: [], read: types)
        } catch {
            if (error as NSError).localizedDescription.localizedCaseInsensitiveContains("entitlement") { throw HealthSyncError.notEntitled }
            throw HealthSyncError.unavailable
        }
        var out = profile
        var found = false
        if let kg = try await latest(mass, unit: .gramUnit(with: .kilo)) {
            out.weightKg = (kg * 10).rounded() / 10
            found = true
        }
        if let cm = try await latest(height, unit: .meterUnit(with: .centi)) {
            out.heightCm = cm.rounded()
            found = true
        }
        if let sex = try? store.biologicalSex().biologicalSex {
            switch sex {
            case .female: out.sex = .female; found = true
            case .male: out.sex = .male; found = true
            default: break
            }
        }
        if let year = try? store.dateOfBirthComponents().year {
            out.birthYear = year
            found = true
        }
        guard found else { throw HealthSyncError.nothingShared }
        return out
    }

    private static func latest(_ type: HKQuantityType, unit: HKUnit) async throws -> Double? {
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type)], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return try? await descriptor.result(for: store).first?.quantity.doubleValue(for: unit)
    }
    #else
    static func read(into profile: BodyProfile) async throws -> BodyProfile {
        throw HealthSyncError.unavailable
    }
    #endif
}
