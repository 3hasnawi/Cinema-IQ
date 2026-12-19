import SwiftUI
import CinemaCore

/// Apple TV surfaces: a quiet slate gradient under artwork; Cinema iQ's orange for progress.
enum TVTheme {
    static let ink = LinearGradient(colors: [
        Color(red: 0.34, green: 0.40, blue: 0.49),
        Color(red: 0.225, green: 0.27, blue: 0.35),
        Color(red: 0.17, green: 0.20, blue: 0.26)
    ], startPoint: .topTrailing, endPoint: .bottomLeading)
    static let panel = Color(red: 0.25, green: 0.30, blue: 0.38)
    static let raised = Color(red: 0.32, green: 0.37, blue: 0.45)
    static let accent = Color(red: 1, green: 0x8A / 255, blue: 0x2B / 255)
    static let muted = Color.white.opacity(0.82)
}

/// The chosen content source; the same setting key as on the iPhone.
enum SourcePreference {
    static let key = "ios.contentSource.v1"
    static let fallback = ContentSource.dawwirli
    static func source(_ raw: String) -> ContentSource { ContentSource(rawValue: raw) ?? fallback }
}

/// Subtitle settings, stored with the iPhone app's keys and values (sizes are iPhone points; the TV doubles them).
enum SubtitlePreference {
    static let sizeKey = "ios.subtitle.size.v1"
    static let languageKey = "ios.subtitle.language.v1"
    static let backgroundKey = "ios.subtitle.background.v1"
    static let sizes: [(String, Double)] = [("صغير", 16), ("متوسط", 20), ("كبير", 24), ("كبير جداً", 28)]
    static let languages: [(String, String)] = [("العربية", "ar"), ("الإنجليزية", "en"), ("بدون ترجمة", "off")]
    static let backgrounds: [(String, Double)] = [("بدون", 0), ("خفيفة", 0.25), ("متوسطة", 0.5), ("داكنة", 0.75)]
    /// On a TV seen from the sofa the text is drawn at twice the iPhone size.
    static let tvScale = 2.0
}

enum DisplayFormat {
    /// With an OMDb rating, IMDb's score replaces the source's stars.
    static func facts(_ media: Media, imdb: String? = nil) -> [String] {
        var facts: [String] = []
        if !media.year.isEmpty { facts.append(media.year) }
        if let imdb, !imdb.isEmpty { facts.append("IMDb \(imdb)") }
        else if let value = Double(media.rating), value > 0 { facts.append("★ \(media.rating)") }
        let length = duration(media.duration)
        if !length.isEmpty { facts.append(length) }
        if !media.quality.isEmpty { facts.append(media.quality) }
        return facts
    }
    /// Seconds, milliseconds or h:mm:ss from the sources become "1 س 45 د"; other text is shown as it is.
    static func duration(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return "" }
        var seconds: Int?
        if text.contains(":") {
            let parts = text.split(separator: ":").compactMap { Int($0) }
            if (2...3).contains(parts.count), parts.allSatisfy({ $0 >= 0 }) {
                var total = 0
                for part in parts {
                    let (scaled, multiplyOverflow) = total.multipliedReportingOverflow(by: 60)
                    let (next, addOverflow) = scaled.addingReportingOverflow(part)
                    guard !multiplyOverflow, !addOverflow else { return text }
                    total = next
                }
                seconds = total
            }
        } else if let value = Double(text), value.isFinite, value >= 0, value < 1_000_000_000 {
            seconds = Int(value >= 86_400 ? value / 1000 : value)
        }
        guard let seconds, seconds > 0 else { return text }
        let minutes = max(1, seconds / 60)
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) د" }
        return rest == 0 ? "\(hours) س" : "\(hours) س \(rest) د"
    }
}

/// OMDb client, set up from the key in Info.plist; nil when no key is configured.
enum OMDb {
    static let shared: OMDbClient? = {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "OMDbAPIKey") as? String,
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !key.contains("$(") else { return nil }
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("omdb-cache.json")
        return OMDbClient(key: key, cacheURL: cache)
    }()
}

/// Metadata lookup only; YouTube playback is delegated to the installed YouTube app.
enum TVTrailers {
    static let client: YouTubeTrailerClient? = {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "YouTubeAPIKey") as? String,
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !key.contains("$(") else { return nil }
        return YouTubeTrailerClient(key: key)
    }()
}

/// Remote artwork filling its frame, with a quiet placeholder while it loads or when there is none.
struct Artwork: View {
    let url: String
    var fallback = ""
    var fitLandscape = false
    var body: some View {
        Rectangle().fill(TVTheme.raised)
            .overlay {
                Image(systemName: "film").foregroundStyle(.white.opacity(0.25))
                TVRemoteImage(url: url, fallback: fallback) { image in
                    if fitLandscape {
                        ZStack {
                            image.resizable().scaledToFill().blur(radius: 18).opacity(0.55)
                            image.resizable().scaledToFit()
                        }
                    } else {
                        image.resizable().scaledToFill()
                    }
                }
            }
            .clipped()
    }
}

