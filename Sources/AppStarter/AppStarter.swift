import AppKit
import SwiftUI

@main
@MainActor
enum AppStarter {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = LauncherModel()
    private lazy var searchPanel = SearchPanel(model: model)
    private var statusItem: NSStatusItem?
    private var settings: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        model.onError = { [weak self] message in self?.presentError(message) }
        if let loadError = model.loadError {
            model.loadError = nil
            model.onError?(loadError)
        }
        model.beforeActivation = { [weak self] in self?.searchPanel.dismiss() }
        model.hotKeys.onRelease = { [weak self] action in
            switch action {
            case .search: self?.showSearch()
            case .launch(let id): self?.model.openBinding(id)
            case .website(let id): self?.model.openWebsite(id)
            }
        }
        model.restoreHotKeys()
        model.refresh()
        if !UserDefaults.standard.bool(forKey: "AppStarter.didShowSettings") {
            UserDefaults.standard.set(true, forKey: "AppStarter.didShowSettings")
            showSettings()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.updateLoginStatus()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.hotKeys.shutDown()
    }

    private func installMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "sparkle.magnifyingglass",
                                     accessibilityDescription: "应用启动器")
        item.button?.toolTip = "应用启动器"
        let menu = NSMenu()
        for (title, action, key) in [
            ("搜索应用…", #selector(showSearch), ""),
            ("设置…", #selector(showSettings), ",")
        ] {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.target = self
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出应用启动器", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        let main = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: "应用启动器")
        for existing in menu.items.prefix(2).filter({ !$0.isSeparatorItem }) {
            if let copy = existing.copy() as? NSMenuItem { applicationMenu.addItem(copy) }
        }
        applicationItem.submenu = applicationMenu
        main.addItem(applicationItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        for (title, action, key) in [
            ("撤销", Selector(("undo:")), "z"),
            ("重做", Selector(("redo:")), "Z"),
            ("剪切", #selector(NSText.cut(_:)), "x"),
            ("复制", #selector(NSText.copy(_:)), "c"),
            ("粘贴", #selector(NSText.paste(_:)), "v"),
            ("全选", #selector(NSText.selectAll(_:)), "a")
        ] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    @objc private func showSearch() {
        guard settings?.attachedSheet == nil else { return }
        searchPanel.toggle()
    }

    @objc private func showSettings() {
        searchPanel.dismiss()
        model.refreshIfNeeded()
        model.updateLoginStatus()
        if settings == nil {
            let size = NSSize(width: 740, height: 490)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "应用启动器设置"
            window.titlebarAppearsTransparent = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.identifier = NSUserInterfaceItemIdentifier("launcherSettings")
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 630, height: 400)
            let controller = NSHostingController(
                rootView: SettingsView(model: model, trySearch: { [weak self] in self?.showSearch() }))
            controller.sizingOptions = []
            window.contentViewController = controller
            window.setContentSize(size)
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    private func presentError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "应用启动器"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate()
        if let host = NSApp.keyWindow, host.attachedSheet == nil, !host.isSheet {
            alert.beginSheetModal(for: host)
        } else {
            alert.runModal()
        }
    }
}
