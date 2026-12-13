import SwiftUI
import CinemaCore

/// Movies or Series of the chosen source as a paged poster grid.
struct TVCatalogView: View {
    let series: Bool
    @AppStorage(SourcePreference.key) private var sourceName = SourcePreference.fallback.rawValue
    var body: some View {
        TVGrid(source: SourcePreference.source(sourceName), series: series, query: "",
               title: series ? "مسلسلات" : "أفلام")
            .id(sourceName)
    }
}

/// Local suggestions stay scoped to the active library. The provider only receives the confirmed query.
struct TVSearchView: View {
    @AppStorage(SourcePreference.key) private var sourceName = SourcePreference.fallback.rawValue
    @EnvironmentObject private var library: LibraryStore
    @State private var query = ""
    private var suggestions: [String] {
        var seen = Set<String>()
        return (Array(library.recent.prefix(24)) + Array(library.favorites.prefix(24)))
            .filter { ($0.isSeries || $0.episode > 0) == series }
            .map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    @State private var series = false
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                TVKeyboardField(title: "اسم الفيلم أو المسلسل", text: $query, returnKey: .search,
                                suggestions: suggestions)
                    .accessibilityIdentifier("tv.search.input")
                if !trimmed.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("مسح البحث")
                }
            }.frame(maxWidth: 1150).padding(.vertical, 28)
            Picker("النوع", selection: $series) {
                Text("أفلام").tag(false)
                Text("مسلسلات").tag(true)
            }
            .pickerStyle(.segmented).frame(maxWidth: 600).padding(.bottom, 20)
            if trimmed.isEmpty {
                ContentUnavailableView("ابحث في \(SourcePreference.source(sourceName).title)", systemImage: "magnifyingglass",
                                       description: Text("اكتب اسم الفيلم أو المسلسل."))
            } else {
                TVGrid(source: SourcePreference.source(sourceName), series: series, query: trimmed, title: nil)
                    .id("\(sourceName)/\(series)/\(trimmed)")
            }
        }
        .background(TVTheme.ink.ignoresSafeArea())
    }
}

/// Paged grid: the next page loads when the last card comes on screen.
struct TVGrid: View {
    let source: ContentSource
    let series: Bool
    let query: String
    let title: String?
    @State private var items: [Media] = []
    @State private var page = 0
    @State private var more = true
    @State private var loading = false
    @State private var message: String?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 40, alignment: .top), count: 6)

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 30) {
                if let title {
                    Text(title).font(.largeTitle.bold())
                    Text(source.title).font(.callout).foregroundStyle(.secondary).padding(.top, -24)
                }
                LazyVGrid(columns: columns, spacing: 50) {
                    ForEach(items) { media in
                        PosterLockup(media: media, perRow: nil)
                            .onAppear { if media.id == items.last?.id { Task { await load() } } }
                    }
                }
                .focusSection()
                if loading { ProgressView().frame(maxWidth: .infinity).padding(40) }
                else if let message { ErrorState(message: message) { Task { await load() } } }
                else if items.isEmpty && !more {
                    ContentUnavailableView("لا توجد نتائج", systemImage: "magnifyingglass", description: Text("جرّب كلمة أخرى أو مصدراً آخر."))
                }
            }
            .padding(.vertical, 30)
        }
        .scrollClipDisabled()
        .background(TVTheme.ink.ignoresSafeArea())
        .task {
            guard items.isEmpty else { return }
            // Typing restarts this view, so a search runs once the viewer pauses.
            if !query.isEmpty {
                try? await Task.sleep(for: .milliseconds(450))
                if Task.isCancelled { return }
            }
            await load()
        }
    }

    private func load() async {
        guard !loading, more else { return }
        loading = true; message = nil
        defer { loading = false }
        do {
            let result = try await SourceClient().catalog(source, series: series, query: query, page: page + 1)
            guard !Task.isCancelled else { return }
            let existing = Set(items.map(\.id))
            let additions = result.filter { !existing.contains($0.id) }
            items.append(contentsOf: additions)
            page += 1
            more = !additions.isEmpty && source != .dawwirli
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { message = error.localizedDescription }
        }
    }
}

/// Continue watching, My List and finished titles.
struct TVLibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 50) {
                Text("مكتبتي").font(.largeTitle.bold())
                if library.recent.isEmpty && library.favorites.isEmpty && library.watched.isEmpty {
                    ContentUnavailableView("مكتبتك فارغة", systemImage: "books.vertical",
                                           description: Text("أضف أعمالاً إلى «قائمتي» من صفحة العمل، وتظهر هنا ما تشاهده."))
                        .padding(.top, 120)
                }
                if !library.recent.isEmpty {
                    TVShelf(title: "تابع المشاهدة") { ForEach(library.recent) { ContinueLockup(media: $0) } }
                }
                if !library.favorites.isEmpty {
                    TVShelf(title: "قائمتي") { ForEach(library.favorites) { PosterLockup(media: $0) } }
                }
                if !library.watched.isEmpty {
                    TVShelf(title: "شوهد") { ForEach(library.watched.prefix(40)) { PosterLockup(media: $0) } }
                }
            }
            .padding(.vertical, 30)
        }
        .scrollClipDisabled()
        .background(TVTheme.ink.ignoresSafeArea())
    }
}
