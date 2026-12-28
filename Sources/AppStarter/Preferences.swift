import Foundation

struct AppBinding: Codable, Identifiable {
    let id: UUID
    var app: InstalledApp
    var key: HotKey
    var enabled = true

    init(id: UUID, app: InstalledApp, key: HotKey, enabled: Bool = true) {
        self.id = id
        self.app = app
        self.key = key
        self.enabled = enabled
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        app = try values.decode(InstalledApp.self, forKey: .app)
        key = try values.decode(HotKey.self, forKey: .key)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

struct WebsiteBinding: Codable, Identifiable {
    let id: UUID
    var url: URL
    var key: HotKey
    var enabled = true

    init(id: UUID, url: URL, key: HotKey, enabled: Bool = true) {
        self.id = id
        self.url = url
        self.key = key
        self.enabled = enabled
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        url = try values.decode(URL.self, forKey: .url)
        key = try values.decode(HotKey.self, forKey: .key)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }

    var title: String { url.host ?? url.absoluteString }

    static func address(from input: String) -> URL? {
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasScheme = address.range(of: #"^[a-zA-Z][a-zA-Z0-9+.-]*://"#, options: .regularExpression) != nil
        guard let parts = URLComponents(string: hasScheme ? address : "https://\(address)"),
              let scheme = parts.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = parts.host, !host.isEmpty,
              host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              parts.port.map({ (1...65535).contains($0) }) != false else { return nil }
        return parts.url
    }
}

struct Preferences: Codable {
    var searchKey: HotKey?
    var bindings: [AppBinding] = []
    var websites: [WebsiteBinding] = []
    var customApps: [URL] = []
    var recent: [URL] = []

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        searchKey = (try? values.decodeIfPresent(HotKey.self, forKey: .searchKey)) ?? nil
        bindings = ((try? values.decode([Lenient<AppBinding>].self, forKey: .bindings)) ?? []).compactMap(\.value)
        websites = ((try? values.decode([Lenient<WebsiteBinding>].self, forKey: .websites)) ?? []).compactMap(\.value)
        customApps = (try? values.decode([URL].self, forKey: .customApps)) ?? []
        recent = (try? values.decode([URL].self, forKey: .recent)) ?? []
    }

    func usesShortcut(_ key: HotKey, otherThan action: ShortcutAction) -> Bool {
        (action != .search && searchKey?.matches(key) == true)
            || bindings.contains { $0.enabled && .launch($0.id) != action && $0.key.matches(key) }
            || websites.contains { $0.enabled && .website($0.id) != action && $0.key.matches(key) }
    }
}

private struct Lenient<Element: Decodable>: Decodable {
    let value: Element?

    init(from decoder: Decoder) throws {
        value = try? Element(from: decoder)
    }
}
