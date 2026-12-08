import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(AppEnvironment.self) private var env
    @Query(sort: \DoseEntry.takenAt, order: .reverse) private var entries: [DoseEntry]
    @Query(sort: \Preset.order) private var presets: [Preset]
    @State private var editing: DoseEntry?
    @State private var focus: String?
    @AppStorage("chartMode") private var chartModeRaw = ChartMode.effect.rawValue

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let now = AppClock.now()
            let _ = env.revision
            let recent = entries.filter { $0.takenAt > now.addingTimeInterval(-48 * 3600) && $0.takenAt <= now.addingTimeInterval(24 * 3600) }
            let curves = env.curves(for: recent)
            let lead = SystemSurfaces.lead(curves, now: now)
            let todays = entries.filter { Calendar.current.isDate($0.takenAt, inSameDayAs: now) }
            let earlier = entries.filter { !Calendar.current.isDate($0.takenAt, inSameDayAs: now) && $0.takenAt < now }.prefix(12)
            let window = chartWindow(curves: curves, todays: todays, now: now)
            let active = curves.filter { $0.isActive(at: now) }
            let warnings = InteractionChecker.check(active.map(\.substance.name), catalog: env.catalog)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(now: now)
                    StatusCard(lead: lead, curves: curves, now: now, personal: env.personal)
                    let visible = curves.filter { $0.takenAt < window.1 && $0.clearAt > window.0 }
                    let names = substanceOrder(visible, lead: lead)
                    let focused = focus.flatMap { names.contains($0) ? $0 : nil } ?? names.first
                    chartCard(curves: visible.filter { $0.substance.name == focused }, lead: lead?.substance.name == focused ? lead : visible.filter { $0.substance.name == focused }.max { $0.takenAt < $1.takenAt }, window: window, now: now, names: names, focused: focused)
                    ForEach(warnings) { InteractionBanner(warning: $0) }
                    QuickDock(presets: presets)
                    feed(title: "Today", entries: Array(todays), curves: curves, now: now)
                    if !earlier.isEmpty {
                        feed(title: "Earlier", entries: Array(earlier), curves: curves, now: now)
                    }
                    Text("Estimates from published pharmacokinetics. Not medical advice.")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .background(Palette.black)
        }
        .sheet(item: $editing) { entry in
            QuickLogView(request: QuickLogRequest(editing: entry))
                .environment(env)
                .presentationBackground(Palette.black)
                #if os(macOS)
                .frame(minWidth: 420, idealWidth: 440, minHeight: 860)
                #endif
        }
    }

    private func header(now: Date) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Today").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.text)
                Text(Fmt.dayHeader.string(from: now)).font(.mono(12)).foregroundStyle(Palette.tertiary)
            }
            Spacer()
            Button {
                env.sheet = .pen
            } label: {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.effect)
                    .frame(width: 34, height: 34)
                    .background(Palette.raised, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Weed pen")
            Button {
                env.quickLog = QuickLogRequest()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 34, height: 34)
                    .background(Color.white, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log dose")
        }
        .padding(.top, 10)
    }

    private func chartWindow(curves: [DoseCurve], todays: [DoseEntry], now: Date) -> (Date, Date) {
        let cal = Calendar.current
        let dayStart = cal.date(bySettingHour: 6, minute: 0, second: 0, of: now)!
        let first = todays.map(\.takenAt).min()
        let start = min(first.map { $0.addingTimeInterval(-45 * 60) } ?? now.addingTimeInterval(-3 * 3600), dayStart, now.addingTimeInterval(-3 * 3600))
        let lastEnd = curves.filter { Calendar.current.isDate($0.takenAt, inSameDayAs: now) || $0.isActive(at: now) }.map(\.effectEndAt).max()
        let end = max(lastEnd.map { $0.addingTimeInterval(75 * 60) } ?? now.addingTimeInterval(4 * 3600), now.addingTimeInterval(4 * 3600))
        return (start, min(end, start.addingTimeInterval(22 * 3600)))
    }

    private func substanceOrder(_ curves: [DoseCurve], lead: DoseCurve?) -> [String] {
        var out: [String] = []
        if let lead { out.append(lead.substance.name) }
        for c in curves.sorted(by: { $0.takenAt > $1.takenAt }) where !out.contains(c.substance.name) { out.append(c.substance.name) }
        return out
    }

    private func chartCard(curves: [DoseCurve], lead: DoseCurve?, window: (Date, Date), now: Date, names: [String], focused: String?) -> some View {
        let mode = ChartMode(rawValue: chartModeRaw) ?? .effect
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if names.count > 1 {
                    Menu {
                        ForEach(names, id: \.self) { n in
                            Button(n) { withAnimation(.snappy) { focus = n } }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(focused ?? "").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.tertiary)
                        }
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .fixedSize()
                } else {
                    Text(focused ?? "Curve").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text)
                }
                Spacer(minLength: 8)
                ModeToggle(mode: Binding(get: { mode }, set: { m in withAnimation(.snappy) { chartModeRaw = m.rawValue } }))
            }
            if curves.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "waveform.path").font(.system(size: 22)).foregroundStyle(Palette.tertiary)
                    Text("Log a dose to see its curve").font(.system(size: 13)).foregroundStyle(Palette.tertiary)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                DoseChart(curves: curves, lead: lead, start: window.0, end: window.1, now: now, mode: mode, initialSelection: env.scrubAt)
                ChartLegend(mode: mode, showBeads: curves.contains { $0.componentCount > 1 })
            }
        }
        .card(padding: 14)
    }

    private func feed(title: String, entries: [DoseEntry], curves: [DoseCurve], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title, trailing: entries.isEmpty ? nil : "\(entries.count)")
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                if entries.isEmpty {
                    Text("Nothing logged yet")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                    if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 76) }
                    DoseRow(entry: entry, curve: curves.first { $0.id == entry.id }, now: now)
                        .contentShape(Rectangle())
                        .onTapGesture { editing = entry }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { editing = entry }
                            Button("Log again now", systemImage: "arrow.clockwise") {
                                env.log(substance: entry.substance, product: entry.product, releaseCode: entry.releaseCode, amount: entry.amount, unit: entry.unit, route: entry.route, at: AppClock.now(), meal: entry.meal)
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) { env.delete(entry) }
                        }
                }
            }
            .card(padding: 0)
        }
    }
}

