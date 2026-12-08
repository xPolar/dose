import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @State private var lock = AppLock()

    var body: some View {
        @Bindable var env = env
        ZStack {
            Palette.black.ignoresSafeArea()
            TabView(selection: $env.tab) {
                Tab("Today", systemImage: "waveform.path.ecg", value: AppTab.today) {
                    TodayView()
                }
                Tab("Routines", systemImage: "pills", value: AppTab.routines) {
                    RoutinesView()
                }
                Tab("Library", systemImage: "books.vertical", value: AppTab.library) {
                    LibraryView()
                }
                Tab("Settings", systemImage: "slider.horizontal.3", value: AppTab.settings) {
                    SettingsView(lock: lock)
                }
            }
            .tint(Palette.text)
            #if os(iOS)
            if env.previewActivity { ActivityPreviewScreen() }
            #endif
            if lock.locked {
                LockScreen(lock: lock)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if let toast = env.toast {
                ToastView(toast: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(4))
                        withAnimation(.snappy) { if env.toast?.id == toast.id { env.toast = nil } }
                    }
            }
        }
        .sheet(item: $env.quickLog) { request in
            QuickLogView(request: request)
                .environment(env)
                .presentationDetents([.large])
                .presentationBackground(Palette.black)
                #if os(macOS)
                .frame(minWidth: 420, idealWidth: 440, minHeight: 860, idealHeight: 900)
                #endif
        }
        .sheet(item: $env.sheet) { sheet in
            Group {
                switch sheet {
                case .pen: PenLoggerView()
                case .carts: CartsView()
                case .body: BodyProfileView()
                }
            }
            .environment(env)
            .presentationDetents([.large])
            .presentationBackground(Palette.black)
            #if os(macOS)
            .frame(minWidth: 420, idealWidth: 440, minHeight: 860, idealHeight: 900)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                lock.lockIfNeeded()
                #if os(iOS)
                BackgroundRefresh.schedule()
                #endif
            }
            if phase == .active { env.refreshSystemSurfaces() }
        }
        .task { env.refreshSystemSurfaces() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if scenePhase == .active { await env.refreshSurfaces() }
            }
        }
    }
}

struct ToastView: View {
    @Environment(AppEnvironment.self) private var env
    let toast: Toast

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.effect)
            Text(toast.text).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text).lineLimit(1)
            if toast.entryID != nil || !toast.entryIDs.isEmpty {
                Button("Undo") { env.undo(toast) }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.plasma)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Palette.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairlineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 16, y: 6)
    }
}

struct LockScreen: View {
    let lock: AppLock

    var body: some View {
        ZStack {
            Palette.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill").font(.system(size: 28)).foregroundStyle(Palette.secondary)
                Text("Dose is locked").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.text)
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Text("Unlock with \(lock.biometryName)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .task { await lock.unlock() }
    }
}

#if os(iOS)
import BackgroundTasks

enum BackgroundRefresh {
    static let id = "\(Bundle.main.bundleIdentifier ?? "com.doseapp.dose").refresh"

    static func schedule() {
        let req = BGAppRefreshTaskRequest(identifier: id)
        req.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }
}

struct ActivityPreviewScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Query(sort: \DoseEntry.takenAt) private var entries: [DoseEntry]

    var body: some View {
        let now = AppClock.now()
        let curves = env.curves(for: entries.filter { $0.takenAt > now.addingTimeInterval(-48 * 3600) && $0.takenAt <= now })
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.13, blue: 0.11), Color(red: 0.05, green: 0.05, blue: 0.06)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            let pen = ProcessInfo.processInfo.arguments.contains("activitypen")
            if let lead = pen ? curves.filter(\.isPenHit).max(by: { $0.takenAt < $1.takenAt }) : curves.filter({ $0.product?.name == "Adderall XR" && Calendar.current.isDate($0.takenAt, inSameDayAs: now) }).first ?? SystemSurfaces.lead(curves, now: now) {
                let (attrs, state) = LiveActivities.content(lead: lead, curves: pen ? curves : [lead], now: now, cartNames: VapeLogger.cartNames(env.container.mainContext))
                let shift = Date().timeIntervalSince(now)
                let live = DoseActivityAttributes(title: attrs.title, code: attrs.code, doseLabel: attrs.doseLabel, takenAt: attrs.takenAt.addingTimeInterval(shift), cartID: attrs.cartID)
                let liveState = DoseActivityAttributes.ContentState(
                    phase: state.phase, phaseLabel: state.phaseLabel, nextLabel: state.nextLabel, nextAt: state.nextAt?.addingTimeInterval(shift),
                    nextIcon: state.nextIcon, endAt: state.endAt.addingTimeInterval(shift), mgInBody: state.mgInBody, effect: state.effect,
                    updatedAt: state.updatedAt.addingTimeInterval(shift), curve: state.curve, curveStart: state.curveStart.addingTimeInterval(shift), curveEnd: state.curveEnd.addingTimeInterval(shift),
                    estimate: state.estimate, detail: state.detail
                )
                ScrollView { ActivityPreviewBoard(attributes: live, state: liveState, stale: ProcessInfo.processInfo.arguments.contains("-stale")).padding(.top, 40) }
            }
        }
    }
}
#endif