/// Thin accent progress strip, drawn from the leading edge.
struct ProgressStrip: View {
    let fraction: Double
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.25))
                Rectangle().fill(TVTheme.accent).frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 5)
    }
}

/// Subtitle line drawn over the video.
struct SubtitleText: View {
    let text: String
    let size: Double
    let background: Double
    var body: some View {
        Text(text)
            .font(.system(size: size * SubtitlePreference.tvScale, weight: .semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(background < 0.3 ? 1 : 0.6), radius: 3)
            .padding(.horizontal, 20).padding(.vertical, 8)
            .background(.black.opacity(background), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Error with a retry button.
struct ErrorState: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 54)).foregroundStyle(TVTheme.accent)
            Text(message).multilineTextAlignment(.center).foregroundStyle(TVTheme.muted).frame(maxWidth: 900)
            Button("إعادة المحاولة", action: retry)
        }
        .frame(maxWidth: .infinity)
        .padding(60)
    }
}

/// Per-tab navigation paths and the selected tab, so any page can open a title or return a tab to its root.
@MainActor final class TVRouter: ObservableObject {
    // Carry the visible carousel across the first native sidebar presentation.
    var initialHome: (source: String, featured: [Media], index: Int, seasons: [String: [Season]])?
    @Published var restoreHomeFocus = false
    func leaveLiveTV() {
        restoreHomeFocus = true
        tab = .home
    }
    @Published var tab = TVTab.home
    var collections: [Shelf] = []
    var heroArtwork: (id: String, candidates: [String])?
    @Published var paths: [TVTab: [Media]] = [:]
    /// The options popup shown over the whole app (everything behind it is out of the remote's reach).
    @Published var popup: TVPopup?
    func path(_ tab: TVTab) -> Binding<[Media]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }
    func open(_ media: Media) { paths[tab, default: []].append(media) }
}

/// What Play starts for a series: the episode in progress, else the one after the last finished, else the first.
@MainActor enum PlayTarget {
    static func pick(_ seasons: [Season], library: LibraryStore) -> Media? {
        let all = seasons.flatMap(\.episodes)
        let watched = all.compactMap { episode in library.progress[episode.id].map { (episode, $0) } }
            .sorted { $0.1.updatedAt > $1.1.updatedAt }
        if let latest = watched.first {
            if !latest.1.completed { return latest.0 }
            if let index = all.firstIndex(where: { $0.id == latest.0.id }), all.indices.contains(index + 1) { return all[index + 1] }
        }
        return all.first
    }
    static func label(_ target: Media?, library: LibraryStore) -> String {
        guard let target else { return "تشغيل" }
        let started = library.progress[target.id].map { !$0.completed && $0.seconds > 0 } ?? false
        if target.episode > 0 { return started ? "تابع م\(target.season) ح\(target.episode)" : "شاهد م\(target.season) ح\(target.episode)" }
        return started ? "تابع المشاهدة" : "تشغيل"
    }
}