struct StatusCard: View {
    let lead: DoseCurve?
    let curves: [DoseCurve]
    let now: Date
    var personal: Personal = .standard

    var body: some View {
        if let lead {
            let phase = lead.phase(at: now)
            let same = curves.filter { $0.substance.name == lead.substance.name }
            let alcohol = lead.substance.name == "Alcohol"
            let mg = alcohol
                ? Alcohol.bodyGrams(doses: same.filter { $0.takenAt <= now }.map { ($0.amount, $0.takenAt.addingTimeInterval($0.mealDelay * 60)) }, at: now, body: personal.body)
                : same.reduce(0) { $0 + $1.amount(at: now) }
            let thc = CurveFactory.cannabinoids.contains(lead.substance.name)
            let unit = alcohol ? "g" : "mg"
            let next = nextEvent(lead, phase: phase)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    PhasePill(phase: phase)
                    Spacer()
                    Text(lead.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
                    ReleaseBadge(code: lead.code)
                    Text(lead.isPenHit ? "\(same.filter { $0.isPenHit && $0.takenAt <= now && $0.isActive(at: now) }.count) hits" : Fmt.amount(lead.amount) + " " + lead.unit).font(.mono(13)).foregroundStyle(Palette.secondary)
                }
                HStack(alignment: .lastTextBaseline, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .lastTextBaseline, spacing: 4) {
                            Text(thc ? Vape.rangeLabel(mg) : Fmt.mgInBody(mg)).font(.mono(40, .semibold)).foregroundStyle(Palette.text).contentTransition(.numericText())
                            Text(unit).font(.mono(15)).foregroundStyle(Palette.secondary)
                        }
                        if alcohol {
                            Text("est. BAC \(String(format: "%.3f", Alcohol.bac(grams: mg, body: personal.body)))% · \(Alcohol.distribution(personal.body).method.rawValue)").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                        } else {
                            Text(thc ? "est. absorbed thc active" : "est. \(lead.substance.name.lowercased()) in body").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                        }
                    }
                    Spacer()
                    if let next {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(Fmt.countdown(next.1.timeIntervalSince(now))).font(.mono(22, .medium)).foregroundStyle(Palette.text)
                            Text("\(next.0) · \(Fmt.time(next.1))").font(.mono(12)).foregroundStyle(Palette.tertiary)
                        }
                    }
                }
                PhaseTrack(lead: lead, now: now)
            }
            .card(padding: 16)
        } else {
            HStack(spacing: 12) {
                Circle().fill(Palette.secondary).frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Clear").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                    Text("No active doses").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                }
                Spacer()
            }
            .card(padding: 16)
        }
    }

    private func nextEvent(_ c: DoseCurve, phase: DosePhase) -> (String, Date)? {
        switch phase {
        case .scheduled, .onset: ("Coming up", c.onsetAt)
        case .comeup: ("Peak", c.peakAt)
        case .peak: ("Wears off", c.wearOffAt)
        case .wearingOff: ("Clear", c.effectEndAt)
        case .lingering: ("Plasma clear", c.clearAt)
        case .clear: nil
        }
    }
}

