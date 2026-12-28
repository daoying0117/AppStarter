import CryptoKit
import Foundation

enum WebsiteIconFetcher {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 15
        configuration.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 32_000_000)
        return URLSession(configuration: configuration)
    }()

    static func origin(of url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.path = ""
        components.query = nil
        components.fragment = nil
        components.user = nil
        components.password = nil
        return components.url ?? url
    }

    static func imageData(for siteURL: URL) async -> Data? {
        let origin = origin(of: siteURL)
        if let cached = try? Data(contentsOf: cacheFile(for: origin)), isImageData(cached) {
            return cached
        }

        let base = origin
        var candidates: [URL] = []
        if let (htmlData, response) = try? await session.data(for: pageRequest(for: base)),
           let html = String(data: htmlData.prefix(262_144), encoding: .utf8) {
            candidates.append(contentsOf: iconLinks(in: html, baseURL: response.url ?? base))
        }

        var all = candidates
        if let touch = URL(string: "/apple-touch-icon.png", relativeTo: base)?.absoluteURL { all.append(touch) }
        if let favicon = URL(string: "/favicon.ico", relativeTo: base)?.absoluteURL { all.append(favicon) }

        var seen = Set<URL>()
        var tried = 0
        for url in all where seen.insert(url).inserted {
            guard tried < 6, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { continue }
            tried += 1
            if let (data, response) = try? await session.data(for: iconRequest(for: url)),
               (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
               data.count >= 64, data.count <= 8_000_000,
               isImageData(data) {
                let file = cacheFile(for: origin)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                         withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
                return data
            }
        }
        return nil
    }

    private static func pageRequest(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        return request
    }

    private static func iconRequest(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh) Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func iconLinks(in html: String, baseURL: URL) -> [URL] {
        guard let attributeRegex = try? NSRegularExpression(
            pattern: #"([a-zA-Z][a-zA-Z0-9:_-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#) else { return [] }

        var scored: [(url: URL, score: Int)] = []
        var cursor = html.startIndex
        while cursor < html.endIndex,
              let start = html.range(of: "<link", options: .caseInsensitive, range: cursor..<html.endIndex) {
            guard start.upperBound < html.endIndex else { break }
            let next = html[start.upperBound]
            guard next.isWhitespace || next == ">" || next == "/" else {
                cursor = start.upperBound
                continue
            }
            guard let end = html.range(of: ">", range: start.upperBound..<html.endIndex) else { break }
            cursor = end.upperBound

            let tag = String(html[start.lowerBound..<end.upperBound])
            let nsTag = tag as NSString
            var attributes: [String: String] = [:]
            for match in attributeRegex.matches(in: tag, range: NSRange(location: 0, length: nsTag.length)) {
                for group in 2...4 {
                    let range = match.range(at: group)
                    if range.location != NSNotFound {
                        attributes[nsTag.substring(with: match.range(at: 1)).lowercased()] = nsTag.substring(with: range)
                        break
                    }
                }
            }

            let rel = (attributes["rel"] ?? "").lowercased()
            guard rel.contains("icon"), let href = attributes["href"], !href.isEmpty else { continue }
            let decoded = href.replacingOccurrences(of: "&amp;", with: "&")
            guard let url = URL(string: decoded, relativeTo: baseURL)?.absoluteURL,
                  url.pathExtension.lowercased() != "svg",
                  (attributes["type"] ?? "").lowercased() != "image/svg+xml" else { continue }

            let sizes = (attributes["sizes"] ?? "").lowercased()
            let declared = sizes.split(separator: "x").first.flatMap { Int($0) } ?? 0
            let score = declared > 0 ? declared : (rel.contains("apple-touch-icon") ? 180 : 32)
            scored.append((url, score))
        }

        scored.sort { $0.score > $1.score }
        return scored.map(\.url)
    }

    private static func cacheFile(for origin: URL) -> URL {
        let digest = SHA256.hash(data: Data(origin.absoluteString.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("AppStarter/WebsiteIcons/\(digest).icondata", isDirectory: false)
    }

    private static func isImageData(_ data: Data) -> Bool {
        guard data.count >= 8 else { return false }
        let bytes = [UInt8](data.prefix(12))
        if bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 { return true }
        if bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF { return true }
        if bytes[0] == 0x00, bytes[1] == 0x00, bytes[2] == 0x01, bytes[3] == 0x00 { return true }
        if bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46 { return true }
        if bytes[0] == 0x42, bytes[1] == 0x4D { return true }
        if bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 { return true }
        return false
    }
}
