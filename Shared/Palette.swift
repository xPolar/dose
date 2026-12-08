import SwiftUI

enum Palette {
    static let black = Color(red: 0, green: 0, blue: 0)
    static let card = Color(red: 10 / 255, green: 10 / 255, blue: 12 / 255)
    static let raised = Color(red: 17 / 255, green: 17 / 255, blue: 20 / 255)
    static let hairline = Color.white.opacity(0.08)
    static let hairlineStrong = Color.white.opacity(0.14)
    static let text = Color.white.opacity(0.94)
    static let secondary = Color.white.opacity(0.56)
    static let tertiary = Color.white.opacity(0.34)
    static let plasma = Color(red: 0.49, green: 0.62, blue: 1.0)
    static let effect = Color(red: 0.37, green: 0.95, blue: 0.76)
    static let ir = Color(red: 1.0, green: 0.72, blue: 0.36)
    static let xr = Color(red: 0.70, green: 0.55, blue: 1.0)
    static let caution = Color(red: 1.0, green: 0.76, blue: 0.30)
    static let unsafe = Color(red: 1.0, green: 0.54, blue: 0.30)
    static let danger = Color(red: 1.0, green: 0.35, blue: 0.37)

    static func release(_ code: String) -> Color {
        switch code.uppercased() {
        case "", "IR": ir
        case "PRODRUG", "PEN": effect
        default: xr
        }
    }

    static func phase(_ raw: String) -> Color {
        switch raw {
        case "onset", "comeup": plasma
        case "peak": effect
        case "wearingOff": ir
        case "lingering": xr
        default: secondary
        }
    }
}

extension Font {
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

struct ReleaseBadge: View {
    let code: String
    var compact = false

    var body: some View {
        Text(code.isEmpty ? "IR" : code.uppercased())
            .font(.mono(compact ? 9 : 10, .semibold))
            .tracking(0.6)
            .foregroundStyle(Palette.release(code))
            .padding(.horizontal, compact ? 4 : 5)
            .padding(.vertical, compact ? 1.5 : 2)
            .background(Palette.release(code).opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Palette.release(code).opacity(0.35), lineWidth: 0.5))
    }
}
