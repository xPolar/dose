import Foundation
import Observation
import SwiftData
import SwiftUI

enum AppClock {
    nonisolated(unsafe) static var fixed: Date?
    static func now() -> Date { fixed ?? Date() }
}

enum AppTab: String, Hashable, CaseIterable {
    case today, routines, library, settings
}

struct QuickLogRequest: Identifiable {
    let id = UUID()
    var family: String?
    var product: String?
    var substance: String?
    var editing: DoseEntry?
    var amount: Double?
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var entryID: UUID?
}

@MainActor
@Observable
final class AppEnvironment {
    let catalog = Catalog.shared
    let container: ModelContainer
    let demo: Bool
    var tab: AppTab = .today
    var quickLog: QuickLogRequest?
    var toast: Toast?
    var libraryPath: [String] = []
    var revision = 0
    var scrubAt: Date?
    var previewActivity = false

    init() {
        let args = ProcessInfo.processInfo.arguments
        demo = args.contains("-demo")
        if let i = args.firstIndex(of: "-demoNow"), i + 1 < args.count {
            let parts = args[i + 1].split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 {
                AppClock.fixed = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date())
            }
        }
        if let i = args.firstIndex(of: "-scrub"), i + 1 < args.count {
            let parts = args[i + 1].split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 { scrubAt = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: AppClock.now()) }
        }
        let config = demo ? ModelConfiguration(isStoredInMemoryOnly: true) : ModelConfiguration("Dose")
        do {
            container = try ModelContainer(for: Schema(DoseSchema.models), configurations: config)
        } catch {
            fatalError("SwiftData store failed to open: \(error)")
        }
        if demo { DemoData.seed(container.mainContext) }
        Seed.ensureDefaults(container.mainContext)
        installCustomSubstances()
        if let i = args.firstIndex(of: "-screen"), i + 1 < args.count {
            switch args[i + 1] {
            case "routines": tab = .routines
            case "library": tab = .library
            case "settings": tab = .settings
            case "detail":
                tab = .library
                libraryPath = [args.count > i + 2 ? args[i + 2] : "Amphetamine"]
            case "quicklog":
                quickLog = QuickLogRequest(family: "Adderall", product: "Adderall")
            case "quicklogxr":
                quickLog = QuickLogRequest(family: "Adderall", product: "Adderall XR")
            case "search":
                quickLog = QuickLogRequest()
            case "activity":
                previewActivity = true
            case "edit":
                let entries = (try? container.mainContext.fetch(FetchDescriptor<DoseEntry>(sortBy: [SortDescriptor(\.takenAt)]))) ?? []
                quickLog = QuickLogRequest(editing: entries.last { $0.product == "Adderall XR" })
            default: tab = .today
            }
        }
    }

    func installCustomSubstances() {
        let customs = (try? container.mainContext.fetch(FetchDescriptor<CustomSubstance>())) ?? []
        catalog.install(custom: customs.map(\.substance))
        revision += 1
    }

    func curves(for entries: [DoseEntry]) -> [DoseCurve] {
        entries.compactMap { CurveFactory.curve(id: $0.id, input: $0.input, catalog: catalog) }
    }

    @discardableResult
    func log(substance: String, product: String?, releaseCode: String?, amount: Double, unit: String, route: String, at date: Date, meal: Meal, note: String = "", routine: Routine? = nil) -> DoseEntry {
        let ctx = container.mainContext
        let entry = DoseEntry(substance: substance, product: product, releaseCode: releaseCode, amount: amount, unit: unit, route: route, takenAt: date, meal: meal, note: note, routineID: routine?.id)
        ctx.insert(entry)
        let routines = (try? ctx.fetch(FetchDescriptor<Routine>())) ?? []
        if let match = routine ?? routines.first(where: { $0.matches(entry) && $0.stock > 0 }) {
            let units = match.unitStrength > 0 ? amount / match.unitStrength : 1
            match.stock = max(0, match.stock - units)
        }
        try? ctx.save()
        let label = [product ?? substance, Fmt.amount(amount) + " " + unit].joined(separator: " · ")
        withAnimation(.snappy) { toast = Toast(text: "Logged " + label, entryID: entry.id) }
        refreshSystemSurfaces()
        return entry
    }

    func undo(_ toast: Toast) {
        guard let id = toast.entryID else { return }
        let ctx = container.mainContext
        if let entry = try? ctx.fetch(FetchDescriptor<DoseEntry>(predicate: #Predicate { $0.id == id })).first {
            let routines = (try? ctx.fetch(FetchDescriptor<Routine>())) ?? []
            if let match = routines.first(where: { $0.matches(entry) }) {
                match.stock += match.unitStrength > 0 ? entry.amount / match.unitStrength : 1
            }
            ctx.delete(entry)
            try? ctx.save()
        }
        withAnimation(.snappy) { self.toast = nil }
        refreshSystemSurfaces()
    }

    func delete(_ entry: DoseEntry) {
        container.mainContext.delete(entry)
        try? container.mainContext.save()
        refreshSystemSurfaces()
    }

    func refreshSurfaces() async {
        let since = AppClock.now().addingTimeInterval(-48 * 3600)
        let entries = (try? container.mainContext.fetch(FetchDescriptor<DoseEntry>(predicate: #Predicate { $0.takenAt > since }, sortBy: [SortDescriptor(\.takenAt)]))) ?? []
        await SystemSurfaces.publish(curves: curves(for: entries), now: AppClock.now())
    }

    func refreshSystemSurfaces() {
        revision += 1
        let ctx = container.mainContext
        let since = AppClock.now().addingTimeInterval(-48 * 3600)
        let entries = (try? ctx.fetch(FetchDescriptor<DoseEntry>(predicate: #Predicate { $0.takenAt > since }, sortBy: [SortDescriptor(\.takenAt)]))) ?? []
        let curves = curves(for: entries)
        let now = AppClock.now()
        Task { await SystemSurfaces.publish(curves: curves, now: now) }
        let routines = (try? ctx.fetch(FetchDescriptor<Routine>())) ?? []
        Notifications.reschedule(routines: routines)
    }
}

enum Seed {
    static func ensureDefaults(_ ctx: ModelContext) {
        let count = (try? ctx.fetchCount(FetchDescriptor<Preset>())) ?? 0
        guard count == 0, !UserDefaults.standard.bool(forKey: "seededPresets") || ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        ctx.insert(Preset(title: "Adderall", substance: "Amphetamine", product: "Adderall", releaseCode: "IR", amount: 10, order: 0))
        ctx.insert(Preset(title: "Adderall", substance: "Amphetamine", product: "Adderall XR", releaseCode: "XR", amount: 20, order: 1))
        try? ctx.save()
        UserDefaults.standard.set(true, forKey: "seededPresets")
    }
}

enum DemoData {
    static func seed(_ ctx: ModelContext) {
        let cal = Calendar.current
        let today = AppClock.now()
        func at(_ h: Int, _ m: Int, dayOffset: Int = 0) -> Date {
            cal.date(byAdding: .day, value: dayOffset, to: cal.date(bySettingHour: h, minute: m, second: 0, of: today)!)!
        }
        ctx.insert(DoseEntry(substance: "Amphetamine", product: "Adderall XR", releaseCode: "XR", amount: 20, unit: "mg", route: "oral", takenAt: at(8, 30), meal: .light, note: "Eggs + coffee"))
        ctx.insert(DoseEntry(substance: "Amphetamine", product: "Adderall", releaseCode: "IR", amount: 7.5, unit: "mg", route: "oral", takenAt: at(13, 45), meal: .empty, note: "Afternoon booster"))
        ctx.insert(DoseEntry(substance: "Caffeine", product: nil, releaseCode: nil, amount: 120, unit: "mg", route: "oral", takenAt: at(9, 15), meal: .empty))
        ctx.insert(DoseEntry(substance: "Amphetamine", product: "Adderall XR", releaseCode: "XR", amount: 20, unit: "mg", route: "oral", takenAt: at(8, 40, dayOffset: -1), meal: .full))
        let xr = Routine(title: "Adderall XR", substance: "Amphetamine", product: "Adderall XR", releaseCode: "XR", amount: 20, timesMinutes: [8 * 60 + 30], stock: 4, unitStrength: 20, lowStockDays: 5)
        let ir = Routine(title: "Adderall IR", substance: "Amphetamine", product: "Adderall", releaseCode: "IR", amount: 7.5, timesMinutes: [13 * 60 + 45], stock: 23, unitStrength: 15, lowStockDays: 5)
        ir.weekdays = [2, 3, 4, 5, 6]
        ctx.insert(xr)
        ctx.insert(ir)
        try? ctx.save()
    }
}
