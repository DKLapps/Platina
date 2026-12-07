import CryptoKit
import Foundation
import ImageIO
import OSLog
import PSNKit
import UIKit
import UniformTypeIdentifiers

/// The app's pictures (game art, logos, trophy icons, avatars), each loaded once: in memory while
/// the app runs, on disk between launches (Caches, which iOS may empty when it needs the room).
/// DesignKit's `RemotePhoto` loads through it (`DesignKitPhotoLoader`, wired in `PlatinaApp`), so
/// a picture seen before shows at once, with no skeleton and no download. PSN's servers send a
/// copy at the size it is shown at (`PSNImageURL.sized`), and the disk keeps it as HEIC: a
/// game's trophy icons took 20 MB to download and 6 MB of disk, and the disk's 300 MB ran out
/// after a few dozen games, so older pictures were downloaded again.
@MainActor
final class PhotoCache {
    static let shared = PhotoCache()

    /// The longest side a picture is decoded at: a 13-inch iPad's width at 2×, so a 4K key art
    /// does not take 33 MB of memory for a phone's screen.
    nonisolated static let maxPixelSize = 2752

    /// The longest side for a kind of picture, by its key: what its largest place on screen needs
    /// at 3×. A game's or a trophy's icon in a list is at most 72 pt (216 px; PSN's copy is
    /// 230): decoded at 512 px each took 1 MB, sixty of them a game, and pushed the library's
    /// icons out of memory. A trophy's own screen shows its icon at 180 pt.
    nonisolated static func pixelSize(for key: String) -> Int {
        switch true {
        case key.hasPrefix("game-character-"): 1320
        case key.hasPrefix("game-logo-"): 1000
        case key.hasPrefix("game-backdrop-"), key.hasPrefix("game-art-"), key.hasPrefix("game-cover-"): maxPixelSize
        case key.hasPrefix("game-"), key.hasPrefix("trophy-row-"): 230
        case key.hasPrefix("trophy-"): 540
        case key.hasPrefix("avatar-"): 300
        default: maxPixelSize
        }
    }
    /// What the decoded pictures may take in memory before the oldest go.
    private static let memoryLimit = 160 * 1024 * 1024
    /// What the pictures may take on disk; the least recently used go first, at launch.
    nonisolated static let diskLimit = 300 * 1024 * 1024

    private let memory = NSCache<NSString, UIImage>()
    /// One download per picture, however many views ask for it at once (the hero draws its art
    /// twice: sharp and blurred).
    private var loading: [String: Task<DecodedPhoto?, Never>] = [:]
    /// Pictures that failed lately: not asked for again each time their row scrolls back.
    private var failedAt: [String: Date] = [:]
    private static let retryAfter: TimeInterval = 300
    nonisolated let directory: URL

    nonisolated private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        // The pictures are kept here, not in URLCache's small shared cache.
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private init() {
        memory.totalCostLimit = Self.memoryLimit
        directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let directory = directory
        Task.detached(priority: .background) {
            Self.trimDisk(directory: directory, limit: Self.diskLimit)
        }
    }

    /// The picture for `key` if it is in memory: `DesignKitPhotoLoader.cached`.
    func cached(_ key: String) -> UIImage? {
        memory.object(forKey: key as NSString)
    }

    /// The picture for `key`: from memory, else from disk, else downloaded from `url` and kept.
    func image(key: String, url: URL) async -> UIImage? {
        if let image = cached(key) { return image }
        if let task = loading[key] { return await task.value?.image }
        if let failed = failedAt[key], Date().timeIntervalSince(failed) < Self.retryAfter { return nil }
        let directory = directory
        let pixelSize = Self.pixelSize(for: key)
        let url = PSNImageURL.sized(url, pixels: pixelSize)
        let task = Task.detached(priority: .userInitiated) {
            await Self.load(file: Self.file(for: key, in: directory), url: url, pixelSize: pixelSize)
        }
        loading[key] = task
        let photo = await task.value
        loading[key] = nil
        guard let photo else {
            failedAt[key] = Date()
            return nil
        }
        failedAt[key] = nil
        memory.setObject(photo.image, forKey: key as NSString, cost: photo.cost)
        return photo.image
    }

    // MARK: Off the main thread

    nonisolated private static func load(file: URL, url: URL, pixelSize: Int) async -> DecodedPhoto? {
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe), let photo = decode(data, pixelSize: pixelSize) {
            // Recently used: the disk trim keeps it.
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return photo
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let photo = decode(data, pixelSize: pixelSize) else {
                Logger.photos.error("Picture not loaded: \(url.host() ?? "", privacy: .public) \((response as? HTTPURLResponse)?.statusCode ?? 0)")
                return nil
            }
            // Kept at the size it is shown at: the 4K original decoded again on every miss of the
            // memory cache took a few hundred milliseconds and 33 MB.
            try? (encoded(photo.image) ?? data).write(to: file, options: .atomic)
            return photo
        } catch {
            Logger.photos.error("Picture not loaded: \(url.host() ?? "", privacy: .public) \((error as? URLError)?.code.rawValue ?? 0)")
            return nil
        }
    }

    /// Decodes and, if it is larger, downsamples the picture now, so drawing it costs nothing.
    nonisolated private static func decode(_ data: Data, pixelSize: Int) -> DecodedPhoto? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return DecodedPhoto(image: UIImage(cgImage: image), cost: image.bytesPerRow * image.height)
    }

    /// The picture at its shown size for the disk: HEIC, half of JPEG and a fifth of PNG, see-through
    /// where the picture is (a trophy's icon, a logo, a character). PNG or JPEG where HEIC cannot
    /// be written or loses the see-through part.
    nonisolated private static func encoded(_ image: UIImage) -> Data? {
        guard let cgImage = image.cgImage else { return nil }
        let opaque = switch cgImage.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: true
        default: false
        }
        if let heic = heic(cgImage), opaque || hasAlpha(heic) { return heic }
        return opaque ? image.jpegData(compressionQuality: 0.9) : image.pngData()
    }

    nonisolated private static func heic(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    nonisolated private static func hasAlpha(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return false }
        return properties[kCGImagePropertyHasAlpha] as? Bool == true
    }

    /// The picture's file: named by its key (v2: kept at its shown size, in any format the decoder
    /// reads; the originals of v1 go with the disk trim).
    nonisolated private static func file(for key: String, in directory: URL) -> URL {
        let digest = SHA256.hash(data: Data("v2|\(key)".utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest)
    }

    /// Removes the least recently used pictures until the folder is under `limit`.
    nonisolated private static func trimDisk(directory: URL, limit: Int) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .totalFileAllocatedSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: .skipsHiddenFiles
        ) else { return }
        var entries = files.compactMap { file -> (url: URL, date: Date, size: Int)? in
            guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
            return (file, values.contentModificationDate ?? .distantPast, values.totalFileAllocatedSize ?? 0)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > limit else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries where total > limit {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }
}

/// A decoded picture handed from the loading task to the main actor.
private struct DecodedPhoto: @unchecked Sendable {
    let image: UIImage
    let cost: Int
}

private extension Logger {
    static let photos = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Platina", category: "Photos")
}
