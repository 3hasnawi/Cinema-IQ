import SwiftUI

@main struct CinemaIQApp: App {
    @StateObject private var library = LibraryStore()
    @StateObject private var cloud = CloudSync()
    // Created first, so Core knows the external providers before any page asks for one.
    @StateObject private var providers = ProviderStore()
    @Environment(\.scenePhase) private var phase
    @State private var opening = !ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--cinema-ui-testing") }
    @State private var point: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some Scene {
        WindowGroup {
            // The system font (SF Arabic) and Dynamic Type throughout.
            RootView()
                .environmentObject(library)
                .environmentObject(cloud)
                .environmentObject(providers)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .coordinateSpace(name: "cinemaPhone")
                .onPreferenceChange(WatchPoint.self) { if opening { point = $0 } }
                .overlay {
                    if opening && !reduced {
                        Opening(point: point ?? CGPoint(x: 32, y: 60)) { opening = false }
                            .ignoresSafeArea().accessibilityHidden(true)
                    }
                }
                .onChange(of: phase) { _, state in if state != .active { opening = false } }
                .task { cloud.start(library: library) }
                .onChange(of: phase) { _, value in
                    if value == .active { cloud.scene(active: true) } else if value == .background { cloud.scene(active: false) }
                }
        }
    }
}
