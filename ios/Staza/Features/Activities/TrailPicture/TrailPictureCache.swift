import Foundation

/// Keeps finished pictures on the device. They show the area around home, so they stay in the caches folder, which is
/// not backed up, and go when the player signs out.
final class TrailPictureCache: @unchecked Sendable {
    /// Belongs to one player; what is saved with an old one is dropped.
    struct Session: Equatable, Sendable { fileprivate let number: Int }

    private let folder: URL
    private let maximumBytes: Int
    private let lock = NSLock()
    private var number = 0

    static let standardFolder = URL.cachesDirectory.appending(path: "trail-pictures", directoryHint: .isDirectory)

    init(folder: URL = standardFolder, maximumBytes: Int = 80_000_000) {
        self.folder = folder
        self.maximumBytes = maximumBytes
    }

    var session: Session { lock.withLock { Session(number: number) } }

    func data(_ key: String) -> Data? {
        lock.withLock {
            let url = file(key)
            guard let data = try? Data(contentsOf: url) else { return nil }
            // The pictures looked at last are kept longest.
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: url.path)
            return data
        }
    }

    func save(_ data: Data, as key: String, session: Session) {
        lock.withLock {
            guard session.number == number else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            trim()
        }
    }

    func clear() {
        lock.withLock {
            number += 1
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func file(_ key: String) -> URL { folder.appending(path: key + ".heic") }

    private func trim() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []).compactMap { url in
            (try? url.resourceValues(forKeys: keys)).map { (url: url, bytes: $0.fileSize ?? 0, used: $0.contentModificationDate ?? .distantPast) }
        }
        var bytes = files.reduce(0) { $0 + $1.bytes }
        for file in files.sorted(by: { $0.used < $1.used }) where bytes > maximumBytes {
            try? FileManager.default.removeItem(at: file.url)
            bytes -= file.bytes
        }
    }
}
