import SwiftData
import SwiftUI

struct LogTarget: Equatable {
    var substance: Substance
    var family: Family?
    var product: Product?

    var title: String { family?.name ?? product?.name ?? substance.title }
    var code: String? { product?.code }

    static func resolve(_ hit: SearchHit, query: String, catalog: Catalog) -> LogTarget? {
        switch hit {
        case .family(let f):
            guard let s = catalog.substance(named: f.parent) else { return nil }
            let form = catalog.preferredForm(in: f, query: query) ?? f.forms.first
            return LogTarget(substance: s, family: f, product: form.flatMap { catalog.product(named: $0.product) })
        case .product(let p):
            guard let s = catalog.substance(named: p.parent) else { return nil }
            return LogTarget(substance: s, family: catalog.family(containing: p.name), product: p)
        case .substance(let s):
            let f = catalog.family(named: s.name)
            return LogTarget(substance: s, family: f, product: f?.forms.first.flatMap { catalog.product(named: $0.product) })
        }
    }

    static func from(family: String?, product: String?, substance: String?, catalog: Catalog) -> LogTarget? {
        if let product, let p = catalog.product(named: product), let s = catalog.substance(named: p.parent) {
            let f = family.flatMap { catalog.family(named: $0) } ?? catalog.family(containing: p.name)
            return LogTarget(substance: s, family: f, product: p)
        }
        if let family, let f = catalog.family(named: family) {
            return resolve(.family(f), query: "", catalog: catalog)
        }
        if let substance, let s = catalog.substance(named: substance) {
            return resolve(.substance(s), query: "", catalog: catalog)
        }
        return nil
    }
}

