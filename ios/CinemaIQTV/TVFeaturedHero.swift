import SwiftUI
import CinemaCore

/// The title opens details. Moving down exposes direct playback and watchlist actions.
struct TVFeaturedHero: View {
    let openSidebar: (() -> Void)?
    let seasons: [Season]
    let media: Media?
    let info: OMDbInfo?
    let branding: TVBranding?
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerPresenter
    @Binding var trailerWindow: TVTrailerRequest?
    @AppStorage("tv.preview.muted") private var muted = true
    let previewing: Bool
    let togglePreview: () -> Void
    let count: Int
    let index: Int
    var focused: FocusState<Bool>.Binding
    let loading: Bool
    let error: String?
    let retry: () -> Void
    let open: (Media) -> Void
    let move: (Int) -> Void

    private func youtube(_ media: Media) -> URL? {
        guard let id = media.youtubeTrailerID ?? branding?.trailerStreams?.first?.ytId else { return nil }
        return YouTubeTrailer.appURL(videoID: id)
    }

    var body: some View {
        Group {
            if let media {
                VStack(alignment: .leading, spacing: 23) {
                    Spacer(minLength: 10)
                    ZStack(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 19) {
                            HStack(spacing: 14) {
                                Capsule().fill(TVTheme.accent).frame(width: 36, height: 5)
                                Text("اختيارات السينما").font(.caption.bold())
                                ForEach(0..<count, id: \.self) { position in
                                    Capsule().fill(.white.opacity(position == index ? 1 : 0.36))
                                        .frame(width: position == index ? 34 : 8, height: 8)
                                }
                            }.foregroundStyle(.white.opacity(0.9))
                            TVTitleMark(title: media.title, logo: branding?.mark ?? "")
                            FactsLine(facts: DisplayFormat.facts(media, imdb: info?.imdbRating ?? branding?.imdbRating))
                            if !media.overview.isEmpty {
                                Text(media.overview).font(.system(size: 26, weight: .light)).shadow(color: .black.opacity(0.55), radius: 3, y: 1).foregroundStyle(.white.opacity(0.88))
                                    .lineLimit(2).multilineTextAlignment(.leading)
                                    .frame(maxWidth: 855, alignment: .leading)
                            }
                        }
                        .id(media.id)
                        .transition(.opacity)
                        .contentShape(Rectangle())
                        .accessibilityHidden(true)
                    }
                    // Keep the focus target alive across animated artwork changes.
                    .overlay {
                        HeroRemoteTarget(openSidebar: openSidebar, title: media.title, position: "\(index + 1) من \(count)",
                                         select: { open(media) }, move: move)
                            .focused(focused)
                    }
                    HStack(spacing: 20) {
                        Button {
                            if !media.isSeries { player.play(media) }
                            else if let target = PlayTarget.pick(seasons, library: library) {
                                player.play(target, queue: seasons.flatMap(\.episodes), series: media)
                            } else { open(media) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.fill")
                                    .background(GeometryReader { proxy in
                                        let rect = proxy.frame(in: .named("cinemaRoot"))
                                        Color.clear.preference(key: WatchPoint.self, value: CGPoint(x: rect.midX, y: rect.midY))
                                    })
                                Text("مشاهدة")
                            }
                        }
                        .buttonStyle(TVGlassAction(prominent: true))
                        .accessibilityIdentifier("tv.home.play")
                        Button { open(media) } label: { Label("التفاصيل", systemImage: "info.circle") }
                            .buttonStyle(TVGlassAction(highlighted: focused.wrappedValue))
                            .accessibilityIdentifier("tv.home.details")
                        Button { library.toggle(media) } label: {
                            Image(systemName: library.isFavorite(media) ? "checkmark" : "plus")
                        }
                        .buttonStyle(TVGlassAction(icon: true))
                        .accessibilityLabel(library.isFavorite(media) ? "إزالة من قائمتي" : "إضافة إلى قائمتي")
                        .accessibilityIdentifier("tv.home.favorite")
                        if previewing {
                            Button { muted.toggle() } label: { Image(systemName: muted ? "speaker.slash" : "speaker.wave.2") }
                                .buttonStyle(TVGlassAction(icon: true))
                                .accessibilityLabel(muted ? "تشغيل صوت الإعلان" : "كتم الإعلان")
                            Button(action: togglePreview) { Image(systemName: "xmark") }
                                .buttonStyle(TVGlassAction(icon: true)).accessibilityLabel("إغلاق الإعلان")
                        } else if media.trailerURL != nil || youtube(media) != nil {
                            Button {
                                if let url = media.trailerURL ?? youtube(media) {
                                    trailerWindow = TVTrailerRequest(title: media.title, url: url)
                                }
                            } label: { Label("الإعلان", systemImage: "film") }
                            .buttonStyle(TVGlassAction())
                            .accessibilityIdentifier("tv.home.trailer")
                        }
                        Spacer(minLength: 15)
                        if count > 1 {
                            ForEach([-1, 1], id: \.self) { step in
                                Button { move(step) } label: {
                                    Image(systemName: step == 1 ? "chevron.left" : "chevron.right")
                                        .environment(\.layoutDirection, .leftToRight)
                                }
                                .accessibilityLabel(step == 1 ? "التالي" : "السابق")
                                .buttonStyle(TVGlassAction(icon: true))
                            }
                        }
                    }
                    .labelStyle(.titleAndIcon)
                    .focusEffectDisabled()
                    .padding(.vertical, 8)
                    .fullScreenCover(item: $trailerWindow) { TVTrailerWindow(request: $0) }
                }
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            } else if loading {
                ProgressView("جارٍ تحميل الأعمال…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusable().focusEffectDisabled()
                    .focused(focused)
                    .accessibilityIdentifier("tv.home.loading")
            } else if let error {
                ErrorState(message: error, retry: retry)
                    .frame(maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("لا توجد أعمال متاحة", systemImage: "film")
                } description: {
                    Text("أعد المحاولة أو اختر مصدرًا آخر من الإعدادات.")
                } actions: {
                    Button("إعادة المحاولة", action: retry)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Keep horizontal focus updates inside the carousel. Menu and vertical presses
/// still go to the native tab sidebar and to the play/list row.
private struct HeroRemoteTarget: UIViewRepresentable {
    let openSidebar: (() -> Void)?
    let title: String
    let position: String
    let select: () -> Void
    let move: (Int) -> Void

    final class Target: UIButton, UIGestureRecognizerDelegate {
        var openSidebar: (() -> Void)?
        var select: (() -> Void)?
        var move: ((Int) -> Void)?
        override var canBecomeFocused: Bool { true }
        override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
            if context.previouslyFocusedView === self {
                if context.focusHeading.contains(.right) { move?(-1); return false }
                if context.focusHeading.contains(.left) { move?(1); return false }
            }
            return super.shouldUpdateFocus(in: context)
        }
        func installArrows(includeMenu: Bool) {
            for press in [UIPress.PressType.leftArrow, .rightArrow] + (includeMenu ? [.menu] : []) {
                let tap = UITapGestureRecognizer(target: self, action: #selector(arrow(_:)))
                tap.allowedPressTypes = [NSNumber(value: press.rawValue)]
                tap.allowedTouchTypes = []
                tap.delegate = self
                addGestureRecognizer(tap)
            }
        }
        @objc private func arrow(_ tap: UITapGestureRecognizer) {
            if tap.allowedPressTypes.first?.intValue == UIPress.PressType.menu.rawValue { openSidebar?(); return }
            move?(tap.allowedPressTypes.first?.intValue == UIPress.PressType.leftArrow.rawValue ? 1 : -1)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let press = gestureRecognizer.allowedPressTypes.first else { return false }
            return other.allowedPressTypes.contains(press)
        }
        @objc func activateTitle() { select?() }
        override func accessibilityActivate() -> Bool { select?(); return true }
    }
    func makeUIView(context: Context) -> Target {
        let view = Target(type: .custom)
        view.installArrows(includeMenu: openSidebar != nil)
        view.addTarget(view, action: #selector(Target.activateTitle), for: .primaryActionTriggered)
        view.isAccessibilityElement = true
        view.accessibilityTraits = .button
        view.accessibilityIdentifier = "tv.home.showcase"
        view.accessibilityHint = "يمين ويسار لتغيير العمل، واضغط للاطلاع على التفاصيل، وأسفل لعرض القوائم."
        return view
    }
    func updateUIView(_ view: Target, context: Context) {
        view.accessibilityLabel = title
        view.accessibilityValue = position
        view.openSidebar = openSidebar
        view.select = select
        view.move = move
    }
}
