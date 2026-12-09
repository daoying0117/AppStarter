import AppKit
import ServiceManagement
import UniformTypeIdentifiers

struct AppBinding: Codable, Identifiable {
    let id: UUID
    var app: InstalledApp
    var key: HotKey
    var enabled = true
}

struct Preferences: Codable {
    var searchKey: HotKey?
    var bindings: [AppBinding] = []
    var customApps: [URL] = []
    var recent: [URL] = []
}

@MainActor
final class LauncherModel: ObservableObject {
    @Published private(set) var preferences: Preferences
    @Published private(set) var catalog = AppCatalog()
    @Published private(set) var refreshing = false
    @Published private(set) var refreshed = false
    @Published private(set) var shortcutErrors: [ShortcutAction: String] = [:]
    @Published private(set) var loginStatus = SMAppService.mainApp.status

    let hotKeys = HotKeys()
    private let defaults: UserDefaults
    private let settingsKey = "AppStarter.preferences.v1"
    private var refreshTask: Task<Void, Never>?
    private var lastScan: Date?
    private var opening: Set<URL> = []
    private var customAppsGeneration = 0
    var onError: ((String) -> Void)?
    var beforeActivation: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = defaults.data(forKey: settingsKey)
            .flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
    }

    func restoreHotKeys() {
        shortcutErrors = [:]
        if let searchKey = preferences.searchKey { restore(searchKey, for: .search) }
        for binding in preferences.bindings where binding.enabled {
            restore(binding.key, for: .launch(binding.id))
        }
    }

    private func restore(_ key: HotKey, for action: ShortcutAction) {
        do { try hotKeys.assign(key, to: action) }
        catch { shortcutErrors[action] = error.localizedDescription }
    }

    func saveShortcut(_ key: HotKey, for action: ShortcutAction, app: InstalledApp? = nil) throws {
        if action != .search, preferences.searchKey?.matches(key) == true {
            throw HotKeyError.duplicate
        }
        if preferences.bindings.contains(where: { .launch($0.id) != action && $0.key.matches(key) }) {
            throw HotKeyError.duplicate
        }

        switch action {
        case .search:
            try hotKeys.assign(key, to: action)
            preferences.searchKey = key
        case .launch(let id):
            if let index = preferences.bindings.firstIndex(where: { $0.id == id }) {
                if preferences.bindings[index].enabled { try hotKeys.assign(key, to: action) }
                preferences.bindings[index].key = key
            } else if let app {
                try hotKeys.assign(key, to: action)
                preferences.bindings.append(AppBinding(id: id, app: app, key: key))
            }
        }

        shortcutErrors[action] = nil
        persist()
    }

    func removeSearchShortcut() {
        hotKeys.remove(.search)
        preferences.searchKey = nil
        shortcutErrors[.search] = nil
        persist()
    }

    func removeBinding(_ id: UUID) {
        hotKeys.remove(.launch(id))
        preferences.bindings.removeAll { $0.id == id }
        shortcutErrors[.launch(id)] = nil
        persist()
    }

    func toggleBinding(_ id: UUID) {
        guard let index = preferences.bindings.firstIndex(where: { $0.id == id }) else { return }
        let action = ShortcutAction.launch(id)
        if preferences.bindings[index].enabled {
            hotKeys.remove(action)
        } else {
            do { try hotKeys.assign(preferences.bindings[index].key, to: action) }
            catch {
                shortcutErrors[action] = error.localizedDescription
                return
            }
        }
        preferences.bindings[index].enabled.toggle()
        shortcutErrors[action] = nil
        persist()
    }

    func replaceApp(for id: UUID, with app: InstalledApp) {
        guard let index = preferences.bindings.firstIndex(where: { $0.id == id }) else { return }
        preferences.bindings[index].app = app
        persist()
    }

    func chooseApp() -> InstalledApp? {
        let picker = NSOpenPanel()
        picker.title = "选择应用"
        picker.prompt = "选择"
        picker.allowedContentTypes = [.applicationBundle]
        picker.canChooseDirectories = false
        picker.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard picker.runModal() == .OK, let url = picker.url else { return nil }
        guard let app = InstalledApp.read(at: url) else {
            onError?("这个位置没有可由启动器打开的图形界面应用。")
            return nil
        }

        if !catalog.apps.contains(where: { $0.url == app.url }), !preferences.customApps.contains(app.url) {
            preferences.customApps.append(app.url)
            customAppsGeneration += 1
            persist()
            catalog = AppCatalog(apps: catalog.apps + [app])
            refresh()
        }
        return app
    }

    func refreshIfNeeded() {
        if lastScan.map({ Date().timeIntervalSince($0) < 45 }) != true { refresh() }
    }

    func refresh() {
        guard refreshTask == nil else { return }
        let extraURLs = preferences.customApps + preferences.bindings.map(\.app.url)
        let generation = customAppsGeneration
        refreshing = true
        refreshTask = Task {
            let snapshot = await Task.detached(priority: .utility) { AppCatalog.scan(extraURLs: extraURLs) }.value
            refreshTask = nil
            if generation != customAppsGeneration {
                refresh()
                return
            }

            catalog = snapshot
            lastScan = Date()
            refreshing = false
            refreshed = true
            repairMovedBindings()
        }
    }

    private func repairMovedBindings() {
        var bindings = preferences.bindings
        for index in bindings.indices {
            let original = bindings[index].app
            if let exact = catalog.apps.first(where: { $0.url == original.url && $0.bundleID == original.bundleID }) {
                bindings[index].app = exact
                continue
            }
            let candidates = catalog.apps.filter { $0.bundleID == original.bundleID }
            if candidates.count == 1 { bindings[index].app = candidates[0] }
        }
        if bindings.map(\.app) != preferences.bindings.map(\.app) {
            preferences.bindings = bindings
            persist()
        }
    }

    func openBinding(_ id: UUID) {
        guard let binding = preferences.bindings.first(where: { $0.id == id && $0.enabled }) else { return }
        open(binding.app)
    }

    func open(_ requested: InstalledApp) {
        guard opening.insert(requested.url).inserted else { return }
        beforeActivation?()
        Task {
            defer { opening.remove(requested.url) }
            var target = catalog.relocated(requested)
            if target == nil {
                refresh()
                await refreshTask?.value
                target = catalog.relocated(requested)
            }
            guard let target else {
                onError?("找不到「\(requested.name)」。如果应用已移动或有多个副本，请在设置中重新选择。")
                return
            }

            let workspace = NSWorkspace.shared
            if workspace.frontmostApplication?.bundleURL?.standardizedFileURL.resolvingSymlinksInPath() != target.url {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                configuration.createsNewApplicationInstance = false
                configuration.allowsRunningApplicationSubstitution = false
                configuration.addsToRecentItems = false
                configuration.promptsUserIfNeeded = true
                do {
                    _ = try await workspace.openApplication(at: target.url, configuration: configuration)
                } catch {
                    onError?("无法打开「\(target.name)」。\n\(error.localizedDescription)")
                    return
                }
            }

            var recent = preferences.recent.filter { $0 != target.url }
            recent.insert(target.url, at: 0)
            preferences.recent = Array(recent.prefix(30))
            persist()
        }
    }

    func updateLoginStatus() {
        loginStatus = SMAppService.mainApp.status
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            onError?("无法更改登录启动。\n\(error.localizedDescription)")
        }
        updateLoginStatus()
    }

    private func persist() {
        do { defaults.set(try JSONEncoder().encode(preferences), forKey: settingsKey) }
        catch { onError?("无法保存设置。\n\(error.localizedDescription)") }
    }
}
