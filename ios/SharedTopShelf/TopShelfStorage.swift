import Foundation
import Security
import CinemaCore

/// The extension sees one small, atomic snapshot of the active profile, not the app's private preferences.
enum TVShelfStorage {
    static let fileName = "top-shelf-v1.json"
    static var sharedURL: URL? {
        guard let group = TVShelfConfiguration.groupIdentifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(fileName)
    }
    static var enabled: Bool { sharedURL != nil || TVShelfConfiguration.metadataGroup != nil }
    private static var metadataQuery: [String: Any]? {
        guard let group = TVShelfConfiguration.metadataGroup else { return nil }
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrAccessGroup as String: group,
                kSecAttrService as String: "CinemaIQ.TopShelf", kSecAttrAccount as String: fileName,
                kSecAttrSynchronizable as String: false]
    }
    static func sharedSnapshot() -> TopShelfSnapshot? {
        if let url = sharedURL { return read(url) }
        guard var query = metadataQuery else { return nil }
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count <= 128 * 1024,
              let snapshot = try? JSONDecoder().decode(TopShelfSnapshot.self, from: data),
              snapshot.usable() else { return nil }
        return snapshot
    }
    static func saveShared(_ snapshot: TopShelfSnapshot) throws -> Bool {
        if let url = sharedURL { try write(snapshot, to: url); return true }
        guard let query = metadataQuery else { return false }
        let data = try JSONEncoder().encode(snapshot)
        guard data.count <= 128 * 1024 else { return false }
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status != errSecItemNotFound { return status == errSecSuccess }
        var item = query
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        item[kSecValueData as String] = data
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    static func read(_ url: URL?) -> TopShelfSnapshot? {
        guard let url, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 128 * 1024,
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(TopShelfSnapshot.self, from: data),
              value.usable() else { return nil }
        return value
    }
    static func write(_ value: TopShelfSnapshot, to url: URL) throws {
        let data = try JSONEncoder().encode(value)
        guard data.count <= 128 * 1024 else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        var file = url
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }
}

actor TVShelfWriter {
    private var lastSequence = 0
    func write(_ value: TopShelfSnapshot, sequence: Int) -> Bool {
        guard sequence >= lastSequence, TVShelfStorage.enabled else { return false }
        lastSequence = sequence
        do { return try TVShelfStorage.saveShared(value) } catch { return false }
    }
}
