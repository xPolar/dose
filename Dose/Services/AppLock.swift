import Foundation
import LocalAuthentication
import Observation

@MainActor
@Observable
final class AppLock {
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "appLockEnabled") }
    }
    var locked: Bool

    init() {
        let on = UserDefaults.standard.bool(forKey: "appLockEnabled") && !ProcessInfo.processInfo.arguments.contains("-demo")
        enabled = on
        locked = on
    }

    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }

    func lockIfNeeded() {
        if enabled { locked = true }
    }

    func unlock() async {
        let ctx = LAContext()
        let ok = (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your dose log")) ?? false
        if ok { locked = false }
    }

    func setEnabled(_ on: Bool) async {
        if !on {
            enabled = false
            return
        }
        let ctx = LAContext()
        let ok = (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Turn on App Lock")) ?? false
        enabled = ok
    }
}
