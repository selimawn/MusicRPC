import Foundation

struct ArtworkInfo {
    let imageURL: URL
    let artistImageURL: URL?
    let trackURL: URL?
    let albumURL: URL?
    let artistURL: URL?
    let album: String
}

final class ArtworkService {
    private struct CacheItem {
        var info: ArtworkInfo
        var savedAt: Double
    }

    private struct CacheEntry: Codable {
        var imageURL: String
        var artistImageURL: String?
        var trackURL: String?
        var albumURL: String?
        var artistURL: String?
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
        let artistViewUrl: String?
    }

    private let queue = DispatchQueue(label: "me.selimawn.musicrpc.artwork", qos: .utility)
    private let session: URLSession
    private let cacheURL: URL
    private var cache: [String: CacheItem] = [:]
    private var inFlight: [String: [(ArtworkInfo?) -> Void]] = [:]
    private var artistImageCache: [String: URL] = [:]
    private var artistImageFailed: [String: Date] = [:]
    private var saveWorkItem: DispatchWorkItem?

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

    func lookup(
        for track: NowPlaying,
        needsArtistImage: Bool,
        completion: @escaping (ArtworkInfo?) -> Void
    ) {
        let key = track.trackKey
        queue.async {
            if let cached = self.cache[key] {
                var refreshed = cached
                refreshed.savedAt = Date().timeIntervalSince1970
                self.cache[key] = refreshed
                self.scheduleSave()

                DispatchQueue.main.async { completion(cached.info) }

                if cached.info.artistURL == nil {
                    if self.inFlight[key] != nil {
                        self.inFlight[key]?.append(completion)
                    } else {
                        self.inFlight[key] = [completion]
                        self.performLookup(track: track, key: key, needsArtistImage: needsArtistImage)
                    }
                    return
                }

                if needsArtistImage,
                   cached.info.artistImageURL == nil,
                   let artistURL = cached.info.artistURL {
                    self.inFlight[key, default: []].append(completion)
                    self.resolveArtistImage(artistURL: artistURL, cacheKey: key)
                }
                return
            }

            if self.inFlight[key] != nil {
                self.inFlight[key]?.append(completion)
                return
            }
            self.inFlight[key] = [completion]
            self.performLookup(track: track, key: key, needsArtistImage: needsArtistImage)
        }
    }

    func clearCache() {
        queue.async {
            self.saveWorkItem?.cancel()
            self.saveWorkItem = nil
            self.cache.removeAll()
            self.artistImageCache.removeAll()
            self.artistImageFailed.removeAll()
            try? FileManager.default.removeItem(at: self.cacheURL)
        }
    }

    func flushCache() {
        queue.sync {
            self.saveWorkItem?.cancel()
            self.saveWorkItem = nil
            self.saveCacheNow()
        }
    }

