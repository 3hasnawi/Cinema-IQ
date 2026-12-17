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

    private var story: String {
        if !media.overview.isEmpty { return media.overview }
        if let plot = info?.plot, !plot.isEmpty, plot != "N/A" { return plot }
        return series?.overview ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(series?.title ?? media.title)
                .font(.system(size: 64, weight: .bold))
                .lineLimit(2).minimumScaleFactor(0.72)
                .accessibilityIdentifier("tv.player.pausedTitle")
            if media.episode > 0 {
                Text([media.subtitle, media.episodeTitle].filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.system(size: 30, weight: .semibold)).lineLimit(1)
            }

            FactsLine(facts: DisplayFormat.facts(series ?? media, imdb: info?.imdbRating))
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
            if !story.isEmpty {
                Text(story).font(.system(size: 28)).lineSpacing(4)
                    .foregroundStyle(.white.opacity(0.94)).lineLimit(2)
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
        .shadow(color: .black.opacity(0.9), radius: 3, y: 2)
        .shadow(color: .black.opacity(0.65), radius: 12, y: 3)
        .frame(maxWidth: 890, alignment: .leading)
        .padding(.top, 84).padding(.horizontal, 94)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, .rightToLeft)
        .ignoresSafeArea()
    }
}
