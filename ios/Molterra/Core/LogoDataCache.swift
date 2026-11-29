import Foundation

/// Public logo bytes only. Requests for the same URL share one download. No
/// cookies, account credentials, or on-disk response cache are used.
actor LogoDataCache {
    typealias Loader = @Sendable (URL) async throws -> Data
    private struct Entry { let data: Data?; let expires: Date }
    private var entries: [URL: Entry] = [:]
    private var pending: [URL: Task<Data?, Never>] = [:]
    private var generation = UUID()
    private let capacity: Int
    private let load: Loader

    init(capacity: Int = 96, load: @escaping Loader = { try await LogoDataCache.download($0) }) {
        self.capacity = max(1, capacity)
        self.load = load
    }
    func data(for url: URL, now: Date = Date()) async -> Data? {
        if let entry = entries[url], entry.expires > now { return entry.data }
        if let task = pending[url] {
            let generation = generation
            let data = await task.value
            return generation == self.generation ? data : nil
        }
        let generation = generation
        let load = load
        let task = Task<Data?, Never> {
            guard let data = try? await load(url), !Task.isCancelled,
                  !data.isEmpty, data.count <= 512 * 1024 else { return nil }
            return data
        }
        pending[url] = task
        let data = await task.value
        guard generation == self.generation else { return nil }
        pending[url] = nil
        entries = entries.filter { $0.value.expires > now }
        if entries[url] == nil, entries.count >= capacity,
           let oldest = entries.min(by: { $0.value.expires < $1.value.expires })?.key { entries[oldest] = nil }
        entries[url] = Entry(data: data, expires: now.addingTimeInterval(data == nil ? 15 : 6 * 60 * 60))
        return data
    }
    func removeAll() {
        generation = UUID()
        for task in pending.values { task.cancel() }
        pending.removeAll(); entries.removeAll()
    }

    private static let transport: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }()
    static func download(_ url: URL) async throws -> Data {
        let (data, response) = try await transport.data(from: url)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true else { throw URLError(.badServerResponse) }
        return data
    }
}