    private func performLookup(track: NowPlaying, key: String, needsArtistImage: Bool) {
        let term = [track.title, track.artist, track.album]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !term.isEmpty else {
            finish(track: track, key: key, items: [], needsArtistImage: needsArtistImage)
            return
        }

        let primaryCountry = AppLocale.countryCode
        request(term: term, country: primaryCountry) { [weak self] items in
            guard let self else { return }
            if !items.isEmpty {
                self.finish(track: track, key: key, items: items, needsArtistImage: needsArtistImage)
                return
            }
            if primaryCountry.uppercased() == "US" {
                self.finish(track: track, key: key, items: [], needsArtistImage: needsArtistImage)
                return
            }
            self.request(term: term, country: "US") { itemsUS in
                self.finish(track: track, key: key, items: itemsUS, needsArtistImage: needsArtistImage)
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

    private func finish(
        track: NowPlaying,
        key: String,
        items: [ITunesItem],
        needsArtistImage: Bool
    ) {
        queue.async {
            guard let info = self.makeInfo(track: track, items: items) else {
                self.finishCallbacks(cacheKey: key, info: nil)
                return
            }

            self.cache[key] = CacheItem(info: info, savedAt: Date().timeIntervalSince1970)
            self.scheduleSave()

            let callbacks = self.inFlight[key] ?? []
            DispatchQueue.main.async { callbacks.forEach { $0(info) } }

            guard needsArtistImage,
                  info.artistImageURL == nil,
                  let artistURL = info.artistURL else {
                self.inFlight.removeValue(forKey: key)
                return
            }
            self.resolveArtistImage(artistURL: artistURL, cacheKey: key)
        }
    }

    private func finishCallbacks(cacheKey: String, info: ArtworkInfo?) {
        let callbacks = inFlight.removeValue(forKey: cacheKey) ?? []
        guard !callbacks.isEmpty else { return }
        DispatchQueue.main.async { callbacks.forEach { $0(info) } }
    }

    private func resolveArtistImage(artistURL: URL, cacheKey: String) {
        let artistKey = artistURL.absoluteString

        if let imageURL = artistImageCache[artistKey] {
            applyArtistImage(imageURL, cacheKey: cacheKey)
            return
        }

        if let failedAt = artistImageFailed[artistKey],
           Date().timeIntervalSince(failedAt) < 24 * 3600 {
            finishCallbacks(cacheKey: cacheKey, info: cache[cacheKey]?.info)
            return
        }
        artistImageFailed.removeValue(forKey: artistKey)

        var request = URLRequest(url: artistURL)
        request.timeoutInterval = 12
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )

        session.dataTask(with: request) { [weak self] data, _, _ in
            guard let self else { return }
            let imageURL: URL? = {
                guard let data, let html = String(data: data, encoding: .utf8) else { return nil }
                return Self.parseOGImage(html)
            }()
            self.queue.async {
                if let imageURL {
                    self.artistImageCache[artistKey] = imageURL
                    self.applyArtistImage(imageURL, cacheKey: cacheKey)
                } else {
                    self.artistImageFailed[artistKey] = Date()
                    self.finishCallbacks(cacheKey: cacheKey, info: self.cache[cacheKey]?.info)
                }
            }
        }.resume()
    }

    private func applyArtistImage(_ imageURL: URL, cacheKey: String) {
        guard let item = cache[cacheKey] else {
            finishCallbacks(cacheKey: cacheKey, info: nil)
            return
        }
        let updated = ArtworkInfo(
            imageURL: item.info.imageURL,
            artistImageURL: imageURL,
            trackURL: item.info.trackURL,
            albumURL: item.info.albumURL,
            artistURL: item.info.artistURL,
            album: item.info.album
        )
        cache[cacheKey] = CacheItem(info: updated, savedAt: Date().timeIntervalSince1970)
        scheduleSave()
        finishCallbacks(cacheKey: cacheKey, info: updated)
    }

    private func makeInfo(track: NowPlaying, items: [ITunesItem]) -> ArtworkInfo? {
        guard let chosen = choose(track: track, items: items),
              let artwork = chosen.artworkUrl100,
              let imageURL = URL(string: artwork.replacingOccurrences(of: "100x100", with: "600x600")) else {
            return nil
        }
        return ArtworkInfo(
            imageURL: imageURL,
            artistImageURL: nil,
            trackURL: url(chosen.trackViewUrl),
            albumURL: url(chosen.collectionViewUrl),
            artistURL: url(chosen.artistViewUrl),
            album: chosen.collectionName ?? track.album
        )
    }

    private static func parseOGImage(_ html: String) -> URL? {
        let patterns = [
            #"<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']"#,
            #"<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:image["']"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            guard let match = regex.firstMatch(in: html, range: range),
                  let matchRange = Range(match.range(at: 1), in: html) else {
                continue
            }
            return sizedImageURL(String(html[matchRange]))
        }
        return nil
    }

    private static func sizedImageURL(_ value: String) -> URL? {
        var string = value.replacingOccurrences(of: "&amp;", with: "&")
        if let range = string.range(of: #"/\d+x\d+[^/]*$"#, options: .regularExpression) {
            string = String(string[..<range.lowerBound]) + "/600x600bb.jpg"
        }
        return URL(string: string)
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
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func url(_ string: String?) -> URL? {
        guard let string, !string.isEmpty else { return nil }
        return URL(string: string)
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.saveWorkItem = nil
            self.saveCacheNow()
        }
        saveWorkItem = work
        queue.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let entries = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else {
            return
        }
        let cutoff = Date().timeIntervalSince1970 - 30 * 24 * 3600
        for (key, entry) in entries where entry.savedAt > cutoff {
            guard let imageURL = URL(string: entry.imageURL) else { continue }
            cache[key] = CacheItem(
                info: ArtworkInfo(
                    imageURL: imageURL,
                    artistImageURL: url(entry.artistImageURL),
                    trackURL: url(entry.trackURL),
                    albumURL: url(entry.albumURL),
                    artistURL: url(entry.artistURL),
                    album: entry.album
                ),
                savedAt: entry.savedAt
            )
        }
    }

    private func saveCacheNow() {
        if cache.count > 200 {
            let sorted = cache.sorted { $0.value.savedAt < $1.value.savedAt }
            for (key, _) in sorted.prefix(cache.count - 200) {
                cache.removeValue(forKey: key)
            }
        }

        var entries: [String: CacheEntry] = [:]
        for (key, item) in cache {
            let info = item.info
            entries[key] = CacheEntry(
                imageURL: info.imageURL.absoluteString,
                artistImageURL: info.artistImageURL?.absoluteString,
                trackURL: info.trackURL?.absoluteString,
                albumURL: info.albumURL?.absoluteString,
                artistURL: info.artistURL?.absoluteString,
                album: info.album,
                savedAt: item.savedAt
            )
        }

        guard let data = try? JSONEncoder().encode(entries) else {
            Log.write("Artwork cache: encode failed")
            return
        }
        do {
            try data.write(to: cacheURL, options: .atomic)
        } catch {
            Log.write("Artwork cache: write failed: \(error)")
        }
    }
}