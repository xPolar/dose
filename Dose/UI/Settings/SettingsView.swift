import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Preset.order) private var presets: [Preset]
    @Query(sort: \CustomSubstance.name) private var customs: [CustomSubstance]
    @Query private var entries: [DoseEntry]
    @Query private var carts: [VapeCart]
    let lock: AppLock

    private var bodySummary: String {
        let b = env.personal.body
        guard !b.isEmpty else { return "Not set" }
        let us = env.personal.usUnits
        let w = b.weightKg.map { us ? "\(Int(($0 / 0.45359237).rounded())) lb" : "\(Fmt.amount(($0 * 10).rounded() / 10)) kg" }
        let h = b.heightCm.map { us ? "\(Int(($0 / 2.54).rounded())) in" : "\(Int($0.rounded())) cm" }
        return [w, h, b.sex?.label].compactMap { $0 }.joined(separator: " · ")
    }

    @State private var exportDoc: BackupDocument?
    @State private var exportName = "Dose Backup"
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var passwordPrompt: PasswordPurpose?
    @State private var password = ""
    @State private var pendingImport: Data?
    @State private var message: String?
    @State private var addingCustom = false

    enum PasswordPurpose: Identifiable {
        case export, importFile
        var id: Int { self == .export ? 0 : 1 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Settings").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.text).padding(.top, 10)

                group("Quick presets", trailing: "\(presets.count)") {
                    ForEach(presets) { p in
                        row {
                            Text(p.title).foregroundStyle(Palette.text)
                            if let c = p.releaseCode { ReleaseBadge(code: c, compact: true) }
                            Spacer()
                            Text(Fmt.amount(p.amount) + " " + p.unit).font(.mono(13)).foregroundStyle(Palette.secondary)
                            Button { move(p, -1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.plain).foregroundStyle(Palette.tertiary).disabled(p.order == 0)
                            Button { ctx.delete(p); try? ctx.save() } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(Palette.tertiary)
                        }
                    }
                    row {
                        Text("Add presets from Quick Log → More options").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                    }
                }

                group("Personalize", trailing: env.personal.body.isEmpty ? "defaults" : nil) {
                    Button { env.sheet = .body } label: {
                        row {
                            Label("Body & tolerance", systemImage: "figure.stand").foregroundStyle(Palette.text)
                            Spacer()
                            Text(bodySummary).font(.mono(12)).foregroundStyle(Palette.secondary).lineLimit(1)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                group("Weed pen", trailing: "\(carts.filter(\.isActive).count) in use") {
                    Button { env.sheet = .pen } label: {
                        row {
                            Label("Pen logger", systemImage: "leaf").foregroundStyle(Palette.text)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    Button { env.sheet = .carts } label: {
                        row {
                            Label("Carts & calibration", systemImage: "checkmark.seal").foregroundStyle(Palette.text)
                            Spacer()
                            Text(env.personal.penOilMgPerPuff == nil ? "estimated" : "calibrated").font(.mono(12)).foregroundStyle(Palette.secondary)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    row {
                        Text("Log hits without unlocking: add Log Weed Pen Hit to an NFC automation or the Action Button in Shortcuts, or tap +1 on the Live Activity.")
                            .font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true)
                    }
                }

                group("Custom substances", trailing: "\(customs.count)") {
                    ForEach(customs) { c in
                        row {
                            Text(c.name).foregroundStyle(Palette.text)
                            Spacer()
                            Text("t½ " + Fmt.minutes(c.halfLifeMin)).font(.mono(12)).foregroundStyle(Palette.secondary)
                            Button { ctx.delete(c); try? ctx.save(); env.installCustomSubstances() } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(Palette.tertiary)
                        }
                    }
                    Button { addingCustom = true } label: { row { Label("Add custom substance", systemImage: "plus").foregroundStyle(Palette.plasma) } }.buttonStyle(.plain)
                }

                group("Backup", trailing: "\(entries.count) doses") {
                    Button { exportPlain() } label: { row { Label("Export JSON", systemImage: "square.and.arrow.up").foregroundStyle(Palette.text); Spacer() } }.buttonStyle(.plain)
                    Button { password = ""; passwordPrompt = .export } label: { row { Label("Export encrypted (AES-GCM)", systemImage: "lock.doc").foregroundStyle(Palette.text); Spacer() } }.buttonStyle(.plain)
                    Button { showImporter = true } label: { row { Label("Import backup", systemImage: "square.and.arrow.down").foregroundStyle(Palette.text); Spacer() } }.buttonStyle(.plain)
                }

                group("Privacy") {
                    row {
                        Toggle(isOn: Binding(get: { lock.enabled }, set: { v in Task { await lock.setEnabled(v) } })) {
                            Label("App Lock (\(lock.biometryName))", systemImage: "faceid").foregroundStyle(Palette.text)
                        }
                        .toggleStyle(.switch)
                        .tint(Palette.effect)
                    }
                    row {
                        Label("Stored on this device only. No account, no sync.", systemImage: "internaldrive").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    }
                    Button {
                        Task { _ = await Notifications.requestAuthorization(); env.refreshSystemSurfaces() }
                    } label: { row { Label("Enable reminders", systemImage: "bell.badge").foregroundStyle(Palette.text); Spacer() } }.buttonStyle(.plain)
                }

                group("About") {
                    row {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Substance data: Piru").foregroundStyle(Palette.text)
                            Text("github.com/kageroumado/piru @ \(String(env.catalog.meta.commit.prefix(7))) · built \(String(env.catalog.meta.built.prefix(10)))").font(.mono(11)).foregroundStyle(Palette.tertiary)
                            Text(env.catalog.meta.license).font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true)
                            Text("Dose estimates curves from published pharmacokinetics. It is not medical advice; follow your prescriber.").font(.system(size: 12)).foregroundStyle(Palette.tertiary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let message {
                    Text(message).font(.system(size: 13)).foregroundStyle(Palette.effect)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(Palette.black)
        .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .json, defaultFilename: exportName) { result in
            if case .success = result { message = "Backup saved." }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { message = "Could not read that file."; return }
            if Backup.isEncrypted(data) {
                pendingImport = data
                password = ""
                passwordPrompt = .importFile
            } else {
                importData(data, password: nil)
            }
        }
        .sheet(item: $passwordPrompt) { purpose in
            VStack(alignment: .leading, spacing: 16) {
                Text(purpose == .export ? "Encrypt backup" : "Unlock backup").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
                SecureField("Password", text: $password).textFieldStyle(.plain).padding(12).background(Palette.card, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(Palette.text)
                Text("AES-256-GCM, key from PBKDF2-SHA256 (210k rounds). Lose the password and the file cannot be opened.").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                Button {
                    let pw = password
                    passwordPrompt = nil
                    if purpose == .export { exportEncrypted(pw) } else if let d = pendingImport { importData(d, password: pw) }
                } label: {
                    Text(purpose == .export ? "Export" : "Import").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 50).background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .disabled(password.count < 4)
            }
            .padding(20)
            .presentationDetents([.height(300)])
            .presentationBackground(Palette.black)
        }
        .sheet(isPresented: $addingCustom) {
            CustomSubstanceEditor().environment(env).presentationBackground(Palette.black)
        }
    }

    private func group<Content: View>(_ title: String, trailing: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title, trailing: trailing).padding(.horizontal, 4)
            VStack(spacing: 0) { content() }.card(padding: 0)
        }
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.system(size: 14))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 14) }
            .contentShape(Rectangle())
    }

    private func move(_ p: Preset, _ delta: Int) {
        let sorted = presets.sorted { $0.order < $1.order }
        guard let i = sorted.firstIndex(of: p), sorted.indices.contains(i + delta) else { return }
        var arr = sorted
        arr.swapAt(i, i + delta)
        for (n, x) in arr.enumerated() { x.order = n }
        try? ctx.save()
    }

    private func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func exportPlain() {
        guard let file = try? Backup.snapshot(context: ctx, personal: env.personal), let data = try? Backup.encode(file) else { return }
        exportDoc = BackupDocument(data: data)
        exportName = "Dose Backup \(stamp())"
        showExporter = true
    }

    private func exportEncrypted(_ pw: String) {
        guard let file = try? Backup.snapshot(context: ctx, personal: env.personal), let data = try? Backup.encrypt(file, password: pw) else { return }
        exportDoc = BackupDocument(data: data)
        exportName = "Dose Backup \(stamp()) (encrypted)"
        showExporter = true
    }

    private func importData(_ data: Data, password: String?) {
        do {
            let file = try Backup.decode(data, password: password)
            try Backup.restore(file, into: ctx)
            if let personal = file.personal { env.personal = personal }
            env.installCustomSubstances()
            env.refreshSystemSurfaces()
            message = "Restored \(file.doses.count) doses, \(file.routines.count) routines."
        } catch {
            message = error.localizedDescription
        }
    }
}

struct CustomSubstanceEditor: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category = "Custom"
    @State private var halfLife = "240"
    @State private var tmax = "60"
    @State private var onset = "30"
    @State private var total = "360"
    @State private var common = ""
    @State private var interactionClass = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Custom substance").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
            field("Name", $name)
            field("Category", $category)
            HStack { field("Half-life (min)", $halfLife); field("Tmax (min)", $tmax) }
            HStack { field("Onset (min)", $onset); field("Duration (min)", $total) }
            HStack { field("Common dose (mg)", $common); field("Interaction class", $interactionClass) }
            Spacer()
            Button {
                ctx.insert(CustomSubstance(name: name, category: category, halfLifeMin: Double(halfLife) ?? 240, tmaxMin: Double(tmax) ?? 60, onsetMin: Double(onset) ?? 30, totalMin: Double(total) ?? 360, commonDose: Double(common) ?? 0, interactionClass: interactionClass))
                try? ctx.save()
                env.installCustomSubstances()
                dismiss()
            } label: {
                Text("Save").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 50).background(Color.white, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(20)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.9).foregroundStyle(Palette.tertiary)
            TextField("", text: text).textFieldStyle(.plain).font(.mono(15)).foregroundStyle(Palette.text).padding(10).background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
