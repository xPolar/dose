import SwiftUI

struct LibraryView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var query = ""
    @State private var category: String?

    var body: some View {
        @Bindable var env = env
        NavigationStack(path: $env.libraryPath) {
            let catalog = env.catalog
            let _ = env.revision
            let base: [Substance] = query.isEmpty ? catalog.substances : catalog.search(query, limit: 200).compactMap {
                switch $0 {
                case .substance(let s): s
                case .family(let f): catalog.substance(named: f.parent)
                case .product(let p): catalog.substance(named: p.parent)
                }
            }
            let unique = base.reduce(into: [Substance]()) { acc, s in if !acc.contains(where: { $0.name == s.name }) { acc.append(s) } }
            let filtered = unique.filter { category == nil || $0.category == category }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: []) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Library").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.text)
                        Text("\(catalog.substances.count.formatted()) substances · data from Piru (GPL-3.0)").font(.mono(12)).foregroundStyle(Palette.tertiary)
                    }
                    .padding(.top, 10)
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(Palette.tertiary)
                        TextField("", text: $query, prompt: Text("Search name, brand, or alias").foregroundStyle(Palette.tertiary))
                            .textFieldStyle(.plain).foregroundStyle(Palette.text).autocorrectionDisabled()
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            Chip(text: "All", selected: category == nil, mono: false) { category = nil }
                            ForEach(topCategories(catalog), id: \.self) { c in
                                Chip(text: c, selected: category == c, mono: false) { category = category == c ? nil : c }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    if query.isEmpty && category == nil {
                        SectionLabel(text: "Release-aware medications").padding(.top, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(["Amphetamine", "Lisdexamfetamine", "Methylphenidate", "Bupropion", "Alprazolam"].compactMap { catalog.substance(named: $0) }.enumerated()), id: \.element.id) { i, s in
                                if i > 0 { Divider().overlay(Palette.hairline) }
                                NavigationLink(value: s.name) { LibraryRow(substance: s, forms: catalog.products(forParent: s.name).map(\.code)) }.buttonStyle(.plain)
                            }
                        }
                        .card(padding: 0)
                        SectionLabel(text: "All substances", trailing: "\(filtered.count)").padding(.top, 4)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(filtered.prefix(query.isEmpty ? 400 : 200).enumerated()), id: \.element.id) { i, s in
                            if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 14) }
                            NavigationLink(value: s.name) { LibraryRow(substance: s, forms: []) }.buttonStyle(.plain)
                        }
                    }
                    .card(padding: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .background(Palette.black)
            .navigationDestination(for: String.self) { name in
                if let s = catalog.substance(named: name) { SubstanceDetailView(substance: s) }
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
    }

    private func topCategories(_ c: Catalog) -> [String] {
        Dictionary(grouping: c.substances.filter { $0.category != "Other" }, by: \.category).sorted { $0.value.count > $1.value.count }.prefix(12).map(\.key)
    }
}

struct LibraryRow: View {
    let substance: Substance
    let forms: [String]

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(substance.title).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.text).lineLimit(1)
                Text(substance.category).font(.system(size: 12)).foregroundStyle(Palette.tertiary)
            }
            Spacer()
            let codes = Array(Set(forms)).sorted { ($0 == "IR" ? "0" : $0) < ($1 == "IR" ? "0" : $1) }
            if codes.count > 3 {
                Text("\(codes.count) forms").font(.mono(11)).foregroundStyle(Palette.xr)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Palette.xr.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            } else {
                HStack(spacing: 3) { ForEach(codes, id: \.self) { ReleaseBadge(code: $0, compact: true).fixedSize() } }
            }
            if let hl = substance.halfLifeMin {
                Text("t½ " + Fmt.minutes(hl)).font(.mono(11)).foregroundStyle(Palette.secondary)
            }
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

