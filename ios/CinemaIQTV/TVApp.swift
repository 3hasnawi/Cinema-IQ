import SwiftUI
import CinemaCore

@main struct CinemaIQTVApp: App {
    @UIApplicationDelegateAdaptor(TVShelfAppDelegate.self) private var appDelegate
    @StateObject private var library = LibraryStore()
    @StateObject private var cloud = CloudSync()
    // Created first, so Core knows the external providers before any page asks for one.
    @StateObject private var providers = ProviderStore()
    @StateObject private var player = PlayerPresenter()
    @StateObject private var router = TVRouter()
    @Environment(\.scenePhase) private var phase
    @State private var opening = true
    @State private var watchPoint: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some Scene {
        WindowGroup {
            TVRootView(launching: opening && !reduceMotion)
                .modifier(TVTopShelfIntegration())
                .environmentObject(library)
                .environmentObject(cloud)
                .environmentObject(appDelegate)
                .environmentObject(providers)
                .environmentObject(player)
                .environmentObject(router)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
                .overlay {
                    if opening && !reduceMotion {
                        Opening(point: watchPoint) { opening = false }
                            .ignoresSafeArea()
                            .accessibilityHidden(true)
                    }
                }
                .coordinateSpace(name: "cinemaRoot")
                .onPreferenceChange(WatchPoint.self) { if opening { watchPoint = $0 } }
                .onOpenURL { opening = false; appDelegate.receive($0) }
                .onChange(of: player.selection?.id) { _, id in if id != nil { opening = false } }
                .onChange(of: router.tab) { _, _ in opening = false }
                .onChange(of: router.paths[.home]?.count) { _, count in if (count ?? 0) > 0 { opening = false } }
                .onChange(of: phase) { _, value in
                    if value == .active { cloud.scene(active: true) }
                    else if value == .background { opening = false; cloud.scene(active: false) }
                }
        }
    }
}

enum TVTab: Hashable { case home, movies, series, library, search, iptv, settings }

/// The Apple TV app's layout: a sidebar (Menu or the leading edge opens it) over full-screen pages. Every tab has
/// its own navigation, and the player opens full screen over all of them.
struct TVRootView: View {
    let launching: Bool
    @Namespace private var homeScope
    @State private var tabsActivated = false
    @EnvironmentObject private var player: PlayerPresenter
    @EnvironmentObject private var router: TVRouter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
        Group {
            // The tvOS sidebar takes focus as soon as TabView mounts. Defer that
            // first presentation until Menu is requested or another tab is opened.
            if !tabsActivated && router.tab == .home {
                stack(.home) {
                    TVHomeView(launching: launching, openSidebar: { tabsActivated = true }, showcaseScope: homeScope)
                }
                .onExitCommand(perform: (router.paths[.home] ?? []).isEmpty && player.selection == nil ? {
                    tabsActivated = true
                } : nil)
            } else {
                tabs
            }
        }
        .onChange(of: router.tab) { _, tab in if tab != .home { tabsActivated = true } }
        .focusScope(homeScope)
        .background(TVTheme.ink.ignoresSafeArea())
        .disabled(router.popup != nil)
        .fullScreenCover(item: $player.selection) { selection in
            TVPlayerView(selection: selection)
                .environment(\.layoutDirection, .rightToLeft)
        }
            if let popup = router.popup {
                TVOptionsPopup(popup: popup) { withAnimation(.easeOut(duration: 0.2)) { router.popup = nil } }
                    .zIndex(1)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: router.popup?.id)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.23), value: router.tab)
        // Menu with a popup open closes it (and never leaves the app).
        .onExitCommand(perform: router.popup == nil ? nil : { withAnimation(.easeOut(duration: 0.2)) { router.popup = nil } })
    }

    private var tabs: some View {
        TabView(selection: $router.tab) {
            Tab("البحث", systemImage: "magnifyingglass", value: TVTab.search, role: .search) {
                stack(.search) { TVSearchView() }
            }
            Tab("الرئيسية", systemImage: "house", value: TVTab.home) {
                stack(.home) { TVHomeView(launching: launching, showcaseScope: homeScope) }
            }
            Tab("أفلام", systemImage: "film", value: TVTab.movies) {
                stack(.movies) { TVCatalogView(series: false) }
            }
            Tab("مسلسلات", systemImage: "tv", value: TVTab.series) {
                stack(.series) { TVCatalogView(series: true) }
            }
            Tab("مكتبتي", systemImage: "books.vertical", value: TVTab.library) {
                stack(.library) { TVLibraryView() }
            }
            Tab("التلفزيون", image: "TelevisionAntenna", value: TVTab.iptv) {
                TVIPTVView()
            }
            Tab("الإعدادات", systemImage: "gearshape", value: TVTab.settings) {
                NavigationStack { TVSettingsView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .cinemaProfileHeader()
    }

    private func stack<Content: View>(_ tab: TVTab, @ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack(path: router.path(tab)) {
            content().navigationDestination(for: Media.self) { media in TVDetailView(initial: media) }
        }
    }
}

private extension View {
    @ViewBuilder func cinemaProfileHeader() -> some View {
#if compiler(>=6.4)
        if #available(tvOS 27, *) {
            self.tabViewSidebarHeader {
                HStack(spacing: 17) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.white, TVTheme.accent.gradient)
                    Text("Cinema IQ").font(.headline.bold())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 18)
                .accessibilityLabel("الملف الشخصي")
            }
        } else { self }
#else
        self
#endif
    }
}
