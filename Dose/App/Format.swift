import Foundation
import SwiftUI

enum Fmt {
    static func amount(_ v: Double) -> String {
        if v >= 100 || v == v.rounded() { return String(format: "%.0f", v) }
        if (v * 10).rounded() == v * 10 { return String(format: "%.1f", v) }
        return String(format: "%.2f", v)
    }

    static func mgInBody(_ v: Double) -> String {
        v >= 100 ? String(format: "%.0f", v) : v >= 10 ? String(format: "%.1f", v) : String(format: "%.2f", v)
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    static let hourShort: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "ha"
        f.amSymbol = "a"
        f.pmSymbol = "p"
        return f
    }()

    static let dayHeader: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d"
        return f
    }()

    static func time(_ d: Date) -> String { clock.string(from: d) }

    static func countdown(_ s: TimeInterval) -> String {
        let total = max(Int(s / 60), 0)
        let h = total / 60
        let m = total % 60
        return h > 0 ? String(format: "%dh %02dm", h, m) : String(format: "%dm", m)
    }

    static func minutes(_ min: Double) -> String {
        let total = Int(min.rounded())
        let h = total / 60
        let m = total % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    static func range(_ v: [Double]) -> String {
        guard let lo = v.first else { return "—" }
        let hi = v.count > 1 ? v[1] : lo
        return lo == hi ? minutes(lo) : minutes(lo) + "–" + minutes(hi)
    }

    static func timeOfDay(_ minutes: Int) -> String {
        let d = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date())!
        return time(d)
    }
}

enum ReleaseText {
    static func describe(product: Product?, profile: ReleaseProfile, envelope: EffectEnvelope) -> String {
        let effect = "~" + Fmt.minutes(envelope.total) + " effect"
        let inputs = profile.inputs
        if inputs.count == 1, inputs[0].kind == .firstOrder, inputs[0].lagMin == 0 {
            let tmax = PK.tmax(ka: profile.ka(for: inputs[0]), ke: profile.ke)
            if product?.code == "Prodrug" { return "Converted in blood · peak ~\(Fmt.minutes(tmax)) · \(effect)" }
            let kind = product?.isExtended == true ? "Extended single release" : "Immediate release"
            return "\(kind) · peak ~\(Fmt.minutes(tmax)) · \(effect)"
        }
        let parts = inputs.map { input -> String in
            let pct = "\(Int((input.fraction * 100).rounded()))%"
            switch input.kind {
            case .zeroOrder: return "\(pct) steady over \(Fmt.minutes(input.durationMin ?? 420))"
            case .firstOrder:
                if input.absorptionHalfLifeMin != nil { return "\(pct) slow prodrug" }
                return input.lagMin == 0 ? "\(pct) now" : "\(pct) at +\(Fmt.minutes(input.lagMin))"
            }
        }
        return parts.joined(separator: " + ") + " · " + effect
    }
}

extension View {
    func card(padding: CGFloat = 16, radius: CGFloat = 18) -> some View {
        self.padding(padding)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    @ViewBuilder
    func decimalKeyboard() -> some View {
        #if os(iOS)
        self.keyboardType(.decimalPad)
        #else
        self
        #endif
    }

    @ViewBuilder
    func inlineTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

struct SectionLabel: View {
    let text: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.1)
                .foregroundStyle(Palette.tertiary)
            Spacer()
            if let trailing {
                Text(trailing).font(.mono(11)).foregroundStyle(Palette.tertiary)
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 {
                x = 0
                y += row + spacing
                row = 0
            }
            x += s.width + spacing
            row = max(row, s.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += row + spacing
                row = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            row = max(row, s.height)
        }
    }
}

struct Chip: View {
    let text: String
    var selected = false
    var accent: Color = .white
    var mono = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(mono ? .mono(14, selected ? .semibold : .regular) : .system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : Palette.text)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(selected ? accent : Palette.raised, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? Color.clear : Palette.hairline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct SegmentedPills<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let label: (T) -> String
    var accent: (T) -> Color = { _ in .white }
    var height: CGFloat = 40
    var mono = false
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.self) { item in
                let on = item == selection
                Button {
                    withAnimation(.snappy(duration: 0.22)) { selection = item }
                } label: {
                    Text(label(item))
                        .font(mono ? .mono(15, .semibold) : .system(size: 14, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? accent(item) : Palette.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: height - 8)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(accent(item).opacity(0.14))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(accent(item).opacity(0.45), lineWidth: 1))
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }
}