/// Portrait lockup (system borderless style): the poster lifts with highlight and parallax, the title below moves
/// out of its way. In a shelf it sizes itself to `perRow` posters across the screen; in a grid it fills its column.
struct PosterLockup: View {
    let media: Media
    var perRow: Int? = 6
    var landscape = false
    var rank: Int?
    var body: some View {
        NavigationLink(value: media) {
            VStack(alignment: .leading, spacing: 13) {
                Artwork(url: landscape ? media.backdrop : media.poster,
                        fallback: landscape ? media.poster : media.backdrop, fitLandscape: landscape)
                    .aspectRatio(landscape ? 16.0 / 9 : 2.0 / 3, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) {
                        if let rank {
                            LinearGradient(colors: [.clear, .black.opacity(0.87)], startPoint: .center, endPoint: .bottom)
                            Text(String(rank)).font(.system(size: 86, weight: .black, design: .rounded))
                                .italic().foregroundStyle(.white).shadow(radius: 8)
                                .padding(.horizontal, 18).padding(.bottom, 5)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text(media.title).font(.caption.weight(.medium)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.modifier(RowWidth(perRow: perRow))
        }
        .buttonStyle(TVPosterStyle(address: landscape ? media.backdrop : media.poster))
        .focusEffectDisabled()
    }
}

/// Landscape lockup of continue watching: plays straight away; long press removes it.
struct ContinueLockup: View {
    let media: Media
    var perRow = 4
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerPresenter
    var body: some View {
        Button { player.play(media) } label: {
            VStack(alignment: .leading, spacing: 12) {
                Artwork(url: media.backdrop, fallback: media.poster, fitLandscape: true)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        ProgressStrip(fraction: library.fraction(media))
                            .clipShape(Capsule())
                            .padding(.horizontal, 18).padding(.bottom, 16)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(media.title).font(.caption).lineLimit(1)
                    Text(media.episode > 0 ? "الموسم \(media.season) · الحلقة \(media.episode)" : remaining)
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }.modifier(RowWidth(perRow: perRow))
        }
        .buttonStyle(TVPosterStyle(address: media.backdrop.isEmpty ? media.poster : media.backdrop))
        .focusEffectDisabled()
        .contextMenu {
            Button("إزالة من تابع المشاهدة", systemImage: "xmark", role: .destructive) { library.remove(media) }
        }
    }
    private var remaining: String {
        guard let progress = library.progress[media.id], progress.duration > progress.seconds else { return "" }
        let minutes = Int((progress.duration - progress.seconds) / 60)
        return minutes < 1 ? "أقل من دقيقة" : "متبقٍ \(minutes) د"
    }
}

/// A lockup's width: `perRow` across the scroll view (aligned to its safe area), or the column's width.
struct RowWidth: ViewModifier {
    let perRow: Int?
    func body(content: Content) -> some View {
        if let perRow {
            content.containerRelativeFrame(.horizontal, count: perRow, spacing: 32, alignment: .leading)
        } else {
            content
        }
    }
}

/// Titled horizontal shelf of lockups.
struct TVShelf<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title3.bold()).lineLimit(1).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 32) { content }
                    .scrollTargetLayout()
                    .padding(.vertical, 12)
            }
            .scrollClipDisabled()
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
        .focusSection()
    }
}

/// Full-screen artwork behind a page: clear at the top above the fold, blurred all over below it.
struct ShowcaseBackground: View {
    let url: String
    var fallbackURL = ""
    let belowFold: Bool
    var preview: TVPreviewSource?
    var remaining: [String] = []
    var previewMuted = true
    var previewEnded: (Bool) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            TVTheme.ink
            GeometryReader { box in
                ZStack {
                    TVHeroArtwork(url: url, fallbackURL: fallbackURL, remaining: remaining)
                    if let preview {
                        TVMutedPreview(source: preview, muted: previewMuted, onFinished: previewEnded)
                            .id(preview.id).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .frame(width: box.size.width, height: box.size.height)
                .clipped()
            }
            // Physical right edge: titles are RTL even when the device's system language is English.
            LinearGradient(stops: [
                .init(color: .black.opacity(0.61), location: 0),
                .init(color: .black.opacity(0.23), location: 0.45),
                .init(color: .clear, location: 1)
            ], startPoint: UnitPoint(x: 1, y: 0.5), endPoint: UnitPoint(x: 0.12, y: 0.5))
            .environment(\.layoutDirection, .leftToRight)
            // Use the Mac blend stops on one strip behind the shelf, never on its cards.
            GeometryReader { box in
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                        .mask(LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.16), location: 0.22),
                            .init(color: .black.opacity(0.85), location: 0.55),
                            .init(color: .black, location: 0.78)
                        ], startPoint: .top, endPoint: .bottom))
                    TVTheme.ink.mask(LinearGradient(stops: [
                        .init(color: Color.white.opacity(0), location: 0),
                        .init(color: Color.white.opacity(0.12), location: 0.24),
                        .init(color: Color.white.opacity(0.54), location: 0.50),
                        .init(color: Color.white.opacity(0.80), location: 0.72),
                        .init(color: Color.white, location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                }
                .frame(height: box.size.height * 0.31)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .allowsHitTesting(false)
            Rectangle().fill(.regularMaterial).opacity(belowFold ? 1 : 0)
            TVTheme.ink.opacity(belowFold ? 0.57 : 0)
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: belowFold)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: url)
    }
}

/// Year · rating · length · quality, as on the Apple TV app's product pages.
struct FactsLine: View {
    let facts: [String]
    var body: some View {
        HStack(spacing: 18) {
            ForEach(Array(facts.enumerated()), id: \.offset) { index, value in
                if index > 0 { Circle().fill(.white.opacity(0.45)).frame(width: 5, height: 5) }
                if value.hasPrefix("IMDb ") {
                    Text("IMDb").font(.caption2.bold()).foregroundStyle(.black)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(Color(red: 1, green: 0.8, blue: 0.2), in: RoundedRectangle(cornerRadius: 6))
                    Text(String(value.dropFirst(5))).fontWeight(.heavy).foregroundStyle(.white)
                } else if value.hasPrefix("★") {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                    Text(String(value.dropFirst(2))).fontWeight(.heavy).foregroundStyle(.white)
                } else { Text(value) }
            }
        }
        .font(.callout.weight(.bold))
        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
        .foregroundStyle(.white.opacity(0.92))
        .lineLimit(1).minimumScaleFactor(0.72)
    }
}

