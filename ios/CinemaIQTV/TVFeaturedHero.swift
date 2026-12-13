import SwiftUI
import CinemaCore

/// One focus target over the full-screen artwork. There are no featured thumbnails or card containers.
struct TVFeaturedHero: View {
    let media: Media?
    let info: OMDbInfo?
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
                Button { open(media) } label: {
                    VStack(alignment: .leading, spacing: 16) {
                        Spacer(minLength: 0)
                        Text(media.title)
                            .font(.system(size: 76, weight: .bold))
                            .lineLimit(2).minimumScaleFactor(0.7)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: 960, alignment: .leading)
                        FactsLine(facts: DisplayFormat.facts(media, imdb: info?.imdbRating))
                        if !media.overview.isEmpty {
                            Text(media.overview).font(.callout).foregroundStyle(.white.opacity(0.8))
                                .lineLimit(2).multilineTextAlignment(.leading)
                                .frame(maxWidth: 900, alignment: .leading)
                        }
                        Label("عرض التفاصيل", systemImage: "info.circle.fill")
                            .font(.headline)
                            .foregroundStyle(focused.wrappedValue ? Color.black : Color.white)
                            .padding(.horizontal, 30).padding(.vertical, 15)
                            .background(focused.wrappedValue ? Color.white : Color.white.opacity(0.16), in: Capsule())
                        if count > 1 {
                            HStack(spacing: 10) {
                                ForEach(0..<count, id: \.self) { position in
                                    Capsule()
                                        .fill(.white.opacity(position == index ? 0.95 : 0.35))
                                        .frame(width: position == index ? 28 : 8, height: 8)
                                }
                            }
                            .padding(.top, 10)
                            .accessibilityHidden(true)
                        }
                    }
                    .padding(.bottom, 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
