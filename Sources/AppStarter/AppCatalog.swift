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

struct AppCatalog: Sendable {
    private struct Entry: Sendable {
        let app: InstalledApp
        let names: [String]
        let identifier: String
    }

    private let entries: [Entry]
    let apps: [InstalledApp]

    init(apps: [InstalledApp] = []) {
        self.apps = apps.sorted(by: Self.ordered)
        entries = self.apps.map { app in
            Entry(app: app, names: [Self.normalized(app.name), Self.normalized(app.fileName)],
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
        let query = Self.normalized(input.trimmingCharacters(in: .whitespacesAndNewlines))
        let recency = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        return entries.compactMap { entry -> (InstalledApp, Int, Int)? in
            let rank: Int
            if query.isEmpty { rank = 0 }
            else if entry.names.contains(query) { rank = 0 }
            else if entry.names.contains(where: { $0.hasPrefix(query) }) { rank = 1 }
            else if entry.names.contains(where: { $0.contains(query) }) { rank = 2 }
            else if entry.identifier.contains(query) { rank = 3 }
            else { return nil }
            return (entry.app, rank, recency[entry.app.url, default: Int.max])
        }.sorted { left, right in
            if left.1 != right.1 { return left.1 < right.1 }
            if left.2 != right.2 { return left.2 < right.2 }
            return Self.ordered(left.0, right.0)
        }.prefix(limit).map(\.0)
    }

    func relocated(_ app: InstalledApp) -> InstalledApp? {
        if let exact = InstalledApp.read(at: app.url), exact.bundleID == app.bundleID { return exact }
        let candidates = apps.filter { $0.bundleID == app.bundleID }
        guard candidates.count == 1,
              let found = InstalledApp.read(at: candidates[0].url),
              found.bundleID == app.bundleID else { return nil }
        return found
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: .current)
    }

    private static func ordered(_ left: InstalledApp, _ right: InstalledApp) -> Bool {
        let result = left.name.localizedStandardCompare(right.name)
        if result != .orderedSame { return result == .orderedAscending }
        return left.url.path < right.url.path
    }
}
