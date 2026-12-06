import Foundation

struct ArtworkInfo {
    let imageURL: URL
    let trackURL: URL?
    let albumURL: URL?
    let album: String
}

final class ArtworkService {
    private struct CacheEntry: Codable {
        var imageURL: String
        var trackURL: String?
        var albumURL: String?
        var album: String
        var savedAt: Double
    }

    private struct ITunesResponse: Decodable {
        let results: [ITunesItem]
    }

    private struct ITunesItem: Decodable {
        let trackName: String?
        let artistName: String?
        let collectionName: String?
        let artworkUrl100: String?
        let trackViewUrl: String?
        let collectionViewUrl: String?
    }

    private let queue = DispatchQueue(label: "me.selimawn.musicrpc.artwork", qos: .utility)
    private let session: URLSession
    private let cacheURL: URL
    private var cache: [String: ArtworkInfo] = [:]
    private var inFlight: [String: [(ArtworkInfo?) -> Void]] = [:]

    init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MusicRPC", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cacheURL = dir.appendingPathComponent("artwork-cache.json")

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        session = URLSession(configuration: configuration)

        loadCache()
    }

    func lookup(for track: NowPlaying, completion: @escaping (ArtworkInfo?) -> Void) {
        let key = track.trackKey
        queue.async {
            if let cached = self.cache[key] {
                DispatchQueue.main.async { completion(cached) }
                return
            }
            if self.inFlight[key] != nil {
                self.inFlight[key]?.append(completion)
                return
            }
            self.inFlight[key] = [completion]
            self.performLookup(track: track, key: key)
        }
    }

    private func performLookup(track: NowPlaying, key: String) {
        let term = [track.title, track.artist, track.album]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !term.isEmpty else {
            finish(track: track, key: key, items: [])
            return
        }

        request(term: term, country: "FR") { [weak self] items in
            guard let self else { return }
            if !items.isEmpty {
                self.finish(track: track, key: key, items: items)
                return
            }
            self.request(term: term, country: "US") { itemsUS in
                self.finish(track: track, key: key, items: itemsUS)
            }
        }
    }

    private func request(term: String, country: String, completion: @escaping ([ITunesItem]) -> Void) {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "country", value: country),
        ]
        guard let url = components.url else {
            completion([])
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("MusicRPC/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: request) { data, _, error in
            guard let data,
                  error == nil,
                  let decoded = try? JSONDecoder().decode(ITunesResponse.self, from: data) else {
                completion([])
                return
            }
            completion(decoded.results)
        }.resume()
    }

    private func finish(track: NowPlaying, key: String, items: [ITunesItem]) {
        queue.async {
            var info: ArtworkInfo?
            if let chosen = self.choose(track: track, items: items),
               let artwork = chosen.artworkUrl100,
               let imageURL = URL(string: artwork.replacingOccurrences(of: "100x100", with: "600x600")) {
                info = ArtworkInfo(
                    imageURL: imageURL,
                    trackURL: self.url(chosen.trackViewUrl),
                    albumURL: self.url(chosen.collectionViewUrl),
                    album: chosen.collectionName ?? track.album
                )
            }

            let callbacks = self.inFlight.removeValue(forKey: key) ?? []
            if let info {
                self.cache[key] = info
                self.saveCache()
            }
            DispatchQueue.main.async {
                callbacks.forEach { $0(info) }
            }
        }
    }

    private func choose(track: NowPlaying, items: [ITunesItem]) -> ITunesItem? {
        guard !items.isEmpty else { return nil }
        let title = normalize(track.title)
        let artist = normalize(track.artist)
        let album = normalize(track.album)

        let sameTitle = items.filter { normalize($0.trackName ?? "") == title }
        if !album.isEmpty,
           let exact = sameTitle.first(where: { normalize($0.collectionName ?? "") == album }) {
            return exact
        }
        if let firstTitle = sameTitle.first { return firstTitle }
        if !artist.isEmpty,
           let byArtist = items.first(where: { normalize($0.artistName ?? "") == artist }) {
            return byArtist
        }
        return items.first
    }

    private func normalize(_ value: String) -> String {
        value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
    }

    private func url(_ string: String?) -> URL? {
        guard let string, !string.isEmpty else { return nil }
        return URL(string: string)
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let entries = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else {
            return
        }
        let cutoff = Date().timeIntervalSince1970 - 30 * 24 * 3600
        for (key, entry) in entries where entry.savedAt > cutoff {
            guard let imageURL = URL(string: entry.imageURL) else { continue }
            cache[key] = ArtworkInfo(
                imageURL: imageURL,
                trackURL: url(entry.trackURL),
                albumURL: url(entry.albumURL),
                album: entry.album
            )
        }
    }

    private func saveCache() {
        if cache.count > 200 {
            let keysToRemove = Array(cache.keys.prefix(cache.count - 200))
            for key in keysToRemove {
                cache.removeValue(forKey: key)
            }
        }

        let now = Date().timeIntervalSince1970
        var entries: [String: CacheEntry] = [:]
        for (key, info) in cache {
            entries[key] = CacheEntry(
                imageURL: info.imageURL.absoluteString,
                trackURL: info.trackURL?.absoluteString,
                albumURL: info.albumURL?.absoluteString,
                album: info.album,
                savedAt: now
            )
        }
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }
}