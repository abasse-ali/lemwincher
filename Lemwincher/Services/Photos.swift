import ImageIO
import UIKit

/// Photos des produits et logos des magasins : en mémoire à la taille affichée, et sur l'iPhone pour les ouvertures
/// suivantes. Les listes défilent sans les redemander.
enum Photos {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 40 << 20
        return cache
    }()

    /// Adresses sans image (enseigne sans logo) : demandées une seule fois par ouverture.
    private static let missing = Memo<Bool>()

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("photos")
        config.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 150 << 20, directory: folder)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 20
        config.httpAdditionalHeaders = ["User-Agent": "Lemwincher/1.0 (iOS)"]
        return URLSession(configuration: config)
    }()

    static func cached(_ url: URL, pixels: Int) -> UIImage? {
        memory.object(forKey: key(url, pixels))
    }

    static func load(_ url: URL, pixels: Int) async -> UIImage? {
        if let known = cached(url, pixels: pixels) { return known }
        guard !missing.contains(url.absoluteString),
              let (data, response) = try? await session.data(from: url) else { return nil }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let image = thumbnail(data, pixels: pixels) else {
            // Un serveur débordé (429, 5xx) aura peut-être la photo plus tard.
            if status != 429 && status < 500 { missing.insert(true, for: url.absoluteString) }
            return nil
        }
        let cost = Int(image.size.width * image.size.height) * 4
        memory.setObject(image, forKey: key(url, pixels), cost: cost)
        return image
    }

    /// Décodée tout de suite, pas plus grande qu'à l'écran.
    private static func thumbnail(_ data: Data, pixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    private static func key(_ url: URL, _ pixels: Int) -> NSString { "\(pixels)|\(url.absoluteString)" as NSString }
}
