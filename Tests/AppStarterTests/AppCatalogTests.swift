import Foundation

@main
enum AppCatalogTests {
    static func main() throws {
        localizedAndFileNamesAreSearchable()
        exactNameOutranksRecentPartialMatch()
        preservesDuplicatesAndDoesNotGuessWhenAnAppMoves()
        pinyinAndInitialsMatchChineseApps()
        unifiedSearchIncludesEnabledWebsitesAndRespectsRecency()
        print("Passed 5 AppCatalog checks.")
        try checkWebsiteShortcuts()
    }
}

private func app(_ path: String, name: String, id: String = "local.test.app") -> InstalledApp {
    InstalledApp(url: URL(fileURLWithPath: path), name: name, bundleID: id)
}

private func localizedAndFileNamesAreSearchable() {
    let terminal = app("/System/Applications/Utilities/Terminal.app", name: "终端")
    let catalog = AppCatalog(apps: [terminal])
    precondition(catalog.search("终端", recent: []) == [terminal], "Localized name lookup")
    precondition(catalog.search(" ＴｅＲｍ ", recent: []) == [terminal], "Normalized file name lookup")
}

private func exactNameOutranksRecentPartialMatch() {
    let preview = app("/Applications/Preview.app", name: "Preview")
    let viewer = app("/Applications/View.app", name: "View")
    let catalog = AppCatalog(apps: [preview, viewer])
    precondition(catalog.search("view", recent: [preview.url]) == [viewer, preview], "Exact match priority")
    precondition(catalog.search("", recent: [preview.url]) == [preview, viewer], "Recent applications")
}

private func preservesDuplicatesAndDoesNotGuessWhenAnAppMoves() {
    let original = app("/old/Editor.app", name: "Editor")
    let first = app("/a/Editor.app", name: "Editor")
    let second = app("/b/Editor.app", name: "Editor")
    let catalog = AppCatalog(apps: [second, first])
    precondition(catalog.search("Editor", recent: []) == [first, second], "Distinct app copies")
    precondition(catalog.relocated(original) == nil, "Ambiguous path recovery")
}

private func pinyinAndInitialsMatchChineseApps() {
    let wechat = app("/Applications/WeChat.app", name: "微信")
    let other = app("/Applications/Safari.app", name: "Safari", id: "com.apple.Safari")
    let catalog = AppCatalog(apps: [other, wechat])
    precondition(catalog.search("weixin", recent: []).contains(wechat), "Full pinyin lookup")
    precondition(catalog.search("wx", recent: []).first == wechat, "Pinyin initials lookup")
    let vscode = app("/Applications/Visual Studio Code.app", name: "Visual Studio Code", id: "com.microsoft.vscode")
    precondition(AppCatalog(apps: [vscode]).search("vsc", recent: []) == [vscode], "English acronym lookup")
}

private func unifiedSearchIncludesEnabledWebsitesAndRespectsRecency() {
    let safari = app("/Applications/Safari.app", name: "Safari", id: "com.apple.Safari")
    let catalog = AppCatalog(apps: [safari])
    let siteID = UUID()
    let enabled = WebsiteBinding(id: siteID,
        url: URL(string: "https://github.com")!,
        key: HotKey(keyCode: 15, modifiers: 6144, label: "R"), enabled: true)
    let disabled = WebsiteBinding(id: UUID(),
        url: URL(string: "https://disabled.example.com")!,
        key: HotKey(keyCode: 16, modifiers: 6144, label: "Y"), enabled: false)

    let hits = catalog.searchItems("github", recent: [], websites: [enabled, disabled])
    precondition(hits == [.website(enabled)], "Enabled website should match by host")
    precondition(!catalog.searchItems("disabled", recent: [], websites: [enabled, disabled])
        .contains { if case .website = $0 { return true }; return false }, "Disabled website must be excluded")
    precondition(catalog.searchItems("saf", recent: [enabled.url], websites: [enabled]).first == .app(safari),
                 "App name match outranks non-matching recent website")
}
