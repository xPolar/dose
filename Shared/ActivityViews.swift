#if os(iOS)
import AppIntents
import SwiftUI

struct PenHitButton: View {
    let cartID: String
    var size: CGFloat = 44

    var body: some View {
        Button(intent: PenHitActivityIntent(cartID: cartID)) {
            Text("+1")
                .font(.mono(size * 0.36, .bold))
                .foregroundStyle(.black)
                .frame(width: size, height: size)
                .background(Palette.effect, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Log another pen hit")
    }
}

struct CurvePath: Shape {
    let values: [Double]
    var closed = false

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        let pts = values.enumerated().map { i, v in
            CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(values.count - 1), y: rect.maxY - rect.height * CGFloat(min(max(v, 0), 1)))
        }
        p.move(to: pts[0])
        for i in 1..<pts.count {
            let a = pts[i - 1]
            let b = pts[i]
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            p.addQuadCurve(to: mid, control: a)
            if i == pts.count - 1 { p.addQuadCurve(to: b, control: b) }
        }
        if closed {
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
        }
        return p
    }
}

struct ActivityCurve: View {
    let values: [Double]
    let start: Date
    let end: Date
    let now: Date
    var stale = false
    var color: Color = Palette.effect
    var lineWidth: CGFloat = 2.2

    var body: some View {
        GeometryReader { geo in
            let span = max(end.timeIntervalSince(start), 1)
            let f = CGFloat(min(max(now.timeIntervalSince(start) / span, 0), 1))
            let x = geo.size.width * f
            let idx = Double(values.count - 1) * Double(f)
            let lo = Int(idx)
            let hi = min(lo + 1, values.count - 1)
            let v = values.isEmpty ? 0 : values[lo] + (values[hi] - values[lo]) * (idx - Double(lo))
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).offset(y: geo.size.height - 0.5)
                CurvePath(values: values, closed: true)
                    .fill(LinearGradient(colors: [color.opacity(0.34), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                CurvePath(values: values, closed: true)
                    .fill(Color.white.opacity(0.10))
                    .mask(alignment: .leading) { Rectangle().frame(width: x) }
                CurvePath(values: values)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                    .shadow(color: color.opacity(0.55), radius: 4)
                Group {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.white)
                        .frame(width: 3, height: geo.size.height + 6)
                        .shadow(color: .white.opacity(stale ? 0 : 0.7), radius: 3)
                        .offset(x: x - 1.5, y: -3)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().strokeBorder(color, lineWidth: 2))
                        .offset(x: x - 4, y: geo.size.height * (1 - CGFloat(v)) - 4)
                }
                .opacity(stale ? 0.4 : 1)
            }
        }
    }
}

struct ElapsedRing: View {
    let start: Date
    let end: Date
    let color: Color
    var size: CGFloat = 26

    var body: some View {
        ProgressView(timerInterval: start...max(end, start.addingTimeInterval(60)), countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.circular)
        .tint(color)
        .frame(width: size, height: size)
    }
}

struct MilestoneLabel: View {
    let state: DoseActivityAttributes.ContentState
    var stale = false
    var alignment: HorizontalAlignment = .trailing

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: alignment, spacing: 1) {
                Text(state.nextLabel).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                if let next = state.nextAt {
                    ViewThatFits(in: .horizontal) {
                        Text(next, format: .dateTime.hour().minute()).font(.mono(16, .semibold))
                        Text(next, format: .dateTime.hour().minute()).font(.mono(14, .semibold))
                        Text(next, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute()).font(.mono(16, .semibold))
                    }
                    .foregroundStyle(stale ? Palette.secondary : .white)
                }
            }
            Image(systemName: state.nextIcon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(stale ? Palette.tertiary : Palette.phase(state.phase))
                .symbolRenderingMode(.hierarchical)
        }
    }
}

struct ElapsedLabel: View {
    let attributes: DoseActivityAttributes
    let state: DoseActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 9) {
            ElapsedRing(start: attributes.takenAt, end: state.endAt, color: Palette.phase(state.phase))
            VStack(alignment: .leading, spacing: 1) {
                Text("Elapsed").font(.system(size: 12)).foregroundStyle(Palette.secondary)
                Text(timerInterval: attributes.takenAt...attributes.takenAt.addingTimeInterval(24 * 3600), countsDown: false)
                    .font(.mono(16, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .lineLimit(1)
                    .frame(width: 70, alignment: .leading)
            }
        }
    }
}

struct ActivityHeader: View {
    let attributes: DoseActivityAttributes
    let state: DoseActivityAttributes.ContentState
    var stale = false

