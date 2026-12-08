import SwiftData
import SwiftUI

struct PenLoggerView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Query(sort: \VapeCart.lastUsedAt, order: .reverse) private var carts: [VapeCart]
    @Query(sort: \DoseEntry.takenAt, order: .reverse) private var entries: [DoseEntry]

    @State private var size: PuffSize = .normal
    @State private var holdStart: Date?
    @State private var backfillHits = 4
    @State private var backfillMinutes = 30.0
    @State private var showCarts = false

    var body: some View {
        let _ = env.revision
        let cart = carts.first(where: \.isActive)
        VStack(spacing: 0) {
            HStack {
                Text("Weed pen").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
                        .frame(width: 30, height: 30).background(Palette.raised, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    cartCard(cart)
                    hitControls(cart)
                    sessionCard()
                    backfillCard()
                    ZeroUnlockTip()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(Palette.black)
        .sheet(isPresented: $showCarts) {
            CartsView().environment(env).presentationBackground(Palette.black)
        }
    }

    private func puffsUsed(_ cart: VapeCart) -> Double {
        entries.filter { $0.cartID == cart.id }.reduce(0) { $0 + $1.puffs }
    }

    @ViewBuilder
    private func cartCard(_ cart: VapeCart?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(cart?.name ?? "My pen").font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.text)
                        ReleaseBadge(code: Vape.code)
                    }
                    Text(cart?.subtitle ?? "1 g · 85% THC · Distillate · default").font(.system(size: 13)).foregroundStyle(Palette.tertiary)
                }
                Spacer()
                Menu {
                    ForEach(carts.filter(\.isActive)) { c in
                        Button(c.name) { c.lastUsedAt = AppClock.now(); try? ctx.save() }
                    }
                    Divider()
                    Button("Manage carts…", systemImage: "slider.horizontal.3") { showCarts = true }
                } label: {
                    Text("Switch").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
            }
            let mgPerPuff = cart?.mgPerPuff ?? Vape.defaultMgPerPuff(thcPercent: Vape.defaultTHCPercent, baselineOilMgPerPuff: env.personal.penOilMgPerPuff)
            HStack(spacing: 6) {
                Image(systemName: cart?.calibrated == true ? "checkmark.seal.fill" : "sparkles").font(.system(size: 11)).foregroundStyle(cart?.calibrated == true ? Palette.effect : Palette.tertiary)
                Text("~\(Fmt.amount((mgPerPuff * 10).rounded() / 10)) mg THC per normal puff · \(cart?.calibrated == true ? "calibrated" : "estimated")")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            if let cart {
                let used = puffsUsed(cart)
                let expected = max(cart.expectedPuffs, 1)
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.raised)
                            Capsule().fill(Palette.effect.opacity(0.85)).frame(width: max(geo.size.width * min(used / expected, 1), 4))
                        }
                    }
                    .frame(height: 6)
                    HStack {
                        Text("\(Fmt.amount(used.rounded())) puffs logged").font(.mono(11)).foregroundStyle(Palette.tertiary)
                        Spacer()
                        Text("~\(Int(expected.rounded())) in this cart").font(.mono(11)).foregroundStyle(Palette.tertiary)
                    }
                }
            }
        }
        .card(padding: 16)
    }

    @ViewBuilder
    private func hitControls(_ cart: VapeCart?) -> some View {
        let mgPerPuff = cart?.mgPerPuff ?? Vape.defaultMgPerPuff(thcPercent: Vape.defaultTHCPercent, baselineOilMgPerPuff: env.personal.penOilMgPerPuff)
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Puff", trailing: "\(Fmt.amount(size.seconds)) s draw")
            SegmentedPills(items: PuffSize.allCases, selection: $size, label: { "\($0.label) · \(Vape.approx(Vape.mg(puffs: $0.puffs, mgPerPuff: mgPerPuff)))" }, accent: { _ in Palette.effect })
            HStack(spacing: 10) {
                Button {
                    env.logPen(size: size, cart: cart)
                } label: {
                    VStack(spacing: 2) {
                        Text("+1 hit").font(.system(size: 18, weight: .semibold))
                        Text("\(Vape.approx(Vape.mg(puffs: size.puffs, mgPerPuff: mgPerPuff))) mg inhaled").font(.mono(11)).opacity(0.6)
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 76)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
                HoldToDraw(mgPerPuff: mgPerPuff, holdStart: $holdStart) { seconds in
                    env.logPen(holdSeconds: seconds, cart: cart)
                }
            }
        }
    }

    @ViewBuilder
    private func sessionCard() -> some View {
        let now = AppClock.now()
        let today = entries.filter { $0.isPenHit && Calendar.current.isDate($0.takenAt, inSameDayAs: now) && $0.takenAt <= now }
        let inhaled = today.reduce(0) { $0 + $1.amount }
        let curves = env.curves(for: entries.filter { $0.isPenHit && $0.takenAt > now.addingTimeInterval(-12 * 3600) && $0.takenAt <= now })
        let active = curves.reduce(0) { $0 + $1.amount(at: now) }
        HStack(spacing: 0) {
            stat("\(today.count)", "hits today")
            Rectangle().fill(Palette.hairline).frame(width: 1, height: 34)
            stat(Vape.approx(inhaled) + " mg", "inhaled today")
            Rectangle().fill(Palette.hairline).frame(width: 1, height: 34)
            stat(Vape.rangeLabel(active) + " mg", "active now")
        }
        .card(padding: 12)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.mono(17, .semibold)).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.system(size: 11)).foregroundStyle(Palette.tertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private func backfillCard() -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Session backfill", trailing: "forgot to log?")
            VStack(spacing: 12) {
                HStack {
                    Text("Hits").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    Spacer()
                    StepperField(value: Binding(get: { Double(backfillHits) }, set: { backfillHits = Int($0) }), range: 1...40, step: 1, suffix: "")
                }
                HStack {
                    Text("Over the last").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    Spacer()
                    StepperField(value: $backfillMinutes, range: 5...240, step: 5, suffix: " min")
                }
                Button {
                    env.backfillPen(hits: backfillHits, minutes: backfillMinutes, size: size)
                } label: {
                    Text("Log \(backfillHits) \(size.label.lowercased()) hits over \(Fmt.minutes(backfillMinutes))")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairlineStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .card(padding: 14)
        }
    }
}