struct PhasePill: View {
    let phase: DosePhase

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Palette.phase(phase.rawValue)).frame(width: 7, height: 7)
                .shadow(color: Palette.phase(phase.rawValue).opacity(0.8), radius: 4)
            Text(phase.label.uppercased()).font(.mono(11, .semibold)).tracking(0.8).foregroundStyle(Palette.phase(phase.rawValue))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Palette.phase(phase.rawValue).opacity(0.10), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.phase(phase.rawValue).opacity(0.3), lineWidth: 0.5))
    }
}

struct PhaseTrack: View {
    let lead: DoseCurve
    let now: Date

    var body: some View {
        let start = lead.takenAt
        let end = lead.effectEndAt
        let total = end.timeIntervalSince(start)
        let segments: [(Date, Date, Color)] = [
            (start, lead.onsetAt, Palette.plasma.opacity(0.35)),
            (lead.onsetAt, lead.peakStartAt, Palette.plasma),
            (lead.peakStartAt, lead.wearOffAt, Palette.effect),
            (lead.wearOffAt, end, Palette.ir),
        ]
        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        ForEach(Array(segments.enumerated()), id: \.offset) { _, s in
                            Capsule().fill(s.2.opacity(0.85))
                                .frame(width: max(geo.size.width * s.1.timeIntervalSince(s.0) / total - 2, 2))
                        }
                    }
                    let f = min(max(now.timeIntervalSince(start) / total, 0), 1)
                    Circle().fill(Color.white).frame(width: 9, height: 9)
                        .shadow(color: .white.opacity(0.6), radius: 4)
                        .offset(x: geo.size.width * f - 4.5)
                }
            }
            .frame(height: 9)
            HStack {
                Text(Fmt.time(start)).font(.mono(10)).foregroundStyle(Palette.tertiary)
                Spacer()
                Text("Peak " + Fmt.time(lead.peakAt)).font(.mono(10)).foregroundStyle(Palette.tertiary)
                Spacer()
                Text("Clear " + Fmt.time(end)).font(.mono(10)).foregroundStyle(Palette.tertiary)
            }
        }
    }
}

