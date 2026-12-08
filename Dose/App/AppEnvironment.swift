import Foundation
import Observation
import SwiftData
import SwiftUI

enum AppClock {
    nonisolated(unsafe) static var fixed: Date?
    static func now() -> Date { fixed ?? Date() }
}

enum AppSheet: String, Identifiable {
    case pen, carts, body
    var id: String { rawValue }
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
    var entryIDs: [UUID] = []
}

@MainActor
@Observable
final class AppEnvironment {
    static var live: AppEnvironment?

    let catalog = Catalog.shared
    let container: ModelContainer
    let demo: Bool
    var tab: AppTab = .today
    var quickLog: QuickLogRequest?
    var sheet: AppSheet?
    var personal: Personal {
        didSet {
            guard personal != oldValue else { return }
            if !inMemory { personal.save() }
            refreshSystemSurfaces()
        }
    }
    private let inMemory: Bool
    var toast: Toast?
    var libraryPath: [String] = []
    var revision = 0
    var scrubAt: Date?
    var previewActivity = false

    init(inMemory: Bool = false) {
        let args = inMemory ? [] : ProcessInfo.processInfo.arguments
        self.inMemory = inMemory
        demo = args.contains("-demo")
        personal = inMemory ? .standard : Personal.load()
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
        let config = demo || inMemory ? ModelConfiguration(isStoredInMemoryOnly: true) : ModelConfiguration("Dose")
        do {
            container = try ModelContainer(for: Schema(DoseSchema.models), configurations: config)
        } catch {
            fatalError("SwiftData store failed to open: \(error)")
        }
        if inMemory { return }
        if demo { DemoData.seed(container.mainContext) }
        Seed.ensureDefaults(container.mainContext)
        installCustomSubstances()
        if args.contains("-demoBody") {
            personal = Personal(body: BodyProfile(weightKg: 68, heightCm: 178, sex: .male, birthYear: 1998), tolerances: ["THC": .high, "Caffeine": .low], caffeine: .fast)
        }
        if Self.live == nil { Self.live = self }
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
            case "activity", "activitypen":
                previewActivity = true
            case "pen": sheet = .pen
            case "carts": sheet = .carts
            case "body": sheet = .body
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
        entries.compactMap { CurveFactory.curve(id: $0.id, input: $0.input, catalog: catalog, personal: personal) }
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

    @discardableResult
    func logPen(size: PuffSize? = nil, holdSeconds: Double? = nil, cart: VapeCart? = nil, at date: Date? = nil) -> [DoseEntry] {
        let ctx = container.mainContext
        let cart = cart ?? VapeLogger.currentCart(ctx, personal: personal)
        let puffs = holdSeconds.map(Vape.puffs(holdSeconds:)) ?? (size ?? .normal).puffs
        let entries = VapeLogger.log(ctx, cart: cart, puffs: puffs, at: [date ?? AppClock.now()])
        let mg = entries.reduce(0) { $0 + $1.amount }
        withAnimation(.snappy) { toast = Toast(text: "Logged pen hit · \(Vape.approx(mg)) mg", entryIDs: entries.map(\.id)) }
        refreshSystemSurfaces()
        return entries
    }

    @discardableResult
    func backfillPen(hits: Int, minutes: Double, size: PuffSize, cart: VapeCart? = nil) -> [DoseEntry] {
        let ctx = container.mainContext
        let cart = cart ?? VapeLogger.currentCart(ctx, personal: personal)
        let times = Vape.backfillTimes(hits: hits, minutes: minutes, endingAt: AppClock.now())
        let entries = VapeLogger.log(ctx, cart: cart, puffs: size.puffs, at: times)
        withAnimation(.snappy) { toast = Toast(text: "Logged \(hits) hits over \(Fmt.minutes(minutes))", entryIDs: entries.map(\.id)) }
        refreshSystemSurfaces()
        return entries
    }

    func undo(_ toast: Toast) {
        let ctx = container.mainContext
        if !toast.entryIDs.isEmpty {
            let ids = toast.entryIDs
            for entry in (try? ctx.fetch(FetchDescriptor<DoseEntry>(predicate: #Predicate { ids.contains($0.id) }))) ?? [] { ctx.delete(entry) }
            try? ctx.save()
            withAnimation(.snappy) { self.toast = nil }
            refreshSystemSurfaces()
            return
        }
        guard let id = toast.entryID else { return }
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
        revision += 1
        let since = AppClock.now().addingTimeInterval(-48 * 3600)
        let entries = (try? container.mainContext.fetch(FetchDescriptor<DoseEntry>(predicate: #Predicate { $0.takenAt > since }, sortBy: [SortDescriptor(\.takenAt)]))) ?? []
        await SystemSurfaces.publish(curves: curves(for: entries), now: AppClock.now(), cartNames: VapeLogger.cartNames(container.mainContext))
    }

    func refreshSystemSurfaces() {
        revision += 1
        let ctx = container.mainContext
        let since = AppClock.now().addingTimeInterval(-48 * 3600)
        let entries = (try? ctx.fetch(FetchDescriptor<DoseEntry>(predicate: #Predicate { $0.takenAt > since }, sortBy: [SortDescriptor(\.takenAt)]))) ?? []
        let curves = curves(for: entries)
        let now = AppClock.now()
        let carts = VapeLogger.cartNames(ctx)
        Task { await SystemSurfaces.publish(curves: curves, now: now, cartNames: carts) }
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
        if ProcessInfo.processInfo.arguments.contains("-demoPen") {
            let cart = VapeCart(name: "Blue Dream", sizeGrams: 1, thcPercent: 88, oil: .liveResin, mgPerPuff: 3.6, calibrated: true)
            ctx.insert(cart)
            let finished = VapeCart(name: "Jack Herer", sizeGrams: 0.5, thcPercent: 82, oil: .distillate, mgPerPuff: 4)
            finished.finishedAt = at(20, 0, dayOffset: -2)
            finished.measuredMgPerPuff = 3.4
            ctx.insert(finished)
            for (i, m) in [25.0, 19, 12].enumerated() {
                ctx.insert(DoseEntry(substance: "THC", product: nil, releaseCode: Vape.code, amount: 3.6 * (i == 1 ? 1.5 : 1), unit: "mg", route: Vape.route, takenAt: today.addingTimeInterval(-m * 60), meal: .empty, cartID: cart.id, puffs: i == 1 ? 1.5 : 1))
            }
            for d in 0..<120 {
                ctx.insert(DoseEntry(substance: "THC", product: nil, releaseCode: Vape.code, amount: 4, unit: "mg", route: Vape.route, takenAt: at(18, 0, dayOffset: -6).addingTimeInterval(Double(d) * 3600), meal: .empty, cartID: finished.id, puffs: 1))
            }
            for d in 0..<62 {
                ctx.insert(DoseEntry(substance: "THC", product: nil, releaseCode: Vape.code, amount: 3.6, unit: "mg", route: Vape.route, takenAt: at(21, 0, dayOffset: -1).addingTimeInterval(Double(d) * 40), meal: .empty, cartID: cart.id, puffs: 1))
            }
        }
        ctx.insert(DoseEntry(substance: "Amphetamine", product: "Adderall XR", releaseCode: "XR", amount: 20, unit: "mg", route: "oral", takenAt: at(8, 40, dayOffset: -1), meal: .full))
        let xr = Routine(title: "Adderall XR", substance: "Amphetamine", product: "Adderall XR", releaseCode: "XR", amount: 20, timesMinutes: [8 * 60 + 30], stock: 4, unitStrength: 20, lowStockDays: 5)
        let ir = Routine(title: "Adderall IR", substance: "Amphetamine", product: "Adderall", releaseCode: "IR", amount: 7.5, timesMinutes: [13 * 60 + 45], stock: 23, unitStrength: 15, lowStockDays: 5)
        ir.weekdays = [2, 3, 4, 5, 6]
        ctx.insert(xr)
        ctx.insert(ir)
        try? ctx.save()
    }
}