struct QuickLogView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Query(sort: \DoseEntry.takenAt, order: .reverse) private var entries: [DoseEntry]
    @Query private var presets: [Preset]

    let request: QuickLogRequest

    @State private var target: LogTarget?
    @State private var query = ""
    @State private var amountText = ""
    @State private var time = AppClock.now()
    @State private var timeOffset: Int? = 0
    @State private var meal: Meal = .empty
    @State private var note = ""
    @State private var route = "oral"
    @State private var showMore = false
    @State private var savePreset = false
    @State private var loaded = false
    @FocusState private var searchFocused: Bool
    @FocusState private var amountFocused: Bool

    private var editing: DoseEntry? { request.editing }
    private var amount: Double? { Double(amountText.replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let target, query.isEmpty {
                        selected(target)
                    } else {
                        SubstanceSearchResults(query: query) { hit in
                            if let t = LogTarget.resolve(hit, query: query, catalog: env.catalog) { select(t) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            if target != nil, query.isEmpty { footer }
        }
        .background(Palette.black)
        .onAppear(perform: load)
    }

    private var header: some View {
        VStack(spacing: 12) {
            HStack {
                Text(editing == nil ? "Log dose" : "Edit dose").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
                        .frame(width: 30, height: 30).background(Palette.raised, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            if editing == nil {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(Palette.tertiary)
                TextField("", text: $query, prompt: Text("Search \(env.catalog.substances.count.formatted()) substances & brands").foregroundStyle(Palette.tertiary))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.text)
                    .focused($searchFocused)
                    .autocorrectionDisabled()
                    .onSubmit {
                        if let hit = env.catalog.search(query, limit: 1).first, let t = LogTarget.resolve(hit, query: query, catalog: env.catalog) { select(t) }
                    }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.tertiary) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(searchFocused ? Palette.hairlineStrong : Palette.hairline, lineWidth: 1))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func selected(_ t: LogTarget) -> some View {
        let curve = previewCurve(t)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.title).font(.system(size: 26, weight: .bold)).foregroundStyle(Palette.text)
                    Text([t.substance.title, t.substance.category].joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(Palette.tertiary)
                }
                Spacer()
                if editing == nil {
                    Button("Change") {
                        target = nil
                        searchFocused = true
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                    .buttonStyle(.plain)
                }
            }
            if let family = t.family, family.forms.count > 1 {
                SegmentedPills(
                    items: family.forms.map(\.code),
                    selection: Binding(get: { t.product?.code ?? family.forms[0].code }, set: { code in
                        if let form = family.forms.first(where: { $0.code == code }) { setProduct(form.product) }
                    }),
                    label: { $0 },
                    accent: { Palette.release($0) },
                    height: 48,
                    mono: true
                )
            }
            if let curve {
                HStack(spacing: 6) {
                    if let code = t.product?.code { ReleaseBadge(code: code) }
                    Text(ReleaseText.describe(product: t.product, profile: curve.profile, envelope: curve.envelope))
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(2)
                }
            }
        }
        .card(padding: 16)

        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Amount", trailing: t.product?.form.map { $0.capitalized + " strengths" })
            let chips = strengthChips(t)
            if !chips.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(chips, id: \.self) { mg in
                        Chip(text: Fmt.amount(mg), selected: amount == mg, accent: Palette.release(t.product?.code ?? "")) {
                            amountText = Fmt.amount(mg)
                            amountFocused = false
                        }
                    }
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                TextField("0", text: $amountText)
                    .textFieldStyle(.plain)
                    .font(.mono(34, .semibold))
                    .foregroundStyle(Palette.text)
                    .decimalKeyboard()
                    .focused($amountFocused)
                    .fixedSize()
                Text(t.substance.route(route)?.unit ?? t.substance.unit).font(.mono(16)).foregroundStyle(Palette.secondary)
                Spacer()
                if let tier = tierLabel(t) {
                    Text(tier.0).font(.mono(11, .medium)).foregroundStyle(tier.1)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(tier.1.opacity(0.1), in: Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(amountFocused ? Palette.hairlineStrong : Palette.hairline, lineWidth: 1))
            if t.substance.name == "Caffeine", let a = amount {
                Text("\(String(format: "%.1f", a / env.personal.body.weight)) mg/kg · t½ \(Fmt.minutes(env.personal.caffeine.halfLifeMin))\(env.personal.body.weightKg == nil ? " · default 75 kg" : "")")
                    .font(.mono(11)).foregroundStyle(Palette.tertiary).padding(.horizontal, 4)
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Taken")
            HStack(spacing: 8) {
                ForEach([0, 15, 30, 60], id: \.self) { m in
                    Chip(text: m == 0 ? "Now" : "−\(m < 60 ? "\(m)m" : "1h")", selected: timeOffset == m, mono: true) {
                        timeOffset = m
                        time = AppClock.now().addingTimeInterval(Double(-m) * 60)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Image(systemName: "clock").font(.system(size: 13)).foregroundStyle(Palette.tertiary)
                DatePicker("", selection: Binding(get: { time }, set: { time = $0; timeOffset = nil }), displayedComponents: [.date])
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .fixedSize()
                DatePicker("", selection: Binding(get: { time }, set: { time = $0; timeOffset = nil }), displayedComponents: [.hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .colorScheme(.dark)
        }

        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Stomach", trailing: mealHint(t))
            SegmentedPills(items: Meal.allCases, selection: $meal, label: { $0.label })
        }

        HStack(spacing: 10) {
            Image(systemName: "text.alignleft").font(.system(size: 13)).foregroundStyle(Palette.tertiary)
            TextField("", text: $note, prompt: Text("Add a note").foregroundStyle(Palette.tertiary), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(Palette.text)
                .lineLimit(1...4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))

        ForEach(warnings(t)) { InteractionBanner(warning: $0) }

        if let curve {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionLabel(text: "Preview")
                    Spacer()
                    Text("Clear \(Fmt.time(curve.effectEndAt))").font(.mono(11)).foregroundStyle(Palette.tertiary)
                }
                DoseChart(curves: [curve], lead: curve, start: curve.takenAt.addingTimeInterval(-30 * 60), end: curve.effectEndAt.addingTimeInterval(90 * 60), now: AppClock.now(), height: 140, showMarkers: true, interactive: false, showNowLabel: false)
            }
            .card(padding: 14)
        }

        DisclosureGroup(isExpanded: $showMore) {
            VStack(alignment: .leading, spacing: 12) {
                if t.substance.routes.count > 1 {
                    FlowLayout(spacing: 6) {
                        ForEach(t.substance.routes.map(\.route), id: \.self) { r in
                            Chip(text: r.capitalized, selected: route == r, mono: false) { route = r }
                        }
                    }
                }
                if editing == nil {
                    Toggle("Save as quick preset", isOn: $savePreset)
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.text)
                        .tint(Palette.effect)
                }
            }
            .padding(.top, 10)
        } label: {
            Text("More options").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
        }
        .tint(Palette.secondary)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
            HStack(spacing: 10) {
                if let editing {
                    Button(role: .destructive) {
                        env.delete(editing)
                        dismiss()
                    } label: {
                        Image(systemName: "trash").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.danger)
                            .frame(width: 52, height: 52)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Button(action: save) {
                    Text(saveTitle)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(amount == nil ? Color.white.opacity(0.3) : Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(amount == nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Palette.black)
    }

    private var saveTitle: String {
        guard let target, let amount else { return "Enter an amount" }
        if editing != nil { return "Save changes" }
        let unit = target.substance.route(route)?.unit ?? target.substance.unit
        let name = [target.family?.name ?? target.product?.name ?? target.substance.title, target.family.map { _ in target.product?.code ?? "" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        return "Log \(Fmt.amount(amount)) \(unit) · \(name)"
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let catalog = env.catalog
        if let e = editing {
            target = LogTarget.from(family: nil, product: e.product, substance: e.substance, catalog: catalog)
            amountText = Fmt.amount(e.amount)
            time = e.takenAt
            timeOffset = nil
            meal = e.meal
            note = e.note
            route = e.route
            return
        }
        if let t = LogTarget.from(family: request.family, product: request.product, substance: request.substance, catalog: catalog) {
            select(t)
            if let a = request.amount { amountText = Fmt.amount(a) }
        } else {
            searchFocused = true
        }
    }

    private func select(_ t: LogTarget) {
        target = t
        query = ""
        searchFocused = false
        route = t.substance.defaultRoute
        if let last = entries.first(where: { $0.substance == t.substance.name && $0.product == t.product?.name }) {
            amountText = Fmt.amount(last.amount)
        } else if amountText.isEmpty || !(strengthChips(t).contains(amount ?? -1)) {
            amountText = ""
        }
    }

    private func setProduct(_ name: String) {
        guard var t = target, let p = env.catalog.product(named: name) else { return }
        t.product = p
        target = t
        if let a = amount, !p.strengths.isEmpty, !p.strengths.contains(a) {
            amountText = ""
        }
        if amountText.isEmpty, let last = entries.first(where: { $0.product == name }) {
            amountText = Fmt.amount(last.amount)
        }
    }

    private func strengthChips(_ t: LogTarget) -> [Double] {
        if let p = t.product, !p.strengths.isEmpty { return p.strengths }
        guard let tiers = t.substance.route(route)?.tiers ?? t.substance.primaryRoute?.tiers else { return [] }
        let raw = [tiers[safe: 1], tiers[safe: 3], t.substance.route(route)?.commonMid, tiers[safe: 4], tiers[safe: 5]].compactMap { $0 ?? nil }
        return Array(Set(raw.map { ($0 * 100).rounded() / 100 })).sorted()
    }

    private func tierLabel(_ t: LogTarget) -> (String, Color)? {
        guard let a = amount, let tiers = env.personal.scaled(tiers: t.substance.route(route)?.tiers, for: t.substance.name), tiers.count >= 8 else { return nil }
        if let heavy = tiers[7], a >= heavy { return ("HEAVY", Palette.danger) }
        if let s = tiers[5], a >= s { return ("STRONG", Palette.unsafe) }
        if let c = tiers[3], a >= c { return ("COMMON", Palette.effect) }
        if let l = tiers[1], a >= l { return ("LIGHT", Palette.plasma) }
        if let th = tiers[0], a >= th { return ("THRESHOLD", Palette.secondary) }
        return nil
    }

    private func mealHint(_ t: LogTarget) -> String? {
        guard route == "oral" else { return nil }
        let d = env.catalog.foodDelay(substance: t.substance.name, product: t.product?.name)
        let delay = meal.delay(full: d)
        return delay > 0 ? "+\(Fmt.minutes(delay)) onset" : nil
    }

    private func previewCurve(_ t: LogTarget) -> DoseCurve? {
        CurveFactory.curve(input: DoseInput(substance: t.substance.name, product: t.product?.name, amount: amount ?? (strengthChips(t).first ?? 10), route: route, takenAt: time, meal: meal), catalog: env.catalog, personal: env.personal)
    }

    private func warnings(_ t: LogTarget) -> [InteractionWarning] {
        let now = AppClock.now()
        let active = env.curves(for: entries.filter { $0.takenAt > now.addingTimeInterval(-48 * 3600) && $0.id != editing?.id }).filter { $0.isActive(at: now) }
        let names = Set(active.map(\.substance.name)).subtracting([t.substance.name])
        return names.compactMap { InteractionChecker.check(t.substance.name, $0, catalog: env.catalog) }.sorted { $0.severity > $1.severity }
    }

    private func save() {
        guard let target, let amount else { return }
        let unit = target.substance.route(route)?.unit ?? target.substance.unit
        if let e = editing {
            e.substance = target.substance.name
            e.product = target.product?.name
            e.releaseCode = target.product?.code
            e.amount = amount
            e.unit = unit
            e.takenAt = time
            e.meal = meal
            e.note = note
            e.route = route
            try? ctx.save()
            env.refreshSystemSurfaces()
        } else {
            env.log(substance: target.substance.name, product: target.product?.name, releaseCode: target.product?.code, amount: amount, unit: unit, route: route, at: time, meal: meal, note: note)
            if savePreset {
                ctx.insert(Preset(title: target.family?.name ?? target.product?.name ?? target.substance.title, substance: target.substance.name, product: target.product?.name, releaseCode: target.product?.code, amount: amount, unit: unit, route: route, meal: meal, order: presets.count))
                try? ctx.save()
            }
        }
        dismiss()
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

struct SubstanceSearchResults: View {
    @Environment(AppEnvironment.self) private var env
    @Query(sort: \DoseEntry.takenAt, order: .reverse) private var entries: [DoseEntry]
    let query: String
    let onSelect: (SearchHit) -> Void

    var body: some View {
        let catalog = env.catalog
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                let recent = recentHits()
                if !recent.isEmpty {
                    SectionLabel(text: "Recent")
                    list(recent)
                }
                SectionLabel(text: "Release-aware").padding(.top, 6)
                list(["Adderall", "Vyvanse", "Ritalin", "Concerta", "Focalin", "Dexedrine", "Mydayis", "Wellbutrin", "Xanax"].compactMap { catalog.family(named: $0).map(SearchHit.family) })
            }
        } else {
            let hits = catalog.search(query)
            if hits.isEmpty {
                Text("No match for “\(query)”").font(.system(size: 14)).foregroundStyle(Palette.tertiary).frame(maxWidth: .infinity).padding(.top, 40)
            } else {
                list(hits)
            }
        }
    }

    private func recentHits() -> [SearchHit] {
        var seen = Set<String>()
        var out: [SearchHit] = []
        for e in entries {
            let key = e.product ?? e.substance
            guard seen.insert(key).inserted else { continue }
            if let p = e.product, let fam = env.catalog.family(containing: p) {
                if !out.contains(.family(fam)) { out.append(.family(fam)) }
            } else if let s = env.catalog.substance(named: e.substance) {
                out.append(.substance(s))
            }
            if out.count >= 4 { break }
        }
        return out
    }

    private func list(_ hits: [SearchHit]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(hits.enumerated()), id: \.element.id) { i, hit in
                if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 14) }
                Button { onSelect(hit) } label: { row(hit) }.buttonStyle(.plain)
            }
        }
        .card(padding: 0)
    }

    private func row(_ hit: SearchHit) -> some View {
        let (title, subtitle, codes): (String, String, [String]) = {
            switch hit {
            case .family(let f): return (f.name, f.parent + " · " + (env.catalog.substance(named: f.parent)?.category ?? ""), f.forms.map(\.code))
            case .product(let p): return (p.name, p.parent, [p.code])
            case .substance(let s): return (s.title, s.category + (s.halfLifeMin.map { " · t½ " + Fmt.minutes($0) } ?? ""), [])
            }
        }()
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.text)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Palette.tertiary).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(codes, id: \.self) { ReleaseBadge(code: $0, compact: true) }
            }
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
