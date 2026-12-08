import SwiftData
import SwiftUI

struct RoutinesView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @Query(sort: \DoseEntry.takenAt, order: .reverse) private var entries: [DoseEntry]
    @State private var editing: Routine?
    @State private var creating = false
    @State private var refilling: Routine?

    var body: some View {
        let now = AppClock.now()
        let _ = env.revision
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Routines").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.text)
                        Text("Schedule · stock · reminders").font(.mono(12)).foregroundStyle(Palette.tertiary)
                    }
                    Spacer()
                    Button { creating = true } label: {
                        Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(.black)
                            .frame(width: 34, height: 34).background(Color.white, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 10)

                summary(now: now)

                if routines.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "calendar.badge.clock").font(.system(size: 26)).foregroundStyle(Palette.tertiary)
                        Text("No routines yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                        Text("Add your daily meds to get reminders and a stock countdown.").font(.system(size: 13)).foregroundStyle(Palette.tertiary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .card(padding: 28)
                }
                ForEach(routines) { r in
                    RoutineCard(routine: r, takenToday: takenToday(r, now: now), onTake: { take(r) }, onRefill: { refilling = r })
                        .contentShape(Rectangle())
                        .onTapGesture { editing = r }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(Palette.black)
        .sheet(isPresented: $creating) {
            RoutineEditor(routine: nil).environment(env).presentationBackground(Palette.black)
        }
        .sheet(item: $editing) { r in
            RoutineEditor(routine: r).environment(env).presentationBackground(Palette.black)
        }
        .sheet(item: $refilling) { r in
            RefillSheet(routine: r).environment(env).presentationDetents([.height(320)]).presentationBackground(Palette.black)
        }
    }

    private func summary(now: Date) -> some View {
        let todayMinutes = Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now)
        let weekday = Calendar.current.component(.weekday, from: now)
        let upcoming = routines.filter { $0.enabled && $0.weekdays.contains(weekday) }
            .flatMap { r in r.timesMinutes.map { (r, $0) } }
            .filter { $0.1 >= todayMinutes }
            .sorted { $0.1 < $1.1 }
        let low = routines.filter(\.isLow).count
        return HStack(spacing: 10) {
            stat(title: "Next dose", value: upcoming.first.map { Fmt.timeOfDay($0.1) } ?? "—", detail: upcoming.first.map { $0.0.title } ?? "Done for today")
            stat(title: "Low supply", value: "\(low)", detail: low == 0 ? "All stocked" : "Refill soon", accent: low > 0 ? Palette.danger : nil)
        }
    }

    private func stat(title: String, value: String, detail: String, accent: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1).foregroundStyle(Palette.tertiary)
            Text(value).font(.mono(22, .semibold)).foregroundStyle(accent ?? Palette.text)
            Text(detail).font(.system(size: 12)).foregroundStyle(Palette.tertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private func takenToday(_ r: Routine, now: Date) -> Int {
        entries.filter { Calendar.current.isDate($0.takenAt, inSameDayAs: now) && r.matches($0) }.count
    }

    private func take(_ r: Routine) {
        env.log(substance: r.substance, product: r.product, releaseCode: r.releaseCode, amount: r.amount, unit: r.unit, route: r.route, at: AppClock.now(), meal: .empty, routine: r)
    }
}

struct RoutineCard: View {
    let routine: Routine
    let takenToday: Int
    let onTake: () -> Void
    let onRefill: () -> Void

