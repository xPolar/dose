#if os(iOS)
import AppIntents

struct PenHitActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Weed Pen Hit"
    static let isDiscoverable = false

    @Parameter(title: "Cart") var cartID: String

    init() {}

    init(cartID: String) {
        self.cartID = cartID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        _ = await PenIntentRunner.log(cartID: UUID(uuidString: cartID), size: .normal)
        #endif
        return .result()
    }
}
#endif
