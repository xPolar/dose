import Charts
import SwiftUI
import WidgetKit

struct CurveEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct CurveProvider: TimelineProvider {
    func placeholder(in context: Context) -> CurveEntry { CurveEntry(date: .now, snapshot: nil) }

    func getSnapshot(in context: Context, completion: @escaping (CurveEntry) -> Void) {
        completion(CurveEntry(date: .now, snapshot: WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CurveEntry>) -> Void) {
        let snap = WidgetSnapshot.load()
        let now = Date()
        let entries = (0..<36).map { CurveEntry(date: now.addingTimeInterval(Double($0) * 15 * 60), snapshot: snap) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct CurveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DoseCurve", provider: CurveProvider()) { entry in
            CurveWidgetView(entry: entry)
                .containerBackground(Color.black, for: .widget)
        }
        .configurationDisplayName("Dose curve")
        .description("Live body-load curve and phase for your active dose.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CurveWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CurveEntry

    var body: some View {
        if let snap = entry.snapshot, let window = snap.window(at: entry.date) {
            let mg = snap.amount(at: entry.date)
            VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
                HStack(spacing: 5) {
                    Circle().fill(Palette.phase(window.phase)).frame(width: 6, height: 6)
                    Text(window.label.uppercased()).font(.mono(10, .semibold)).foregroundStyle(Palette.phase(window.phase))
                    Spacer(minLength: 0)
                    if family == .systemMedium {
                        Text(snap.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
                    }
                    ReleaseBadge(code: snap.code, compact: true)
                }
                HStack(alignment: .lastTextBaseline, spacing: 3) {
                    Text(WFmt.mg(mg)).font(.mono(family == .systemSmall ? 22 : 26, .semibold)).foregroundStyle(Palette.text)
                    Text("mg").font(.mono(11)).foregroundStyle(Palette.secondary)
                    Spacer(minLength: 0)
                    if family == .systemMedium, let next = window.nextAt {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(next, style: .relative).font(.mono(13, .medium)).foregroundStyle(Palette.text).multilineTextAlignment(.trailing)
                            Text(window.nextLabel + " " + WFmt.clock.string(from: next)).font(.mono(10)).foregroundStyle(Palette.tertiary)
                        }
                    }
                }
                MiniCurve(snapshot: snap, now: entry.date)
                if family == .systemSmall, let next = window.nextAt {
                    Text(window.nextLabel + " " + WFmt.clock.string(from: next)).font(.mono(10)).foregroundStyle(Palette.tertiary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle().fill(Palette.secondary).frame(width: 6, height: 6)
                    Text("CLEAR").font(.mono(10, .semibold)).foregroundStyle(Palette.secondary)
                }
                Spacer()
                Text("No active dose").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
                Text("Open Dose to log").font(.system(size: 11)).foregroundStyle(Palette.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct MiniCurve: View {
    let snapshot: WidgetSnapshot
    let now: Date

    var body: some View {
        let maxA = max(snapshot.points.map(\.amount).max() ?? 1, 0.0001)
        let maxE = max(snapshot.points.map(\.effect).max() ?? 1, 1)
        Chart {
            ForEach(snapshot.points, id: \.t) { p in
                AreaMark(x: .value("t", p.t), yStart: .value("0", 0), yEnd: .value("a", p.amount / maxA), series: .value("s", "area"))
                    .foregroundStyle(LinearGradient(colors: [Palette.plasma.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("t", p.t), y: .value("a", p.amount / maxA), series: .value("s", "plasma"))
                    .foregroundStyle(Palette.plasma)
                    .lineStyle(StrokeStyle(lineWidth: 1.4))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("t", p.t), y: .value("e", p.effect / maxE * 0.8), series: .value("s", "effect"))
                    .foregroundStyle(Palette.effect)
                    .lineStyle(StrokeStyle(lineWidth: 1.8))
                    .interpolationMethod(.monotone)
            }
            RuleMark(x: .value("now", now)).foregroundStyle(Color.white.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...1.1)
    }
}