    var body: some View {
        let r = routine
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(r.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
                        if let code = r.releaseCode { ReleaseBadge(code: code) }
                        if !r.enabled { Text("PAUSED").font(.mono(9, .semibold)).foregroundStyle(Palette.tertiary) }
                    }
                    Text(Fmt.amount(r.amount) + " " + r.unit + " · " + days(r.weekdays)).font(.mono(12)).foregroundStyle(Palette.secondary)
                }
                Spacer()
                Button(action: onTake) {
                    HStack(spacing: 5) {
                        Image(systemName: takenToday >= r.timesMinutes.count ? "checkmark" : "plus").font(.system(size: 11, weight: .bold))
                        Text(takenToday >= r.timesMinutes.count ? "Taken" : "Take").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(takenToday >= r.timesMinutes.count ? Palette.effect : .black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(takenToday >= r.timesMinutes.count ? Palette.effect.opacity(0.12) : Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 6) {
                ForEach(r.timesMinutes.sorted(), id: \.self) { m in
                    HStack(spacing: 4) {
                        Image(systemName: r.remind ? "bell.fill" : "bell.slash").font(.system(size: 9))
                        Text(Fmt.timeOfDay(m)).font(.mono(12))
                    }
                    .foregroundStyle(Palette.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Palette.raised, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                }
            }
            StockBar(routine: r, onRefill: onRefill)
        }
        .card(padding: 16)
    }

    private func days(_ d: [Int]) -> String {
        if d.count == 7 { return "Daily" }
        if Set(d) == [2, 3, 4, 5, 6] { return "Weekdays" }
        let names = Calendar.current.veryShortWeekdaySymbols
        return d.sorted().map { names[$0 - 1] }.joined(separator: " ")
    }
}

struct StockBar: View {
    let routine: Routine
    let onRefill: () -> Void

    var body: some View {
        let r = routine
        let unitName = r.unitStrength > 0 ? (r.stock == 1 ? "unit" : "units") : "doses"
        let fraction = min(r.daysLeft / 30, 1)
        let color = r.isLow ? Palette.danger : r.daysLeft < r.lowStockDays * 2 ? Palette.caution : Palette.effect
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.amount(r.stock)).font(.mono(15, .semibold)).foregroundStyle(Palette.text)
                Text(unitName + (r.unitStrength > 0 ? " × \(Fmt.amount(r.unitStrength)) \(r.unit)" : "")).font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                Spacer()
                if r.isLow {
                    Text("LOW").font(.mono(10, .bold)).tracking(0.8).foregroundStyle(Palette.danger)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Palette.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                }
                Text("\(Int(r.daysLeft.rounded(.down))) days left").font(.mono(12)).foregroundStyle(color)
                Button("Refill", action: onRefill).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.plasma).buttonStyle(.plain)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.raised)
                    Capsule().fill(color).frame(width: max(geo.size.width * fraction, 4))
                }
            }
            .frame(height: 4)
        }
    }
}

struct RefillSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    let routine: Routine
    @State private var count = "30"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Refill \(routine.title)").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
            FlowLayout {
                ForEach([30, 60, 90], id: \.self) { n in
                    Chip(text: "+\(n)", selected: count == "\(n)") { count = "\(n)" }
                }
            }
            TextField("Units", text: $count).font(.mono(28, .semibold)).decimalKeyboard().textFieldStyle(.plain).foregroundStyle(Palette.text)
            Button {
                routine.stock += Double(count) ?? 0
                try? ctx.save()
                env.refreshSystemSurfaces()
                dismiss()
            } label: {
                Text("Add to stock").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).frame(height: 50).background(Color.white, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
        .padding(20)
    }
}

