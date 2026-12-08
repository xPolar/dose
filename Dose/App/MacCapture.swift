#if os(macOS)
import AppKit
import SwiftData
import SwiftUI

@MainActor
enum MacCapture {
    static var windows: [NSWindow] = []

    static func scheduleIfRequested(env: AppEnvironment) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-capture"), i + 1 < args.count else { return }
        let out = args[i + 1]
        let screen = args.firstIndex(of: "-screen").flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil } ?? "today"
        let height = args.firstIndex(of: "-height").flatMap { args.count > $0 + 1 ? Double(args[$0 + 1]) : nil } ?? 932
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let root = content(screen: screen, env: env)
                .environment(env)
                .modelContainer(env.container)
                .preferredColorScheme(.dark)
                .frame(width: 430, height: height)
                .background(Palette.black)
            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(x: 0, y: 0, width: 430, height: height)
            let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = hosting
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            window.orderFrontRegardless()
            windows.append(window)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                hosting.layoutSubtreeIfNeeded()
                guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { exit(2) }
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                let data = rep.representation(using: .png, properties: [:])
                try? data?.write(to: URL(fileURLWithPath: out))
                print("captured \(out) \(rep.pixelsWide)x\(rep.pixelsHigh)")
                exit(data == nil ? 3 : 0)
            }
        }
    }

    @ViewBuilder
    static func content(screen: String, env: AppEnvironment) -> some View {
        switch screen {
        case "quicklog":
            QuickLogView(request: QuickLogRequest(family: "Adderall", product: "Adderall", amount: 7.5))
        case "quicklogxr":
            QuickLogView(request: QuickLogRequest(family: "Adderall", product: "Adderall XR", amount: 20))
        case "search":
            SearchPreview()
        case "routines":
            RoutinesView()
        case "library":
            LibraryView()
        case "detail":
            NavigationStack { SubstanceDetailView(substance: env.catalog.substance(named: "Amphetamine")!) }
        case "settings":
            SettingsView(lock: AppLock())
        case "pen":
            PenLoggerView()
        case "carts":
            CartsView()
        case "body":
            BodyProfileView()
        default:
            TodayView()
        }
    }
}

private struct SearchPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.tertiary)
                Text("adder").foregroundStyle(Palette.text)
                Spacer()
            }
            .font(.system(size: 15))
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairlineStrong, lineWidth: 1))
            SubstanceSearchResults(query: "adder") { _ in }
            Spacer()
        }
        .padding(16)
    }
}
#endif
