import SwiftUI
import CinemaCore

/// Keep focus with the player and leave the lower third clear for scrubbing and captions.
struct TVPauseInformation: View {
    let media: Media
    let series: Media?
    let info: OMDbInfo?
    let remaining: Double?
    let rate: Float

    private var cast: String {
        (info?.actors ?? "").split(separator: ",").prefix(3)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "، ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 14) {
                Image(systemName: "pause.fill").foregroundStyle(TVTheme.accent)
                Text("إيقاف مؤقت")
                if let remaining, remaining.isFinite, remaining > 0 {
                    Circle().frame(width: 5, height: 5)
                    Text("متبقي \(Int(ceil(remaining / 60))) د")
                    if rate > 0 {
                        let end = Date.now.addingTimeInterval(remaining / Double(rate))
                        Text("ينتهي الساعة \(end, style: .time)")
                    }
                }
            }
            .font(.system(size: 25, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            Text(series?.title ?? media.title)
                .font(.system(size: 60, weight: .bold))
                .lineLimit(2).minimumScaleFactor(0.72)
                .accessibilityIdentifier("tv.player.pausedTitle")
            if media.episode > 0 {
                Text([media.subtitle, media.episodeTitle].filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.system(size: 32, weight: .semibold)).lineLimit(1)
            }
            FactsLine(facts: DisplayFormat.facts(media, imdb: info?.imdbRating))
            if !media.overview.isEmpty {
                Text(media.overview).font(.system(size: 30)).lineSpacing(5)
                    .foregroundStyle(.white.opacity(0.9)).lineLimit(3)
                    .accessibilityIdentifier("tv.player.pausedOverview")
            }
            if !cast.isEmpty {
                HStack(spacing: 16) {
                    Text("بطولة").foregroundStyle(TVTheme.accent)
                    Text(cast).lineLimit(1).minimumScaleFactor(0.8)
                }.font(.system(size: 26, weight: .medium))
                .accessibilityIdentifier("tv.player.cast")
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: 890, alignment: .leading)
        .padding(.top, 84).padding(.horizontal, 94)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            LinearGradient(colors: [.black.opacity(0.86), .black.opacity(0.54), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.46),
                                             .init(color: .clear, location: 0.78)],
                                     startPoint: .top, endPoint: .bottom))
        }
        .environment(\.layoutDirection, .rightToLeft)
        .ignoresSafeArea()
    }
}