struct HoldToDraw: View {
    let mgPerPuff: Double
    @Binding var holdStart: Date?
    let onRelease: (Double) -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: holdStart == nil)) { context in
            let seconds = holdStart.map { min(context.date.timeIntervalSince($0), Vape.holdSecondsRange.upperBound) } ?? 0
            let progress = seconds / Vape.holdSecondsRange.upperBound
            VStack(spacing: 2) {
                if holdStart == nil {
                    Image(systemName: "hand.tap").font(.system(size: 16, weight: .semibold))
                    Text("Hold to draw").font(.system(size: 12, weight: .medium))
                } else {
                    Text(String(format: "%.1f s", seconds)).font(.mono(18, .semibold))
                    Text(Vape.approx(Vape.mg(puffs: Vape.puffs(holdSeconds: seconds), mgPerPuff: mgPerPuff)) + " mg").font(.mono(11))
                }
            }
            .foregroundStyle(holdStart == nil ? Palette.secondary : Palette.effect)
            .frame(width: 110, height: 76)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    Capsule().fill(Palette.effect).frame(width: geo.size.width * progress, height: 3)
                }
                .frame(height: 3)
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(holdStart == nil ? Palette.hairline : Palette.effect.opacity(0.6), lineWidth: 1))
        }
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if holdStart == nil { holdStart = Date() } }
                .onEnded { _ in
                    guard let start = holdStart else { return }
                    holdStart = nil
                    let seconds = Date().timeIntervalSince(start)
                    if seconds >= Vape.holdSecondsRange.lowerBound { onRelease(seconds) }
                }
        )
        .accessibilityLabel("Hold to time your draw")
    }
}

struct StepperField: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let suffix: String

    var body: some View {
        HStack(spacing: 0) {
            Button { value = max(value - step, range.lowerBound) } label: {
                Image(systemName: "minus").frame(width: 34, height: 30)
            }
            .buttonStyle(.plain)
            Text(Fmt.amount(value) + suffix).font(.mono(14, .semibold)).foregroundStyle(Palette.text).frame(minWidth: 56)
            Button { value = min(value + step, range.upperBound) } label: {
                Image(systemName: "plus").frame(width: 34, height: 30)
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Palette.secondary)
        .background(Palette.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

struct ZeroUnlockTip: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Log without unlocking")
            VStack(alignment: .leading, spacing: 12) {
                tip("wave.3.right", "NFC sticker", "Stick an NTAG215 tag on your battery. In Shortcuts → Automation → NFC, scan it, add Log Weed Pen Hit, and turn off Ask Before Running.")
                tip("button.programmable", "Action Button", "Settings → Action Button → Shortcut → Log Weed Pen Hit. Pick a cart and puff size, or leave them empty.")
                tip("platter.filled.bottom.iphone", "Live Activity", "After a hit, tap +1 on the Lock Screen or the Dynamic Island to log the next one.")
            }
            .card(padding: 14)
        }
    }

    private func tip(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.effect).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text)
                Text(text).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