/// A list of options to choose one from, shown in a glass popup.
struct TVPopup: Identifiable {
    let id = UUID()
    let title: String
    let options: [(id: String, title: String)]
    let selected: String
    let choose: (String) -> Void
}

/// The popup: a glass panel in the middle of the screen over a dimmed app; the chosen option has a checkmark and
/// the focus when it opens; Menu closes it.
struct TVOptionsPopup: View {
    let popup: TVPopup
    let close: () -> Void
    @FocusState private var focused: String?
    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(popup.title).font(.title3.weight(.semibold)).padding(.bottom, 10)
                ScrollView(.vertical) {
                    VStack(spacing: 12) {
                        ForEach(popup.options, id: \.id) { option in
                            Button {
                                popup.choose(option.id)
                                close()
                            } label: {
                                HStack(spacing: 20) {
                                    Text(option.title).font(.callout.weight(.medium))
                                    Spacer(minLength: 20)
                                    Image(systemName: "checkmark").font(.callout.weight(.bold))
                                        .opacity(option.id == popup.selected ? 1 : 0)
                                }
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity)
                            }
                            .focused($focused, equals: option.id)
                            .accessibilityLabel(option.title)
                            .accessibilityIdentifier("tv.popup.option.\(option.id)")
                        }
                    }
                    .padding(.vertical, 14).padding(.horizontal, 24)
                }
                .scrollClipDisabled()
                .frame(maxHeight: 640)
            }
            .padding(.vertical, 40).padding(.horizontal, 30)
            .frame(width: 760)
            .fixedSize(horizontal: false, vertical: true)
            .tvGlass(in: RoundedRectangle(cornerRadius: 48, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 40, y: 20)
            .focusSection()
            .defaultFocus($focused, popup.selected)
            .onExitCommand(perform: close)
        }
        // The app behind is disabled only as the popup appears, so focus is moved in by hand.
        .task {
            for _ in 0..<5 where focused == nil {
                try? await Task.sleep(for: .milliseconds(120))
                focused = popup.options.contains { $0.id == popup.selected } ? popup.selected : popup.options.first?.id
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
    }
}

// Liquid Glass on tvOS 26 and later where the SDK has it; a material on older systems or SDKs.
#if compiler(>=6.2)
extension View {
    @ViewBuilder func tvGlass<S: Shape>(in shape: S) -> some View {
        if #available(tvOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
        }
    }
    /// A glass button (tvOS 26); the standard bordered capsule before it.
    @ViewBuilder func tvGlassButton() -> some View {
        if #available(tvOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonBorderShape(.capsule)
        }
    }
}
#else
extension View {
    func tvGlass<S: Shape>(in shape: S) -> some View { background(.regularMaterial, in: shape) }
    func tvGlassButton() -> some View { buttonBorderShape(.capsule) }
}
#endif

/// No system backdrop around artwork: the card owns its single focus border and white title.
struct TVArtworkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(.white).opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Circular secondary actions with a visible, bounded remote focus state.
struct TVCircleButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(focused ? .black : .white)
            .background(focused ? Color.white : Color.white.opacity(0.16), in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(focused ? 1 : 0.35), lineWidth: 2) }
            .scaleEffect(configuration.isPressed ? 0.96 : (focused && !reduceMotion ? 1.08 : 1))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: focused)
    }
}

/// Twice the Mac control metrics, with room for the native living-room focus lift.
struct TVGlassAction: ButtonStyle {
    var prominent = false
    var icon = false
    var highlighted = false
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let active = focused || highlighted
        let tint = prominent ? Color.white.opacity(0.86) : Color.black.opacity(0.28)
        configuration.label
            .font(.system(size: icon ? 32 : 28, weight: icon ? .medium : .semibold))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, icon ? 0 : 30)
            .frame(width: icon ? 72 : nil, height: 72)
            .foregroundStyle(prominent ? Color.black : .white)
            .contentShape(Capsule())
            .modifier(TVActionMaterial(tint: tint, prominent: prominent))
            .overlay(Capsule().strokeBorder(.white.opacity(active ? 1 : 0.16), lineWidth: active ? 4 : 1))
            .shadow(color: .black.opacity(active ? 0.42 : 0.18), radius: active ? 13 : 5, y: 4)
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.97 : active ? 1.06 : 1))
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: active)
    }
}

private struct TVActionMaterial: ViewModifier {
    let tint: Color
    let prominent: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if #available(tvOS 26, *) {
            content.glassEffect(.regular.tint(tint).interactive(), in: Capsule())
                .environment(\.colorScheme, prominent ? .light : .dark)
        } else {
            content.background(tint, in: Capsule()).background(.regularMaterial, in: Capsule())
        }
    }
}
