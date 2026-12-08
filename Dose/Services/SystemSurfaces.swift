import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

enum SystemSurfaces {
    static func lead(_ curves: [DoseCurve], now: Date) -> DoseCurve? {
        curves.filter { $0.isActive(at: now) && $0.phase(at: now) != .lingering }.max { $0.takenAt < $1.takenAt }
            ?? curves.filter { $0.isActive(at: now) }.max { $0.takenAt < $1.takenAt }
    }

    static func snapshot(curves: [DoseCurve], now: Date) -> WidgetSnapshot? {
        guard let lead = lead(curves, now: now) else { return nil }
        let relevant = curves.filter { $0.substance.name == lead.substance.name }
        let start = min(lead.takenAt, now.addingTimeInterval(-2 * 3600))
        let end = max(lead.effectEndAt, now.addingTimeInterval(6 * 3600)).addingTimeInterval(3600)
        let pts = Timeline.sample(relevant, from: start, to: end, step: 600).map { WidgetSnapshot.Point(t: $0.date, amount: $0.amount, effect: $0.effect) }
        let bounds: [(DosePhase, Date, Date, String, Date?)] = [
            (.onset, lead.takenAt, lead.onsetAt, "Coming up", lead.onsetAt),
            (.comeup, lead.onsetAt, lead.peakStartAt, "Peak", lead.peakAt),
            (.peak, lead.peakStartAt, lead.wearOffAt, "Wears off", lead.wearOffAt),
            (.wearingOff, lead.wearOffAt, lead.effectEndAt, "Clear", lead.effectEndAt),
            (.lingering, lead.effectEndAt, lead.clearAt, "Plasma clear", lead.clearAt),
        ]
        return WidgetSnapshot(
            generatedAt: now,
            title: lead.title,
            code: lead.code,
            doseLabel: Fmt.amount(lead.amount) + " " + lead.unit,
            points: pts,
            markers: [
                .init(label: "Onset", t: lead.onsetAt),
                .init(label: "Peak", t: lead.peakAt),
                .init(label: "Wearing off", t: lead.wearOffAt),
                .init(label: "Clear", t: lead.effectEndAt),
            ],
            phases: bounds.map { .init(phase: $0.0.rawValue, label: $0.0.label, start: $0.1, end: $0.2, nextLabel: $0.3, nextAt: $0.4) }
        )
    }

    @MainActor
    static func publish(curves: [DoseCurve], now: Date, cartNames: [UUID: String] = [:]) async {
        let snap = snapshot(curves: curves, now: now)
        #if os(iOS)
        if let snap { snap.save() } else if let url = WidgetSnapshot.url { try? FileManager.default.removeItem(at: url) }
        WidgetCenter.shared.reloadAllTimelines()
        await LiveActivities.sync(lead: lead(curves, now: now), curves: curves, now: now, cartNames: cartNames)
        #endif
    }

    static func penSession(_ curves: [DoseCurve], lead: DoseCurve, now: Date) -> [DoseCurve] {
        guard let cartID = lead.cartID else { return [] }
        let hits = curves.filter { $0.cartID == cartID && $0.takenAt <= now }.sorted { $0.takenAt > $1.takenAt }
        var session: [DoseCurve] = []
        for hit in hits {
            if let last = session.last, hit.effectEndAt < last.takenAt { break }
            session.append(hit)
        }
        return session.reversed()
    }
}

#if canImport(ActivityKit) && os(iOS)
@MainActor
enum LiveActivities {
    static func content(lead: DoseCurve, curves: [DoseCurve], now: Date, cartNames: [UUID: String] = [:]) -> (DoseActivityAttributes, DoseActivityAttributes.ContentState) {
        let session = SystemSurfaces.penSession(curves, lead: lead, now: now)
        let phase = lead.phase(at: now)
        let next: (String, Date?) = switch phase {
        case .scheduled, .onset: ("Coming up", lead.onsetAt)
        case .comeup: ("Peak", lead.peakAt)
        case .peak: ("Wears off", lead.wearOffAt)
        case .wearingOff: ("Clear", lead.effectEndAt)
        case .lingering, .clear: ("Plasma clear", lead.clearAt)
        }
        let same = curves.filter { $0.substance.name == lead.substance.name }
        let mg = same.reduce(0) { $0 + $1.amount(at: now) }
        let start = session.first?.takenAt ?? lead.takenAt
        let end = lead.effectEndAt.addingTimeInterval(20 * 60)
        let n = 56
        let raw = (0..<n).map { i -> Double in
            let t = start.addingTimeInterval(end.timeIntervalSince(start) * Double(i) / Double(n - 1))
            return same.reduce(0) { $0 + $1.effect(at: t) }
        }
        let top = max(raw.max() ?? 1, 1e-6)
        let curve = raw.map { (($0 / top) * 0.92 * 1000).rounded() / 1000 }
        let state = DoseActivityAttributes.ContentState(
            phase: phase.rawValue, phaseLabel: phase.label, nextLabel: next.0, nextAt: next.1,
            nextIcon: ActivityFormat.icon(for: next.0), endAt: lead.effectEndAt, mgInBody: mg,
            effect: lead.effect(at: now), updatedAt: now, curve: curve, curveStart: start, curveEnd: end,
            estimate: lead.isPenHit ? true : nil,
            detail: session.isEmpty ? nil : "\(session.count) hit\(session.count == 1 ? "" : "s") · \(Vape.approx(session.reduce(0) { $0 + $1.amount })) mg"
        )
        let title = lead.cartID.flatMap { cartNames[$0] } ?? lead.title
        let attrs = DoseActivityAttributes(title: title, code: lead.code, doseLabel: Fmt.amount(lead.amount) + " " + lead.unit, takenAt: start, cartID: lead.cartID?.uuidString)
        return (attrs, state)
    }

    private static var running: Task<Void, Never>?

    static func sync(lead: DoseCurve?, curves: [DoseCurve], now: Date, cartNames: [UUID: String] = [:]) async {
        let previous = running
        let task = Task { @MainActor in
            await previous?.value
            await apply(lead: lead, curves: curves, now: now, cartNames: cartNames)
        }
        running = task
        await task.value
    }

    private static func apply(lead: DoseCurve?, curves: [DoseCurve], now: Date, cartNames: [UUID: String]) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let existing = Activity<DoseActivityAttributes>.activities.map(\.id)
        guard let lead else {
            await end(existing)
            return
        }
        let (attrs, state) = content(lead: lead, curves: curves, now: now, cartNames: cartNames)
        let content = ActivityContent(state: state, staleDate: lead.nextPhaseChange(after: now))
        let match = Activity<DoseActivityAttributes>.activities.first { a in
            if let cartID = attrs.cartID { return a.attributes.cartID == cartID }
            return a.attributes.takenAt == attrs.takenAt && a.attributes.title == attrs.title
        }?.id
        if let match {
            await update(match, content)
            await end(existing.filter { $0 != match })
            return
        }
        _ = try? Activity.request(attributes: attrs, content: content)
        await end(existing)
    }

    nonisolated private static func update(_ id: String, _ content: ActivityContent<DoseActivityAttributes.ContentState>) async {
        await Activity<DoseActivityAttributes>.activities.first { $0.id == id }?.update(content)
    }

    nonisolated private static func end(_ ids: [String]) async {
        for a in Activity<DoseActivityAttributes>.activities where ids.contains(a.id) {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }
}
#endif
