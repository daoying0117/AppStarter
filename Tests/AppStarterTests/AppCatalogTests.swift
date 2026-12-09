import Foundation

@main
enum AppCatalogTests {
    static func main() {
        localizedAndFileNamesAreSearchable()
        exactNameOutranksRecentPartialMatch()
        preservesDuplicatesAndDoesNotGuessWhenAnAppMoves()
        print("Passed 3 AppCatalog checks.")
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