struct SubstanceDetailView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let substance: Substance
    @State private var routeName: String = ""

    var body: some View {
        let catalog = env.catalog
        let route = substance.route(routeName) ?? substance.primaryRoute
        let products = catalog.products(forParent: substance.name)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                #if os(macOS)
                Button { dismiss() } label: { Label("Library", systemImage: "chevron.left").font(.system(size: 13)).foregroundStyle(Palette.secondary) }.buttonStyle(.plain).padding(.top, 8)
                #endif
                VStack(alignment: .leading, spacing: 6) {
                    Text(substance.title).font(.system(size: 30, weight: .bold)).foregroundStyle(Palette.text)
                    HStack(spacing: 8) {
                        Text(substance.category).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
                        ForEach(substance.interactionClasses, id: \.self) { c in
                            Text(c).font(.mono(10)).foregroundStyle(Palette.tertiary).padding(.horizontal, 6).padding(.vertical, 2).overlay(Capsule().strokeBorder(Palette.hairline))
                        }
                    }
                    if !substance.aliases.isEmpty {
                        Text(substance.aliases.filter { $0.unicodeScalars.allSatisfy { $0.isASCII } }.prefix(10).joined(separator: " · "))
                            .font(.system(size: 12)).foregroundStyle(Palette.tertiary).lineLimit(3)
                    }
                }
                .padding(.top, 10)

                HStack(spacing: 10) {
                    metric("Half-life", substance.halfLifeMin.map { Fmt.minutes($0) } ?? "—")
                    metric("Tmax (oral)", substance.tmaxMin.map { Fmt.minutes($0) } ?? "—")
                    metric("Bioavail.", substance.bioavailability.map { "\(Int($0))%" } ?? "—")
                }

                if !products.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Release forms", trailing: "\(products.count)")
                        VStack(spacing: 0) {
                            ForEach(Array(products.enumerated()), id: \.element.id) { i, p in
                                if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) }
                                productRow(p)
                            }
                        }
                        .card(padding: 0)
                    }
                }

                if substance.routes.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(substance.routes.map(\.route), id: \.self) { r in
                                Chip(text: r.capitalized, selected: (route?.route ?? "") == r, mono: false) { routeName = r }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }

                if let route, let tiers = route.tiers {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Dosage · \(route.route)", trailing: route.doseSource)
                        DoseTierTable(tiers: tiers, unit: route.unit ?? "mg")
                    }
                }

                if let route, let phases = route.phases {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Duration · \(route.route)", trailing: route.phaseSource)
                        DurationBars(phases: phases)
                    }
                }

                let rules = InteractionChecker.rules(for: substance, catalog: catalog)
                if !rules.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Interactions", trailing: "\(rules.count)")
                        VStack(spacing: 0) {
                            ForEach(Array(rules.enumerated()), id: \.offset) { i, r in
                                if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) }
                                ruleRow(r)
                            }
                        }
                        .card(padding: 0)
                    }
                }

                if let m = substance.mechanism {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Mechanism")
                        Text(m).font(.system(size: 14)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !substance.effects.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Reported effects")
                        FlowLayout(spacing: 6) {
                            ForEach(substance.effects, id: \.self) { e in
                                Text(e).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .background(Palette.raised, in: Capsule())
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Sources")
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(substance.references, id: \.self) { r in
                            Text(r).font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                        }
                        Text("Catalog: Piru (github.com/kageroumado/piru) @ \(String(catalog.meta.commit.prefix(7))), GPL-3.0. Dose tiers via \(route?.doseSource ?? "—"), durations via \(route?.phaseSource ?? "—").")
                            .font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 14)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(Palette.black)
        .inlineTitle()
        #if os(macOS)
        .navigationBarBackButtonHidden(true)
        #endif
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.9).foregroundStyle(Palette.tertiary)
            Text(value).font(.mono(17, .semibold)).foregroundStyle(Palette.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12, radius: 14)
    }

    private func productRow(_ p: Product) -> some View {
        let curve = CurveFactory.curve(input: DoseInput(substance: substance.name, product: p.name, amount: p.strengths.first ?? 10, route: "oral", takenAt: Date(), meal: .empty), catalog: env.catalog)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(p.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.text)
                ReleaseBadge(code: p.code, compact: true)
                Spacer()
                if let curve { Text(Fmt.minutes(curve.envelope.total)).font(.mono(12)).foregroundStyle(Palette.secondary) }
            }
            if let curve {
                Text(ReleaseText.describe(product: p, profile: curve.profile, envelope: curve.envelope)).font(.system(size: 12)).foregroundStyle(Palette.tertiary)
            }
            if !p.strengths.isEmpty {
                Text((p.form?.capitalized ?? "") + " " + p.strengths.map { Fmt.amount($0) }.joined(separator: " / ") + " mg").font(.mono(11)).foregroundStyle(Palette.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func ruleRow(_ r: InteractionRule) -> some View {
        let sev = Severity(rawValue: r.severity) ?? .caution
        let color: Color = sev == .dangerous ? Palette.danger : sev == .unsafe ? Palette.unsafe : Palette.caution
        let other = substance.interactionClasses.contains(r.classA) ? r.classB : r.classA
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(sev.label.uppercased()).font(.mono(10, .semibold)).foregroundStyle(color)
                Text("with " + other).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
            }
            Text(r.note).font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

struct DoseTierTable: View {
    let tiers: [Double?]
    let unit: String

    var body: some View {
        let rows: [(String, String, Color)] = [
            ("Threshold", fmt(tiers[safe: 0] ?? nil, nil), Palette.secondary),
            ("Light", fmt(tiers[safe: 1] ?? nil, tiers[safe: 2] ?? nil), Palette.plasma),
            ("Common", fmt(tiers[safe: 3] ?? nil, tiers[safe: 4] ?? nil), Palette.effect),
            ("Strong", fmt(tiers[safe: 5] ?? nil, tiers[safe: 6] ?? nil), Palette.unsafe),
            ("Heavy", (tiers[safe: 7] ?? nil).map { Fmt.amount($0) + "+ " + unit } ?? "—", Palette.danger),
        ]
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) }
                HStack {
                    Circle().fill(r.2).frame(width: 6, height: 6)
                    Text(r.0).font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    Spacer()
                    Text(r.1).font(.mono(14, .medium)).foregroundStyle(Palette.text)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .card(padding: 0)
    }

    private func fmt(_ lo: Double?, _ hi: Double?) -> String {
        guard let lo else { return "—" }
        guard let hi, hi != lo else { return Fmt.amount(lo) + " " + unit }
        return Fmt.amount(lo) + "–" + Fmt.amount(hi) + " " + unit
    }
}

struct DurationBars: View {
    let phases: [String: [Double]]

    var body: some View {
        let order = ["onset", "comeup", "peak", "offset", "afterglow"]
        let colors: [String: Color] = ["onset": Palette.plasma.opacity(0.5), "comeup": Palette.plasma, "peak": Palette.effect, "offset": Palette.ir, "afterglow": Palette.xr.opacity(0.6)]
        let present = order.filter { phases[$0] != nil }
        let mids = present.map { k -> Double in let v = phases[k]!; return (v[0] + (v.count > 1 ? v[1] : v[0])) / 2 }
        let sum = max(mids.reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(present.enumerated()), id: \.offset) { i, k in
                        RoundedRectangle(cornerRadius: 3).fill(colors[k] ?? Palette.secondary)
                            .frame(width: max(geo.size.width * mids[i] / sum - 2, 3))
                    }
                }
            }
            .frame(height: 10)
            VStack(spacing: 6) {
                ForEach(present + (phases["total"] != nil ? ["total"] : []), id: \.self) { k in
                    HStack {
                        Circle().fill(colors[k] ?? Palette.text).frame(width: 6, height: 6)
                        Text(k == "comeup" ? "Come-up" : k.capitalized).font(.system(size: 13)).foregroundStyle(k == "total" ? Palette.text : Palette.secondary)
                        Spacer()
                        Text(Fmt.range(phases[k]!)).font(.mono(13, k == "total" ? .semibold : .regular)).foregroundStyle(Palette.text)
                    }
                }
            }
        }
        .card(padding: 14)
    }
}