struct RoutineEditor: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    let routine: Routine?

    @State private var target: LogTarget?
    @State private var query = ""
    @State private var amountText = ""
    @State private var times: [Date] = [Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date())!]
    @State private var weekdays: Set<Int> = Set(1...7)
    @State private var remind = true
    @State private var stockText = "30"
    @State private var unitStrength: Double = 0
    @State private var lowDays: Double = 5
    @State private var refillReminder = true
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(routine == nil ? "New routine" : "Edit routine").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
                Spacer()
                Button("Cancel") { dismiss() }.foregroundStyle(Palette.secondary).buttonStyle(.plain)
            }
            .padding(16)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let target {
                        HStack {
                            Text(target.title).font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.text)
                            Spacer()
                            Button("Change") { self.target = nil }.font(.system(size: 13)).foregroundStyle(Palette.secondary).buttonStyle(.plain)
                        }
                        if let family = target.family, family.forms.count > 1 {
                            SegmentedPills(items: family.forms.map(\.code), selection: Binding(get: { target.product?.code ?? "" }, set: { code in
                                if let f = family.forms.first(where: { $0.code == code }), let p = env.catalog.product(named: f.product) {
                                    self.target?.product = p
                                    unitStrength = p.strengths.first ?? 0
                                }
                            }), label: { $0 }, accent: { Palette.release($0) }, height: 44, mono: true)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel(text: "Dose")
                            if let strengths = target.product?.strengths, !strengths.isEmpty {
                                FlowLayout {
                                    ForEach(strengths, id: \.self) { mg in
                                        Chip(text: Fmt.amount(mg), selected: Double(amountText) == mg, accent: Palette.release(target.product?.code ?? "")) { amountText = Fmt.amount(mg) }
                                    }
                                }
                            }
                            TextField("mg", text: $amountText).font(.mono(26, .semibold)).decimalKeyboard().textFieldStyle(.plain).foregroundStyle(Palette.text)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel(text: "Times")
                            ForEach(times.indices, id: \.self) { i in
                                HStack {
                                    DatePicker("", selection: $times[i], displayedComponents: .hourAndMinute).labelsHidden()
                                    Spacer()
                                    if times.count > 1 {
                                        Button { times.remove(at: i) } label: { Image(systemName: "minus.circle").foregroundStyle(Palette.tertiary) }.buttonStyle(.plain)
                                    }
                                }
                            }
                            Button("Add time") { times.append(times.last?.addingTimeInterval(4 * 3600) ?? Date()) }.font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.plasma).buttonStyle(.plain)
                            HStack(spacing: 6) {
                                ForEach(1...7, id: \.self) { d in
                                    let on = weekdays.contains(d)
                                    Button {
                                        if on { weekdays.remove(d) } else { weekdays.insert(d) }
                                    } label: {
                                        Text(Calendar.current.veryShortWeekdaySymbols[d - 1]).font(.mono(13, .semibold))
                                            .foregroundStyle(on ? .black : Palette.secondary)
                                            .frame(width: 36, height: 36)
                                            .background(on ? Color.white : Palette.raised, in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Toggle("Remind me", isOn: $remind).tint(Palette.effect).foregroundStyle(Palette.text)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel(text: "Stock")
                            HStack {
                                TextField("On hand", text: $stockText).font(.mono(22, .semibold)).decimalKeyboard().textFieldStyle(.plain).foregroundStyle(Palette.text)
                                Text(target.product?.form.map { $0 + "s" } ?? "units").font(.system(size: 13)).foregroundStyle(Palette.tertiary)
                            }
                            if let strengths = target.product?.strengths, !strengths.isEmpty {
                                Text("Each unit is").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                                FlowLayout {
                                    ForEach(strengths, id: \.self) { mg in
                                        Chip(text: Fmt.amount(mg) + " mg", selected: unitStrength == mg) { unitStrength = mg }
                                    }
                                }
                            }
                            Stepper("Low-supply warning at \(Int(lowDays)) days", value: $lowDays, in: 1...30).foregroundStyle(Palette.text)
                            Toggle("Refill reminder", isOn: $refillReminder).tint(Palette.effect).foregroundStyle(Palette.text)
                        }
                        if let routine {
                            Button("Delete routine", role: .destructive) {
                                ctx.delete(routine)
                                try? ctx.save()
                                env.refreshSystemSurfaces()
                                dismiss()
                            }
                            .foregroundStyle(Palette.danger)
                            .buttonStyle(.plain)
                        }
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").foregroundStyle(Palette.tertiary)
                            TextField("Search medication", text: $query).textFieldStyle(.plain).foregroundStyle(Palette.text)
                        }
                        .padding(12)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
                        SubstanceSearchResults(query: query) { hit in
                            if let t = LogTarget.resolve(hit, query: query, catalog: env.catalog) {
                                target = t
                                query = ""
                                unitStrength = t.product?.strengths.first ?? 0
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
            if target != nil {
                Button(action: save) {
                    Text("Save routine").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).frame(height: 52).background(Color.white, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .disabled(Double(amountText) == nil)
                .padding(16)
            }
        }
        .background(Palette.black)
        .onAppear(perform: load)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 760)
        #endif
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let r = routine else { return }
        target = LogTarget.from(family: nil, product: r.product, substance: r.substance, catalog: env.catalog)
        amountText = Fmt.amount(r.amount)
        times = r.timesMinutes.sorted().map { Calendar.current.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: Date())! }
        weekdays = Set(r.weekdays)
        remind = r.remind
        stockText = Fmt.amount(r.stock)
        unitStrength = r.unitStrength
        lowDays = r.lowStockDays
        refillReminder = r.refillReminder
    }

    private func save() {
        guard let target, let amount = Double(amountText) else { return }
        let minutes = times.map { Calendar.current.component(.hour, from: $0) * 60 + Calendar.current.component(.minute, from: $0) }
        let title = [target.family?.name ?? target.product?.name ?? target.substance.title].joined()
        let r = routine ?? Routine(title: title, substance: target.substance.name, product: target.product?.name, releaseCode: target.product?.code, amount: amount, timesMinutes: minutes, stock: 0, unitStrength: unitStrength)
        r.title = title
        r.substance = target.substance.name
        r.product = target.product?.name
        r.releaseCode = target.product?.code
        r.amount = amount
        r.unit = target.substance.unit
        r.timesMinutes = minutes
        r.weekdays = weekdays.sorted()
        r.remind = remind
        r.stock = Double(stockText) ?? 0
        r.unitStrength = unitStrength
        r.lowStockDays = lowDays
        r.refillReminder = refillReminder
        if routine == nil { ctx.insert(r) }
        try? ctx.save()
        Task {
            _ = await Notifications.requestAuthorization()
            await MainActor.run { env.refreshSystemSurfaces() }
        }
        dismiss()
    }
}
