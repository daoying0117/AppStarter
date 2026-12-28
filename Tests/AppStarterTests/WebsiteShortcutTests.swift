import Foundation

func checkWebsiteShortcuts() throws {
    let address = WebsiteBinding.address(from: "  example.com:8443/docs?ref=https://example.org  ")
    precondition(address?.absoluteString == "https://example.com:8443/docs?ref=https://example.org")
    precondition(WebsiteBinding.address(from: "http://localhost:8000")?.scheme == "http")
    precondition(WebsiteBinding.address(from: "https://[::1]:8443/test")?.port == 8443)
    for invalid in ["", "https://", "https:///path", "file:///tmp/doc", "javascript:alert(1)",
                    "https://invalid domain.test", "https://example.com:65536"] {
        precondition(WebsiteBinding.address(from: invalid) == nil, "Invalid website accepted: \(invalid)")
    }

    let legacy = Data("""
    {
        "searchKey":{"keyCode":49,"modifiers":6144,"label":"Space"},
        "bindings":[{"id":"98D842C0-3597-4B0F-9232-A6F03698B8CB",
            "app":{"url":"file:///Applications/Editor.app","name":"Editor","bundleID":"local.test.editor"},
            "key":{"keyCode":18,"modifiers":256,"label":"1"},"enabled":true}],
        "customApps":["file:///Utilities/Example.app"],
        "recent":["file:///Applications/Editor.app"]
    }
    """.utf8)
    var preferences = try JSONDecoder().decode(Preferences.self, from: legacy)
    precondition(preferences.websites.isEmpty)
    precondition(preferences.bindings.first?.app.name == "Editor")
    precondition(preferences.recent.count == 1 && preferences.customApps.count == 1)

    let id = UUID()
    let websiteKey = HotKey(keyCode: 19, modifiers: 256, label: "2")
    preferences.websites.append(WebsiteBinding(id: id, url: address!, key: websiteKey, enabled: false))
    precondition(!preferences.usesShortcut(websiteKey, otherThan: .search), "Disabled website must not reserve shortcut")
    precondition(!preferences.usesShortcut(websiteKey, otherThan: .launch(preferences.bindings[0].id)))
    preferences.websites[0].enabled = true
    precondition(preferences.usesShortcut(websiteKey, otherThan: .search), "Enabled website must reserve shortcut")
    precondition(preferences.usesShortcut(websiteKey, otherThan: .launch(preferences.bindings[0].id)))
    precondition(!preferences.usesShortcut(websiteKey, otherThan: .website(id)))
    precondition(preferences.usesShortcut(preferences.searchKey!, otherThan: .website(id)))
    precondition(preferences.usesShortcut(preferences.bindings[0].key, otherThan: .website(id)))
    preferences.bindings[0].enabled = false
    preferences.websites[0].enabled = false
    precondition(!preferences.usesShortcut(preferences.bindings[0].key, otherThan: .search), "Disabled app must not reserve shortcut")

    let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences))
    precondition(restored.websites.first?.id == id && restored.websites.first?.url == address)
    precondition(restored.websites.first?.enabled == false)

    let partial = Data("""
    {
        "bindings": [
            {"id":"98D842C0-3597-4B0F-9232-A6F03698B8CB",
             "app":{"url":"file:///Applications/Editor.app","name":"Editor","bundleID":"local.test.editor"},
             "key":{"keyCode":18,"modifiers":256,"label":"1"}},
            {"broken":"entry"}
        ],
        "searchKey":"not-a-hotkey"
    }
    """.utf8)
    let partialPrefs = try JSONDecoder().decode(Preferences.self, from: partial)
    precondition(partialPrefs.searchKey == nil)
    precondition(partialPrefs.bindings.count == 1, "Valid binding lost when sibling is corrupt")
    precondition(partialPrefs.bindings[0].enabled, "Missing enabled should default to true")
    precondition(partialPrefs.websites.isEmpty && partialPrefs.customApps.isEmpty && partialPrefs.recent.isEmpty)
    print("Website URL, shortcut conflicts, and resilient preferences checks passed.")
}