    var body: some View {
        HStack(spacing: 7) {
            Text(attributes.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            ReleaseBadge(code: attributes.code, compact: true)
            Text(state.detail ?? attributes.doseLabel).font(.mono(12)).foregroundStyle(Palette.secondary).lineLimit(1)
            Spacer(minLength: 6)
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(state.estimate == true ? ActivityFormat.approx(state.mgInBody) : ActivityFormat.mg(state.mgInBody)).font(.mono(14, .semibold)).foregroundStyle(stale ? Palette.secondary : .white)
                Text("mg").font(.mono(10)).foregroundStyle(stale ? Palette.tertiary : Palette.secondary)
            }
            HStack(spacing: 4) {
                Circle().fill(stale ? Palette.tertiary : Palette.phase(state.phase)).frame(width: 6, height: 6)
                Text(state.phaseLabel.uppercased()).font(.mono(10, .semibold)).foregroundStyle(stale ? Palette.tertiary : Palette.phase(state.phase)).lineLimit(1)
            }
        }
    }
}

struct DoseLockScreenView: View {
    let attributes: DoseActivityAttributes
    let state: DoseActivityAttributes.ContentState
    var stale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ActivityHeader(attributes: attributes, state: state, stale: stale)
            ActivityCurve(values: state.curve, start: state.curveStart, end: state.curveEnd, now: state.updatedAt, stale: stale)
                .frame(height: 66)
                .padding(.top, 4)
            HStack {
                ElapsedLabel(attributes: attributes, state: state)
                Spacer()
                MilestoneLabel(state: state, stale: stale)
                if let cartID = attributes.cartID {
                    PenHitButton(cartID: cartID).padding(.leading, 6)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }
}

struct DoseIslandExpandedBottom: View {
    let attributes: DoseActivityAttributes
    let state: DoseActivityAttributes.ContentState
    var stale = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ActivityCurve(values: state.curve, start: state.curveStart, end: state.curveEnd, now: state.updatedAt, stale: stale)
                    .frame(height: 52)
                if let cartID = attributes.cartID {
                    PenHitButton(cartID: cartID, size: 40)
                }
            }
            ActivityHeader(attributes: attributes, state: state, stale: stale)
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
    }
}

enum ActivityFormat {
    static func mg(_ v: Double) -> String {
        v >= 100 ? String(format: "%.0f", v) : v >= 10 ? String(format: "%.1f", v) : String(format: "%.2f", v)
    }

    static func approx(_ v: Double) -> String {
        v < 0.5 ? (v > 0.05 ? "<1" : "0") : "~" + (v < 2 ? String(format: "%g", (v * 2).rounded() / 2) : String(format: "%.0f", v.rounded()))
    }

    static func icon(for nextLabel: String) -> String {
        switch nextLabel {
        case "Coming up": "sunrise.fill"
        case "Peak": "sun.max.fill"
        case "Wears off": "sunset.fill"
        case "Clear": "moon.fill"
        default: "moon.zzz.fill"
        }
    }
}

struct ActivityPreviewBoard: View {
    let attributes: DoseActivityAttributes
    let state: DoseActivityAttributes.ContentState
    var stale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("LOCK SCREEN").font(.mono(10, .semibold)).foregroundStyle(Palette.tertiary)
            DoseLockScreenView(attributes: attributes, state: state, stale: stale)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            Text("DYNAMIC ISLAND · EXPANDED").font(.mono(10, .semibold)).foregroundStyle(Palette.tertiary)
            VStack(spacing: 6) {
                HStack {
                    ElapsedLabel(attributes: attributes, state: state)
                    Spacer()
                    MilestoneLabel(state: state, stale: stale)
                }
                DoseIslandExpandedBottom(attributes: attributes, state: state, stale: stale)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
            Text("DYNAMIC ISLAND · COMPACT").font(.mono(10, .semibold)).foregroundStyle(Palette.tertiary)
            HStack {
                HStack(spacing: 5) {
                    ElapsedRing(start: attributes.takenAt, end: state.endAt, color: Palette.phase(state.phase), size: 18)
                    Text(attributes.code.isEmpty ? "IR" : attributes.code).font(.mono(12, .semibold)).foregroundStyle(Palette.release(attributes.code))
                }
                Spacer()
                CompactTrailing(state: state, stale: stale)
            }
            .padding(.horizontal, 14)
            .frame(width: 250, height: 37)
            .background(Color.black, in: Capsule())
            .frame(maxWidth: .infinity)
        }
        .padding(20)
    }
}

struct CompactTrailing: View {
    let state: DoseActivityAttributes.ContentState
    var stale = false

    var body: some View {
        HStack(spacing: 4) {
            if let next = state.nextAt {
                Text(next, format: .dateTime.hour().minute()).font(.mono(12, .medium)).foregroundStyle(stale ? Palette.secondary : .white)
            }
            Image(systemName: state.nextIcon).font(.system(size: 12, weight: .semibold)).foregroundStyle(stale ? Palette.tertiary : Palette.phase(state.phase))
        }
    }
}
#endif
