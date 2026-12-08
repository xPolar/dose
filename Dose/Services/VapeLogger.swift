import Foundation
import SwiftData

@MainActor
enum VapeLogger {
    static func carts(_ ctx: ModelContext) -> [VapeCart] {
        (try? ctx.fetch(FetchDescriptor<VapeCart>(sortBy: [SortDescriptor(\.lastUsedAt, order: .reverse)]))) ?? []
    }

    static func cartNames(_ ctx: ModelContext) -> [UUID: String] {
        Dictionary(carts(ctx).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    }

    static func cart(_ ctx: ModelContext, id: UUID) -> VapeCart? {
        try? ctx.fetch(FetchDescriptor<VapeCart>(predicate: #Predicate { $0.id == id })).first
    }

    static func currentCart(_ ctx: ModelContext, personal: Personal) -> VapeCart {
        if let active = carts(ctx).first(where: \.isActive) { return active }
        let cart = VapeCart(name: "My pen", mgPerPuff: Vape.defaultMgPerPuff(thcPercent: Vape.defaultTHCPercent, baselineOilMgPerPuff: personal.penOilMgPerPuff), calibrated: personal.penOilMgPerPuff != nil)
        ctx.insert(cart)
        try? ctx.save()
        return cart
    }

    @discardableResult
    static func log(_ ctx: ModelContext, cart: VapeCart, puffs: Double, at dates: [Date]) -> [DoseEntry] {
        let entries = dates.map { date in
            DoseEntry(substance: Vape.substance, product: nil, releaseCode: Vape.code, amount: Vape.mg(puffs: puffs, mgPerPuff: cart.mgPerPuff), unit: "mg", route: Vape.route, takenAt: date, meal: .empty, cartID: cart.id, puffs: puffs)
        }
        entries.forEach(ctx.insert)
        cart.lastUsedAt = max(cart.lastUsedAt, dates.max() ?? cart.lastUsedAt)
        try? ctx.save()
        return entries
    }

    static func loggedPuffs(_ ctx: ModelContext, cart: VapeCart) -> Double {
        let id: UUID? = cart.id
        let entries = (try? ctx.fetch(FetchDescriptor<DoseEntry>(predicate: #Predicate { $0.cartID == id }))) ?? []
        return entries.reduce(0) { $0 + $1.puffs }
    }

    static func finish(_ ctx: ModelContext, cart: VapeCart, at date: Date = AppClock.now()) -> CartCalibration? {
        let result = Vape.calibrate(totalTHCMg: cart.totalTHCMg, loggedPuffs: loggedPuffs(ctx, cart: cart), previousMgPerPuff: cart.mgPerPuff)
        cart.finishedAt = date
        cart.measuredMgPerPuff = result?.mgPerPuff
        try? ctx.save()
        return result
    }

    static func adopt(_ ctx: ModelContext, calibration: CartCalibration, from cart: VapeCart, personal: inout Personal) {
        let oil = calibration.mgPerPuff / (cart.thcPercent / 100)
        personal.penOilMgPerPuff = oil
        for other in carts(ctx) where other.isActive && !other.calibrated {
            other.mgPerPuff = Vape.defaultMgPerPuff(thcPercent: other.thcPercent, baselineOilMgPerPuff: oil)
            other.calibrated = true
        }
        try? ctx.save()
    }

    static func reopen(_ ctx: ModelContext, cart: VapeCart) {
        cart.finishedAt = nil
        cart.lastUsedAt = AppClock.now()
        try? ctx.save()
    }
}