struct QuickDock: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var ctx
    let presets: [Preset]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Quick log", trailing: "1 tap").padding(.horizontal, 4)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Button {
                        env.logPen()
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text("Pen +1").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text)
                                ReleaseBadge(code: Vape.code, compact: true)
                            }
                            Text("normal hit").font(.mono(13)).foregroundStyle(Palette.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .frame(minWidth: 112, alignment: .leading)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1, style: .continuous).fill(Palette.effect).frame(width: 2, height: 22)
                        }
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        ForEach(PuffSize.allCases) { s in
                            Button("\(s.label) hit", systemImage: "leaf") { env.logPen(size: s) }
                        }
                        Button("Pen logger…", systemImage: "slider.horizontal.3") { env.sheet = .pen }
                    }
                    ForEach(presets) { p in
                        Button {
                            env.log(substance: p.substance, product: p.product, releaseCode: p.releaseCode, amount: p.amount, unit: p.unit, route: p.route, at: AppClock.now(), meal: p.meal)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(p.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text)
                                    if let code = p.releaseCode { ReleaseBadge(code: code, compact: true) }
                                }
                                Text(Fmt.amount(p.amount) + " " + p.unit).font(.mono(13)).foregroundStyle(Palette.secondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .frame(minWidth: 112, alignment: .leading)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 1, style: .continuous).fill(Palette.release(p.releaseCode ?? "")).frame(width: 2, height: 22).offset(x: 0)
                            }
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Log with options…", systemImage: "slider.horizontal.3") {
                                env.quickLog = QuickLogRequest(family: env.catalog.family(containing: p.product ?? "")?.name, product: p.product, substance: p.substance, amount: p.amount)
                            }
                            Button("Remove preset", systemImage: "trash", role: .destructive) {
                                ctx.delete(p)
                                try? ctx.save()
                            }
                        }
                    }
                    Button {
                        env.quickLog = QuickLogRequest()
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                            Text("Other").font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 72, height: 60)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                    .buttonStyle(.plain)
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

struct DoseRow: View {
    let entry: DoseEntry
    let curve: DoseCurve?
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(Fmt.time(entry.takenAt))
                .font(.mono(12))
                .foregroundStyle(Palette.secondary)
                .frame(width: 64, alignment: .leading)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(entry.title).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.text)
                    if let code = entry.releaseCode { ReleaseBadge(code: code, compact: true) }
                }
                HStack(spacing: 6) {
                    if let curve {
                        let phase = curve.phase(at: now)
                        Circle().fill(Palette.phase(phase.rawValue)).frame(width: 5, height: 5)
                        Text(phase.label).font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                        Text("·").foregroundStyle(Palette.tertiary)
                    }
                    if entry.isPenHit {
                        Image(systemName: "leaf").font(.system(size: 10)).foregroundStyle(Palette.tertiary)
                        Text("\(Fmt.amount((entry.puffs * 10).rounded() / 10)) puff\(entry.puffs == 1 ? "" : "s")").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                    } else {
                        Image(systemName: mealIcon).font(.system(size: 10)).foregroundStyle(Palette.tertiary)
                        Text(entry.meal.label).font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                    }
                }
                if !entry.note.isEmpty {
                    Text(entry.note).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Text((entry.isPenHit ? Vape.approx(entry.amount) : Fmt.amount(entry.amount)) + " " + entry.unit)
                .font(.mono(14, .medium))
                .foregroundStyle(Palette.text)
                .padding(.top, 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var mealIcon: String {
        switch entry.meal {
        case .empty: "circle"
        case .light: "circle.lefthalf.filled"
        case .full: "circle.fill"
        }
    }
}

struct InteractionBanner: View {
    let warning: InteractionWarning

    var color: Color {
        switch warning.severity {
        case .caution: Palette.caution
        case .unsafe: Palette.unsafe
        case .dangerous: Palette.danger
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(warning.severity.label.uppercased()).font(.mono(10, .semibold)).tracking(0.8).foregroundStyle(color)
                    Text("\(warning.substanceA) + \(warning.substanceB)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text)
                }
                Text(warning.note).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(color.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color.opacity(0.22), lineWidth: 1))
    }
}

struct ModeToggle: View {
    @Binding var mode: ChartMode
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ChartMode.allCases, id: \.self) { m in
                let on = m == mode
                Button { mode = m } label: {
                    Text(m.label)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.black : Palette.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background {
                            if on { Capsule().fill(Color.white).matchedGeometryEffect(id: "mode", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Palette.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .fixedSize()
    }
}
