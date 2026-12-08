import SwiftData
import SwiftUI

struct CartsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Query(sort: \VapeCart.lastUsedAt, order: .reverse) private var carts: [VapeCart]
    @Query private var entries: [DoseEntry]

    @State private var editing: VapeCart?
    @State private var adding = false
    @State private var finishing: VapeCart?
    @State private var result: (cart: VapeCart, calibration: CartCalibration?)?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Carts").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
                        .frame(width: 30, height: 30).background(Palette.raised, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let result { calibrationCard(result.cart, result.calibration) }
                    list("In use", carts.filter(\.isActive))
                    Button { adding = true } label: {
                        Label("Add cart", systemImage: "plus").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.plasma)
                            .frame(maxWidth: .infinity, alignment: .leading).card(padding: 14)
                    }
                    .buttonStyle(.plain)
                    let finished = carts.filter { !$0.isActive }
                    if !finished.isEmpty { list("Finished", finished) }
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel(text: "Self-calibration")
                        Text("Log every hit, then tap Mark empty when the cart runs dry. Dose divides the cart's THC by the puffs you logged to learn your real mg per puff, then offers it as your baseline for new carts. Past hits keep the amount they were logged with.")
                            .font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(Palette.black)
        .sheet(item: $editing) { CartEditor(cart: $0).environment(env).presentationBackground(Palette.black) }
        .sheet(isPresented: $adding) { CartEditor(cart: nil).environment(env).presentationBackground(Palette.black) }
        .confirmationDialog("Mark \(finishing?.name ?? "cart") empty?", isPresented: Binding(get: { finishing != nil }, set: { if !$0 { finishing = nil } }), titleVisibility: .visible) {
            Button("Mark empty") {
                guard let cart = finishing else { return }
                let calibration = VapeLogger.finish(ctx, cart: cart)
                withAnimation(.snappy) { result = (cart, calibration) }
                env.refreshSystemSurfaces()
            }
        } message: {
            Text("Dose uses the puffs you logged on this cart to calibrate your mg per puff.")
        }
    }

    private func puffs(_ cart: VapeCart) -> Double {
        entries.filter { $0.cartID == cart.id }.reduce(0) { $0 + $1.puffs }
    }

    private func list(_ title: String, _ items: [VapeCart]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title, trailing: "\(items.count)").padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, cart in
                    if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 14) }
                    row(cart)
                }
            }
            .card(padding: 0)
        }
    }

    private func row(_ cart: VapeCart) -> some View {
        let used = puffs(cart)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(cart.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.text)
                    if cart.calibrated { Image(systemName: "checkmark.seal.fill").font(.system(size: 11)).foregroundStyle(Palette.effect) }
                }
                Text(cart.subtitle).font(.system(size: 12)).foregroundStyle(Palette.tertiary).lineLimit(1)
                Text(cart.isActive
                    ? "\(Fmt.amount(used.rounded())) of ~\(Int(cart.expectedPuffs.rounded())) puffs · ~\(Fmt.amount((cart.mgPerPuff * 10).rounded() / 10)) mg/puff"
                    : "\(Fmt.amount(used.rounded())) puffs · " + (cart.measuredMgPerPuff.map { "measured ~\(Fmt.amount(($0 * 10).rounded() / 10)) mg/puff" } ?? "too few puffs to calibrate"))
                    .font(.mono(11)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            if cart.isActive {
                Button("Mark empty") { finishing = cart }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ir)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Palette.ir.opacity(0.1), in: Capsule())
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture { editing = cart }
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editing = cart }
            if !cart.isActive { Button("Put back in use", systemImage: "arrow.uturn.backward") { VapeLogger.reopen(ctx, cart: cart) } }
            Button("Delete", systemImage: "trash", role: .destructive) { ctx.delete(cart); try? ctx.save() }
        }
    }

    @ViewBuilder
    private func calibrationCard(_ cart: VapeCart, _ calibration: CartCalibration?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.effect)
                Text("\(cart.name) finished").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
            }
            if let c = calibration {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text("~" + Fmt.amount((c.mgPerPuff * 10).rounded() / 10)).font(.mono(34, .semibold)).foregroundStyle(Palette.text)
                    Text("mg THC per puff").font(.mono(13)).foregroundStyle(Palette.secondary)
                }
                Text("\(Fmt.amount(c.totalTHCMg)) mg THC ÷ \(Fmt.amount(c.loggedPuffs.rounded())) logged puffs. Estimate was ~\(Fmt.amount((c.previousMgPerPuff * 10).rounded() / 10)) mg.\(c.clamped ? " Capped to a realistic range." : "")")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button {
                        var p = env.personal
                        VapeLogger.adopt(ctx, calibration: c, from: cart, personal: &p)
                        env.personal = p
                        withAnimation(.snappy) { result = nil }
                    } label: {
                        Text("Use as my baseline").font(.system(size: 14, weight: .semibold)).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).frame(height: 42).background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    Button { withAnimation(.snappy) { result = nil } } label: {
                        Text("Keep estimate").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.secondary)
                            .frame(maxWidth: .infinity).frame(height: 42).background(Palette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("You logged fewer than \(Int(Vape.minPuffsToCalibrate)) puffs on this cart, so Dose kept the estimate.")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                Button("OK") { withAnimation(.snappy) { result = nil } }.font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.plasma).buttonStyle(.plain)
            }
        }
        .card(padding: 16)
    }
}

