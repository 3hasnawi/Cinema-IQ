import TVServices

/// The system extension and native validation call the same bounded loader.
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        await TVShelfContentLoader.load()
    }
}
