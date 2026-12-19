import SwiftUI
import CinemaCore

/// tvOS owns the transport bar and remote focus. Keep the pause artwork above its controls.
struct TVPauseInformation: View {
    let media: Media
    let series: Media?
    let info: OMDbInfo?
    let branding: TVBranding?

    private var work: Media { series ?? media }

    private var story: String {
        [work.overview, media.overview, info?.plot ?? "", branding?.description ?? ""]
            .first { !$0.isEmpty && $0 != "N/A" } ?? ""
    }

    private var facts: [String] {
        let rating = [info?.imdbRating, branding?.imdbRating].compactMap { $0 }
            .first { (Double($0) ?? 0) > 0 }
        var items = DisplayFormat.facts(work, imdb: rating)
        if let rating, let score = Double(work.rating), score > 0, score != Double(rating) {
            items.insert("★ " + work.rating, at: 0)
        }
        return items
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                TVTitleMark(title: work.title, logo: branding?.mark ?? "", compact: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(work.title)
                    .accessibilityIdentifier("tv.player.pausedTitle")
                Spacer(minLength: 20)
                VStack(alignment: .leading, spacing: 14) {
                    if !facts.isEmpty {
                        FactsLine(facts: facts)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("tv.player.pausedRatings")
                    }
                    if !story.isEmpty {
                        Text(story).font(.system(size: 28, weight: .light)).shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                            .lineSpacing(4).lineLimit(3).multilineTextAlignment(.leading)
                            .accessibilityIdentifier("tv.player.pausedOverview")
                    }
                }
                .frame(width: min(825, proxy.size.width * 0.46), alignment: .leading)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.85), radius: 4, y: 2)
            .padding(.top, proxy.size.height * 0.075)
            .padding(.bottom, proxy.size.height * 0.33)
            .padding(.leading, proxy.size.width * 0.05)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                LinearGradient(colors: [.black.opacity(0.55), .clear],
                               startPoint: .leading, endPoint: .center)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.66),
                                                  .init(color: .clear, location: 0.76)],
                                         startPoint: .top, endPoint: .bottom))
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .ignoresSafeArea()
    }
}
