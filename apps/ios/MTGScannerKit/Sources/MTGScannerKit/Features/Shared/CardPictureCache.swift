import Foundation

/// Fills the cache that `CachedAsyncImage` reads, so the next cards appear at once.
enum CardPictureCache {
    static func load(_ url: URL) async {
        let request = URLRequest(url: url)
        guard URLCache.shared.cachedResponse(for: request) == nil,
              let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return }
        URLCache.shared.storeCachedResponse(CachedURLResponse(response: response, data: data), for: request)
    }
}
