import CinemaCore

struct Catalog {
    private(set) var items = [Media]()
    private(set) var next = 1
    private(set) var ended = false
    var failed = false
    mutating func append(_ page:[Media], source:ContentSource) {
        var ids = Set(items.map(\.id))
        let fresh = page.filter { ids.insert($0.id).inserted }
        items += fresh
        ended = fresh.isEmpty || source == .dawwirli
        next += 1
        failed = false
    }
}

extension Catalog {
    /// The two Vodu listings are independent. A failed category must not hide the other one.
    static func home(_ client: SourceClient, source: ContentSource) async -> [Shelf] {
        guard source == .vodu else {
            return (try? await client.home(source, prioritizeFeaturedMovies: true)) ?? []
        }
        async let films = try? client.catalog(.vodu, series: false, query: "", page: 1)
        async let shows = try? client.catalog(.vodu, series: true, query: "", page: 1)
        let lists = await (films, shows)
        return [
            Shelf(id: "movies", title: "أحدث الأفلام", items: lists.0 ?? []),
            Shelf(id: "series", title: "أحدث المسلسلات", items: lists.1 ?? [])
        ].filter { !$0.items.isEmpty }
    }
}
