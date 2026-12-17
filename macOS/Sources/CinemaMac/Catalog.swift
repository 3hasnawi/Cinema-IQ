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
