import AppIntents
import Foundation
import SwiftData

extension PuffSize: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Puff size"
    static let caseDisplayRepresentations: [PuffSize: DisplayRepresentation] = [
        .light: "Light (~2 s)",
        .normal: "Normal (~4 s)",
        .heavy: "Heavy (~6 s)",
    ]
}

struct CartEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Cart"
    static let defaultQuery = CartQuery()

    let id: UUID
    let name: String
    let subtitle: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(subtitle)")
    }

    init(_ cart: VapeCart) {
        id = cart.id
        name = cart.name
        subtitle = cart.subtitle
    }
}

struct CartQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [CartEntity] {
        let ctx = (AppEnvironment.live ?? AppEnvironment()).container.mainContext
        return VapeLogger.carts(ctx).filter { identifiers.contains($0.id) }.map(CartEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [CartEntity] {
        let ctx = (AppEnvironment.live ?? AppEnvironment()).container.mainContext
        return VapeLogger.carts(ctx).filter(\.isActive).map(CartEntity.init)
    }
}

struct LogVapeHitIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Weed Pen Hit"
    static let description = IntentDescription("Logs one hit from your weed pen in Dose without opening the app. Pair it with an NFC tag or the Action Button.")
    static let openAppWhenRun = false

    @Parameter(title: "Cart", description: "Leave empty to use the cart you used last.") var cart: CartEntity?
    @Parameter(title: "Puff size", default: .normal) var puffSize: PuffSize

    static var parameterSummary: some ParameterSummary {
        Summary("Log a \(\.$puffSize) hit from \(\.$cart)")
    }

    init() {}

    init(cart: CartEntity?, puffSize: PuffSize) {
        self.cart = cart
        self.puffSize = puffSize
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = await PenIntentRunner.log(cartID: cart?.id, size: puffSize)
        return .result(dialog: "\(summary)")
    }
}

#if os(iOS)
extension LogVapeHitIntent: LiveActivityIntent {}
#endif

@MainActor
enum PenIntentRunner {
    static func log(cartID: UUID?, size: PuffSize) async -> String {
        let env = AppEnvironment.live ?? AppEnvironment()
        let ctx = env.container.mainContext
        let cart = cartID.flatMap { VapeLogger.cart(ctx, id: $0) } ?? VapeLogger.currentCart(ctx, personal: env.personal)
        let entries = env.logPen(size: size, cart: cart)
        await env.refreshSurfaces()
        let mg = entries.reduce(0) { $0 + $1.amount }
        return "Logged a \(size.label.lowercased()) hit from \(cart.name) · \(Vape.approx(mg)) mg"
    }
}

struct DoseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogVapeHitIntent(),
            phrases: [
                "Log a weed pen hit in \(.applicationName)",
                "Log a pen hit in \(.applicationName)",
                "\(.applicationName) pen hit",
            ],
            shortTitle: "Log Weed Pen Hit",
            systemImageName: "leaf.fill"
        )
    }
}