struct CartEditor: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    let cart: VapeCart?

    @State private var name = ""
    @State private var size = Vape.defaultSizeGrams
    @State private var customSize = ""
    @State private var thc = Fmt.amount(Vape.defaultTHCPercent)
    @State private var oil: OilType = .distillate
    @State private var mgPerPuff = ""
    @State private var loaded = false

    private var thcValue: Double { min(max(Double(thc.replacingOccurrences(of: ",", with: ".")) ?? Vape.defaultTHCPercent, 1), 100) }
    private var sizeValue: Double { Double(customSize.replacingOccurrences(of: ",", with: ".")) ?? size }
    private var suggested: Double { Vape.defaultMgPerPuff(thcPercent: thcValue, baselineOilMgPerPuff: env.personal.penOilMgPerPuff) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(cart == nil ? "New cart" : "Edit cart").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
            field("Name", $name, prompt: "Blue Dream")
            VStack(alignment: .leading, spacing: 6) {
                label("Size")
                HStack(spacing: 8) {
                    ForEach(Vape.sizes, id: \.self) { g in
                        Chip(text: Fmt.amount(g) + " g", selected: customSize.isEmpty && size == g, accent: Palette.effect) { size = g; customSize = "" }
                    }
                    TextField("", text: $customSize, prompt: Text("Custom").foregroundStyle(Palette.tertiary))
                        .textFieldStyle(.plain).font(.mono(14)).foregroundStyle(Palette.text).decimalKeyboard()
                        .padding(.horizontal, 12).padding(.vertical, 8).background(Palette.raised, in: Capsule()).frame(width: 90)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                field("THC %", $thc, prompt: "85", mono: true)
                field("mg THC per puff", $mgPerPuff, prompt: Fmt.amount((suggested * 10).rounded() / 10), mono: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                label("Oil")
                SegmentedPills(items: OilType.allCases, selection: $oil, label: { $0.label }, accent: { _ in Palette.effect })
            }
            Text("\(Fmt.amount(Vape.totalTHCMg(sizeGrams: sizeValue, thcPercent: thcValue))) mg THC in this cart. Leave mg per puff empty to use \(env.personal.penOilMgPerPuff == nil ? "the default estimate (3–5 mg delivered, ~35% absorbed)" : "your calibrated baseline").")
                .font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(action: save) {
                Text("Save").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 50).background(Color.white, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .onAppear(perform: load)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 560)
        #endif
    }

    private func load() {
        guard !loaded, let cart else { loaded = true; return }
        loaded = true
        name = cart.name
        if Vape.sizes.contains(cart.sizeGrams) { size = cart.sizeGrams } else { customSize = Fmt.amount(cart.sizeGrams) }
        thc = Fmt.amount(cart.thcPercent)
        oil = cart.oil
        mgPerPuff = Fmt.amount((cart.mgPerPuff * 100).rounded() / 100)
    }

    private func save() {
        let typed = Double(mgPerPuff.replacingOccurrences(of: ",", with: ".")).map { Vape.clamp($0, Vape.mgPerPuffRange) }
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty ? "My pen" : name.trimmingCharacters(in: .whitespaces)
        if let cart {
            cart.name = title
            cart.sizeGrams = max(sizeValue, 0.1)
            cart.thcPercent = thcValue
            cart.oil = oil
            if let typed, typed != cart.mgPerPuff { cart.mgPerPuff = typed; cart.calibrated = false }
        } else {
            ctx.insert(VapeCart(name: title, sizeGrams: max(sizeValue, 0.1), thcPercent: thcValue, oil: oil, mgPerPuff: typed ?? suggested, calibrated: typed == nil && env.personal.penOilMgPerPuff != nil))
        }
        try? ctx.save()
        env.refreshSystemSurfaces()
        dismiss()
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.9).foregroundStyle(Palette.tertiary)
    }

    private func field(_ title: String, _ text: Binding<String>, prompt: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(title)
            TextField("", text: text, prompt: Text(prompt).foregroundStyle(Palette.tertiary))
                .textFieldStyle(.plain).font(mono ? .mono(15) : .system(size: 15)).foregroundStyle(Palette.text)
                .padding(10).background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
