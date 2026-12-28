import Foundation

struct InstalledApp: Codable, Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let bundleID: String

    var fileName: String { url.deletingPathExtension().lastPathComponent }
    var folder: String { url.deletingLastPathComponent().path }

    static func read(at candidate: URL) -> Self? {
        let url = candidate.standardizedFileURL.resolvingSymlinksInPath()
        guard url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier,
              bundleID != Bundle.main.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
              bundle.executableURL.map({ FileManager.default.isExecutableFile(atPath: $0.path) }) == true,
              !isBackground(bundle.object(forInfoDictionaryKey: "LSBackgroundOnly")) else {
            return nil
        }

        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return Self(url: url, name: name, bundleID: bundleID)
    }

    private static func isBackground(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        return (value as? NSString)?.boolValue == true
    }
}

enum SearchItem: Equatable, Identifiable {
    case app(InstalledApp)
    case website(WebsiteBinding)

    var id: String {
        switch self {
        case .app(let app): return Self.appID(app.url)
        case .website(let website): return Self.websiteID(website.id)
        }
    }

    static func appID(_ url: URL) -> String { "app:\(url.path)" }
    static func websiteID(_ id: UUID) -> String { "website:\(id.uuidString)" }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct AppCatalog: Sendable {
    private struct Entry: Sendable {
        let app: InstalledApp
        let names: [String]
        let fullSpellings: [String]
        let initials: [String]
        let identifier: String
    }

    private let entries: [Entry]
    let apps: [InstalledApp]

    init(apps: [InstalledApp] = []) {
        self.apps = apps.sorted(by: Self.ordered)
        entries = self.apps.map { app in
            let spellings = [app.name, app.fileName].map(Self.spellings(for:))
            return Entry(app: app,
                         names: [Self.normalized(app.name), Self.normalized(app.fileName)],
                         fullSpellings: spellings.map(\.full),
                         initials: spellings.map(\.initials),
                         identifier: Self.normalized(app.bundleID))
        }
    }

    static func scan(extraURLs: [URL]) -> Self {
        let manager = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                     URL(fileURLWithPath: "/System/Applications", isDirectory: true),
                     manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)]
        var found: [URL: InstalledApp] = [:]
        for root in roots {
            guard let enumerator = manager.enumerator(at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "app" {
                enumerator.skipDescendants()
                if let app = InstalledApp.read(at: url) { found[app.url] = app }
            }
        }
        for url in extraURLs {
            if let app = InstalledApp.read(at: url) { found[app.url] = app }
        }
        return Self(apps: Array(found.values))
    }

    func search(_ input: String, recent: [URL], limit: Int = 60) -> [InstalledApp] {
        searchItems(input, recent: recent, websites: [], limit: limit).compactMap {
            if case .app(let app) = $0 { return app }
            return nil
        }
    }

    func searchItems(_ input: String, recent: [URL], websites: [WebsiteBinding], limit: Int = 60) -> [SearchItem] {
        let query = Self.normalized(input.trimmingCharacters(in: .whitespacesAndNewlines))
        let recency = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        var matches: [(item: SearchItem, rank: Int, recency: Int, name: String, path: String)] = []

        for entry in entries {
            let rank: Int
            if query.isEmpty { rank = 0 }
            else if let matched = Self.rank(entry, query: query) { rank = matched }
            else { continue }
            matches.append((.app(entry.app), rank, recency[entry.app.url, default: Int.max], entry.app.name, entry.app.url.path))
        }

        for website in websites where website.enabled {
            let title = Self.normalized(website.title)
            let address = Self.normalized(website.url.absoluteString)
            let rank: Int
            if query.isEmpty { rank = 1 }
            else if title == query || address == query { rank = 0 }
            else if title.hasPrefix(query) { rank = 1 }
            else if title.contains(query) { rank = 2 }
            else if address.contains(query) { rank = 3 }
            else { continue }
            matches.append((.website(website), rank, recency[website.url, default: Int.max], website.title, website.url.absoluteString))
        }

        return matches.sorted { left, right in
            if left.rank != right.rank { return left.rank < right.rank }
            if left.recency != right.recency { return left.recency < right.recency }
            return Self.ordered(name: left.name, path: left.path, name: right.name, path: right.path)
        }.prefix(limit).map(\.item)
    }

    func relocated(_ app: InstalledApp) -> InstalledApp? {
        if let exact = InstalledApp.read(at: app.url), exact.bundleID == app.bundleID { return exact }
        let candidates = apps.filter { $0.bundleID == app.bundleID }
        guard candidates.count == 1,
              let found = InstalledApp.read(at: candidates[0].url),
              found.bundleID == app.bundleID else { return nil }
        return found
    }

    private static func rank(_ entry: Entry, query: String) -> Int? {
        if entry.names.contains(query) { return 0 }
        if entry.names.contains(where: { $0.hasPrefix(query) }) { return 1 }
        if entry.names.contains(where: { $0.contains(query) }) { return 2 }
        if entry.fullSpellings.contains(where: { $0.hasPrefix(query) }) || entry.initials.contains(where: { $0.hasPrefix(query) }) { return 3 }
        if entry.identifier.contains(query) { return 4 }
        return nil
    }

    private static func spellings(for value: String) -> (full: String, initials: String) {
        let mutable = NSMutableString(string: value)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        let folded = (mutable as String).folding(options: [.diacriticInsensitive], locale: nil).lowercased()
        let allowed = CharacterSet.alphanumerics
        let tokens = folded.split(whereSeparator: { $0.isWhitespace }).map { token in
            String(token.unicodeScalars.filter { allowed.contains($0) })
        }.filter { !$0.isEmpty }
        return (tokens.joined(), tokens.compactMap(\.first).map(String.init).joined())
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: .current)
    }

    private static func ordered(_ left: InstalledApp, _ right: InstalledApp) -> Bool {
        ordered(name: left.name, path: left.url.path, name: right.name, path: right.url.path)
    }

    private static func ordered(name leftName: String, path leftPath: String,
                                name rightName: String, path rightPath: String) -> Bool {
        let result = leftName.localizedStandardCompare(rightName)
        if result != .orderedSame { return result == .orderedAscending }
        return leftPath < rightPath
    }
}
