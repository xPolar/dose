import Charts
import SwiftUI

enum ChartMode: String, CaseIterable, Hashable {
    case effect, plasma, both

    var label: String {
        switch self {
        case .effect: "Effect"
        case .plasma: "In body"
        case .both: "Both"
        }
    }
}

struct DoseChart: View {
    let curves: [DoseCurve]
    let lead: DoseCurve?
    let start: Date
    let end: Date
    let now: Date
    var height: CGFloat = 230
    var mode: ChartMode = .effect
    var showMarkers = true
    var interactive = true
    var showAxis = true
    var initialSelection: Date?
    var showNowLabel = true

    @State private var selection: Date?

    private struct BeadPoint: Identifiable {
        let series: String
        let date: Date
        let value: Double
        var id: String { series + "\(date.timeIntervalSince1970)" }
    }

    private struct Marker: Identifiable {
        let label: String
        let date: Date
        let y: Double
        let color: Color
        var id: String { label }
    }

    var body: some View {
        let step = max(end.timeIntervalSince(start) / 220, 60)
        let samples = Timeline.sample(curves, from: start, to: end, step: step)
        let maxAmount = max(samples.map(\.amount).max() ?? 0, 0.0001)
        let maxEffect = max(samples.map(\.effect).max() ?? 0, 0.0001)
        let pScale = 0.92 / maxAmount
        let eScale = 0.92 / maxEffect
        let beads = mode == .plasma ? beadPoints(step: step, scale: pScale) : []
        let markers = showMarkers ? markerList(pScale: pScale, eScale: eScale) : []

        Chart {
            ForEach(samples) { p in
                if mode == .plasma {
                    AreaMark(x: .value("Time", p.date), yStart: .value("Base", 0), yEnd: .value("Plasma", p.amount * pScale), series: .value("Series", "parea"))
                        .foregroundStyle(LinearGradient(colors: [Palette.plasma.opacity(0.32), Palette.plasma.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", p.date), y: .value("Plasma", p.amount * pScale), series: .value("Series", "plasma"))
                        .foregroundStyle(Palette.plasma)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                } else {
                    AreaMark(x: .value("Time", p.date), yStart: .value("Base", 0), yEnd: .value("Effect", p.effect * eScale), series: .value("Series", "earea"))
                        .foregroundStyle(LinearGradient(colors: [Palette.effect.opacity(0.30), Palette.effect.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", p.date), y: .value("Effect", p.effect * eScale), series: .value("Series", "effect"))
                        .foregroundStyle(Palette.effect)
                        .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                    if mode == .both {
                        LineMark(x: .value("Time", p.date), y: .value("Plasma", p.amount * pScale), series: .value("Series", "plasma"))
                            .foregroundStyle(Palette.plasma.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                            .interpolationMethod(.monotone)
                    }
                }
            }
            ForEach(beads) { b in
                LineMark(x: .value("Time", b.date), y: .value("Bead", b.value), series: .value("Series", b.series))
                    .foregroundStyle(Palette.xr.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2.5, 3]))
                    .interpolationMethod(.monotone)
            }
            ForEach(curves) { c in
                if c.takenAt >= start && c.takenAt <= end {
                    RuleMark(x: .value("Dose", c.takenAt), yStart: .value("a", 0), yEnd: .value("b", 0.07))
                        .foregroundStyle(Palette.release(c.code))
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            }
            if now >= start && now <= end {
                RuleMark(x: .value("Now", now))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .annotation(position: .top, alignment: .center, spacing: 2) {
                        if showNowLabel { Text("NOW").font(.mono(9, .semibold)).foregroundStyle(Palette.text) }
                    }
                PointMark(x: .value("Now", now), y: .value("Y", mode == .plasma ? curves.reduce(0) { $0 + $1.amount(at: now) } * pScale : curves.reduce(0) { $0 + $1.effect(at: now) } * eScale))
                    .symbolSize(52)
                    .foregroundStyle(Color.white)
            }
            ForEach(markers) { m in
                PointMark(x: .value("Marker", m.date), y: .value("Y", m.y))
                    .symbol { Circle().strokeBorder(m.color, lineWidth: 1.5).background(Circle().fill(Color.black)).frame(width: 8, height: 8) }
                    .annotation(position: m.label == "Onset" ? .topLeading : m.label == "Clear" || m.label == "Wearing off" ? .topTrailing : .top, spacing: 3) {
                        Text(m.label).font(.mono(9, .medium)).foregroundStyle(m.color.opacity(0.95))
                    }
            }
            if let selection {
                RuleMark(x: .value("Selected", selection))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .center, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        scrubLabel(selection)
                    }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...1.14)
        .chartYAxis(.hidden)
        .chartXAxis {
            if showAxis {
                AxisMarks(values: .stride(by: .hour, count: axisStride)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Palette.hairline)
                    AxisValueLabel {
                        if let d = value.as(Date.self) {
                            Text(Fmt.hourShort.string(from: d)).font(.mono(10)).foregroundStyle(Palette.tertiary)
                        }
                    }
                }
            }
        }
        .chartXSelection(value: interactive ? $selection : .constant(nil))
        .frame(height: height)
        .onAppear { if selection == nil { selection = initialSelection } }
        .animation(.easeOut(duration: 0.25), value: mode)
    }

    private var axisStride: Int {
        let hours = end.timeIntervalSince(start) / 3600
        return hours > 16 ? 4 : hours > 8 ? 3 : 2
    }

    private func beadPoints(step: TimeInterval, scale: Double) -> [BeadPoint] {
        var out: [BeadPoint] = []
        for c in curves where c.componentCount > 1 {
            for i in 0..<c.componentCount {
                var t = max(start, c.takenAt)
                while t <= end {
                    out.append(BeadPoint(series: "\(c.id)-\(i)", date: t, value: c.component(i, at: t) * scale))
                    t = t.addingTimeInterval(step)
                }
            }
        }
        return out
    }

    private func markerList(pScale: Double, eScale: Double) -> [Marker] {
        guard let lead else { return [] }
        let effectY: (Date) -> Double = { d in curves.reduce(0) { $0 + $1.effect(at: d) } * eScale }
        let plasmaY: (Date) -> Double = { d in curves.reduce(0) { $0 + $1.amount(at: d) } * pScale }
        var out: [Marker]
        if mode == .plasma {
            let peak = lead.plasmaPeak.date
            out = [
                Marker(label: "Tmax", date: peak, y: plasmaY(peak), color: Palette.plasma),
                Marker(label: "Clear", date: lead.clearAt, y: plasmaY(lead.clearAt), color: Palette.secondary),
            ]
            for (i, d) in lead.delayedReleaseAt.enumerated() {
                out.append(Marker(label: lead.delayedReleaseAt.count > 1 ? "Bead \(i + 2)" : "Bead 2", date: d, y: plasmaY(d), color: Palette.xr))
            }
        } else {
            out = [
                Marker(label: "Onset", date: lead.onsetAt, y: effectY(lead.onsetAt), color: Palette.plasma),
                Marker(label: "Peak", date: lead.peakAt, y: effectY(lead.peakAt), color: Palette.effect),
                Marker(label: "Wearing off", date: lead.wearOffAt, y: effectY(lead.wearOffAt), color: Palette.ir),
                Marker(label: "Clear", date: lead.effectEndAt, y: effectY(lead.effectEndAt), color: Palette.secondary),
            ]
        }
        return out.filter { $0.date >= start && $0.date <= end }
    }

    private func scrubLabel(_ date: Date) -> some View {
        let mg = curves.reduce(0) { $0 + $1.amount(at: date) }
        let effect = curves.reduce(0) { $0 + $1.effect(at: date) }
        return VStack(alignment: .leading, spacing: 2) {
            Text(Fmt.time(date)).font(.mono(11, .semibold)).foregroundStyle(Palette.text)
            HStack(spacing: 8) {
                if mode != .plasma {
                    Label { Text("effect \(Int((effect * 100).rounded()))%").font(.mono(11)) } icon: { Circle().fill(Palette.effect).frame(width: 5, height: 5) }
                }
                if mode != .effect {
                    Label { Text(Fmt.mgInBody(mg) + " mg").font(.mono(11)) } icon: { Circle().fill(Palette.plasma).frame(width: 5, height: 5) }
                }
            }
            .labelStyle(DotLabelStyle())
            .foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairlineStrong, lineWidth: 0.5))
    }
}

struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

struct ChartLegend: View {
    var mode: ChartMode
    var showBeads: Bool

    var body: some View {
        HStack(spacing: 14) {
            switch mode {
            case .effect:
                item(Palette.effect, "Effect (felt)", dashed: false)
            case .plasma:
                item(Palette.plasma, "Plasma (in body)", dashed: false)
                if showBeads { item(Palette.xr, "Beads", dashed: true) }
            case .both:
                item(Palette.effect, "Effect (felt)", dashed: false)
                item(Palette.plasma, "Plasma (in body)", dashed: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 1).fill(Color.white).frame(width: 2, height: 10)
                Text("Now").font(.system(size: 11)).foregroundStyle(Palette.tertiary)
            }
        }
    }

    private func item(_ color: Color, _ text: String, dashed: Bool) -> some View {
        HStack(spacing: 5) {
            Capsule()
                .fill(dashed ? color.opacity(0) : color)
                .overlay(Capsule().stroke(color, style: StrokeStyle(lineWidth: 1, dash: dashed ? [2, 2] : [])))
                .frame(width: 12, height: 3)
            Text(text).font(.system(size: 11)).foregroundStyle(Palette.tertiary)
        }
    }
}
