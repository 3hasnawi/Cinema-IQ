import SwiftUI
import CinemaCore

/// The title opens details. Moving down exposes direct playback and watchlist actions.
struct TVFeaturedHero: View {
    let media: Media?
    let info: OMDbInfo?
    let branding: TVBranding?
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerPresenter
    let count: Int
    let index: Int
    var focused: FocusState<Bool>.Binding
    let loading: Bool
    let error: String?
    let retry: () -> Void
    let open: (Media) -> Void
    let move: (Int) -> Void

    var body: some View {
        Group {
            if let media {
                VStack(alignment: .leading, spacing: 23) {
                    Spacer(minLength: 10)
                    Button { open(media) } label: {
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
                                Text(media.overview).font(.callout).foregroundStyle(.white.opacity(0.88))
                                    .lineLimit(2).multilineTextAlignment(.leading)
                                    .frame(maxWidth: 855, alignment: .leading)
                            }
                            Label("التفاصيل", systemImage: "info.circle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(focused.wrappedValue ? .white : .white.opacity(0.6))
                                .padding(.horizontal, 16).padding(.vertical, 7)
                                .background(.white.opacity(focused.wrappedValue ? 0.22 : 0), in: Capsule())
                                .overlay { Capsule().stroke(.white.opacity(focused.wrappedValue ? 0.65 : 0), lineWidth: 2) }
                        }
                        .id(media.id)
                        .transition(.opacity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TVArtworkButtonStyle())
                    .focusEffectDisabled()
                    .focused(focused)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(media.title)
                    .accessibilityValue("\(index + 1) من \(count)")
                    .accessibilityHint("يمين ويسار لتغيير العمل، واضغط للاطلاع على التفاصيل، وأسفل لعرض القوائم.")
                    .accessibilityIdentifier("tv.home.showcase")
                    .onMoveCommand { direction in
                        switch direction {
                        case .left: move(1)
                        case .right: move(-1)
                        default: break
                        }
                    }
                    HStack(spacing: 28) {
                        Button { player.play(media) } label: {
                            Label(library.fraction(media) > 0 ? "متابعة المشاهدة" : "مشاهدة", systemImage: "play.fill")
                                .frame(minWidth: 205)
                        }
                        .buttonBorderShape(.capsule)
                        .accessibilityIdentifier("tv.home.play")
                        Button { library.toggle(media) } label: {
                            Label(library.isFavorite(media) ? "في قائمتي" : "أضف إلى قائمتي",
                                  systemImage: library.isFavorite(media) ? "checkmark" : "plus")
                                .frame(minWidth: 235)
                        }
                        .accessibilityIdentifier("tv.home.favorite")
                    }
                    .font(.callout.weight(.semibold))
                    .tvGlassButton()
                    .padding(.top, 4)
                }
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            } else if loading {
                ProgressView("جارٍ تحميل الأعمال…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
