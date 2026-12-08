import SwiftData
import SwiftUI

struct BodyProfileView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \DoseEntry.takenAt, order: .reverse) private var entries: [DoseEntry]

    @State private var syncing = false
    @State private var healthMessage: String?

    var body: some View {
        @Bindable var env = env
        let p = env.personal
        VStack(spacing: 0) {
            HStack {
                Text("Body & tolerance").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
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
                    Text("Optional. Dose uses a 75 kg, 175 cm adult for anything you leave empty. Changes recalculate every curve; logged amounts never change.")
                        .font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
                    if HealthSync.isSupported { healthCard() }
                    bodyCard($env.personal)
                    metabolismCard($env.personal)
                    toleranceCard($env.personal)
                    effectCard(p)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(Palette.black)
    }

    private func healthCard() -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                syncing = true
                healthMessage = nil
                Task {
                    do {
                        env.personal.body = try await HealthSync.read(into: env.personal.body)
                        healthMessage = "Updated from Apple Health."
                    } catch {
                        healthMessage = error.localizedDescription
                    }
                    syncing = false
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "heart.fill").foregroundStyle(Color(red: 1, green: 0.27, blue: 0.38))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sync from Apple Health").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                        Text("Reads weight, height, sex, and birth year. Never writes.").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                    }
                    Spacer()
                    if syncing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Palette.secondary) }
                }
                .card(padding: 14)
            }
            .buttonStyle(.plain)
            .disabled(syncing)
            if let healthMessage {
                Text(healthMessage).font(.system(size: 12)).foregroundStyle(Palette.secondary).padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func bodyCard(_ personal: Binding<Personal>) -> some View {
        let us = personal.wrappedValue.usUnits
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(text: "Body")
                Spacer()
                SegmentedPills(items: [false, true], selection: personal.usUnits, label: { $0 ? "lb · in" : "kg · cm" })
                    .frame(width: 150)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) {
                numberRow("Weight", value: Binding(
                    get: { personal.wrappedValue.body.weightKg.map { us ? $0 / 0.45359237 : $0 } },
                    set: { personal.wrappedValue.body.weightKg = $0.map { us ? $0 * 0.45359237 : $0 }.map { min(max($0, 25), 350) } }
                ), unit: us ? "lb" : "kg", placeholder: us ? "165" : "75", decimals: true)
                numberRow("Height", value: Binding(
                    get: { personal.wrappedValue.body.heightCm.map { us ? $0 / 2.54 : $0 } },
                    set: { personal.wrappedValue.body.heightCm = $0.map { us ? $0 * 2.54 : $0 }.map { min(max($0, 100), 250) } }
                ), unit: us ? "in" : "cm", placeholder: us ? "69" : "175", decimals: false)
                HStack {
                    Text("Sex").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    Spacer()
                    SegmentedPills(items: [nil] + BiologicalSex.allCases.map(Optional.some), selection: personal.body.sex, label: { $0?.label ?? "Not set" })
                        .frame(width: 230)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 14) }
                numberRow("Birth year", value: Binding(
                    get: { personal.wrappedValue.body.birthYear.map(Double.init) },
                    set: { personal.wrappedValue.body.birthYear = $0.map { Int(min(max($0, 1900), 2015)) } }
                ), unit: "", placeholder: "1995", decimals: false)
            }
            .card(padding: 0)
        }
    }

    private func numberRow(_ title: String, value: Binding<Double?>, unit: String, placeholder: String, decimals: Bool) -> some View {
        NumberRow(title: title, value: value, unit: unit, placeholder: placeholder, decimals: decimals)
    }

    private func metabolismCard(_ personal: Binding<Personal>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Caffeine metabolism", trailing: "t½ " + Fmt.minutes(personal.wrappedValue.caffeine.halfLifeMin)).padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 8) {
                SegmentedPills(items: CaffeineMetabolism.allCases, selection: personal.caffeine, label: { $0.label }, accent: { _ in Palette.plasma })
                Text("Slow ~7 h (pregnancy, oral contraceptives, CYP1A2 slow), average ~5 h, fast ~3.5 h (smokers).")
                    .font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            .card(padding: 12)
        }
    }

    private func toleranceCard(_ personal: Binding<Personal>) -> some View {
        let logged = Set(entries.prefix(300).map { Personal.toleranceKey($0.substance) })
        let names = Personal.toleranceSubstances + logged.subtracting(Personal.toleranceSubstances).sorted()
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Tolerance", trailing: "scales effect zones").padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(names.enumerated()), id: \.element) { i, name in
                    if i > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 14) }
                    ToleranceRow(name: name, personal: personal)
                }
            }
            .card(padding: 0)
            Text("Low means you feel less than most people; High means you need more. Dose scales the light, common, and strong zones by ×0.7, ×1, or ×1.6.")
                .font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
        }
    }

    private func effectCard(_ p: Personal) -> some View {
        let alcohol = Alcohol.distribution(p.body)
        let drinkBAC = Alcohol.bac(grams: Alcohol.standardDrinkGrams, body: p.body)
        let caffeineCommon = 162.5 * p.tierScale(for: "Caffeine")
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "What this changes").padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 12) {
                effectRow("wineglass", "Alcohol", "\(alcohol.method.rawValue) · one drink ≈ \(String(format: "%.3f", drinkBAC))% BAC · clears ~\(String(format: "%.1f", Alcohol.eliminationPerMin(p.body) * 60)) g/h")
                effectRow("cup.and.saucer", "Caffeine", "200 mg = \(String(format: "%.1f", 200 / p.body.weight)) mg/kg · common zone ~\(Int(caffeineCommon.rounded())) mg · t½ \(Fmt.minutes(p.caffeine.halfLifeMin))")
                effectRow("leaf", "THC", "Effect zones ×\(Fmt.amount(p.tierScale(for: "THC"))) · inhaled peaks in ~8 min, active ~2–3 h")
                effectRow("smoke", "Nicotine", "Effect zones ×\(Fmt.amount(p.tierScale(for: "Nicotine")))")
            }
            .card(padding: 14)
        }
    }

    private func effectRow(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.text)
                Text(text).font(.mono(11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ToleranceRow: View {
    let name: String
    @Binding var personal: Personal

    var body: some View {
        let selection = Binding<Tolerance>(
            get: { personal.tolerance(for: name) },
            set: { personal.tolerances[name] = $0 == .normal ? nil : $0 }
        )
        HStack {
            Text(name).font(.system(size: 14)).foregroundStyle(Palette.text).lineLimit(1)
            Spacer()
            SegmentedPills(items: Tolerance.allCases, selection: selection, label: { $0.label }, accent: Self.accent, height: 34)
                .frame(width: 210)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    static func accent(_ t: Tolerance) -> Color {
        switch t {
        case .low: Palette.plasma
        case .normal: .white
        case .high: Palette.ir
        }
    }
}

struct NumberRow: View {
    let title: String
    @Binding var value: Double?
    let unit: String
    let placeholder: String
    let decimals: Bool
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 14)).foregroundStyle(Palette.secondary)
            Spacer()
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Palette.tertiary))
                .textFieldStyle(.plain)
                .font(.mono(15, .semibold))
                .foregroundStyle(Palette.text)
                .multilineTextAlignment(.trailing)
                .decimalKeyboard()
                .focused($focused)
                .frame(width: 90)
                .onSubmit(commit)
                .onChange(of: focused) { _, f in if !f { commit() } }
            if !unit.isEmpty { Text(unit).font(.mono(13)).foregroundStyle(Palette.tertiary).frame(width: 22, alignment: .leading) }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 14) }
        .onAppear(perform: sync)
        .onChange(of: value) { _, _ in if !focused { sync() } }
        .onChange(of: unit) { _, _ in sync() }
    }

    private func sync() {
        text = value.map { decimals ? Fmt.amount(($0 * 10).rounded() / 10) : String(Int($0.rounded())) } ?? ""
    }

    private func commit() {
        let v = Double(text.replacingOccurrences(of: ",", with: "."))
        value = v
        sync()
    }
}
