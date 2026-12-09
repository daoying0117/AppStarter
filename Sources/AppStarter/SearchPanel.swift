import AppKit
import Combine

@MainActor
private final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class SearchPanel: NSObject, NSWindowDelegate, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static let preferredSize = NSSize(width: 600, height: 424)
    private let model: LauncherModel
    private let panel = LauncherPanel(contentRect: NSRect(origin: .zero, size: SearchPanel.preferredSize),
        styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
    private let search = NSSearchField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let emptyLabel = NSTextField(labelWithString: "")
    private lazy var browseButton = NSButton(title: "选择其他应用…", target: self, action: #selector(browse))
    private var subscriptions: Set<AnyCancellable> = []
    private var results: [InstalledApp] = []
    private var duplicateNames: Set<String> = []
    private var shortcutLabels: [URL: String] = [:]
    private var icons: [URL: NSImage] = [:]
    private weak var previousWindow: NSWindow?
    private var previousApp: NSRunningApplication?

    init(model: LauncherModel) {
        self.model = model
        super.init()
        build()
        model.$catalog.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.icons.removeAll(keepingCapacity: true)
            self?.updateResults(preserveSelection: true)
        }.store(in: &subscriptions)
        model.$refreshed.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.updateResults(preserveSelection: true)
        }.store(in: &subscriptions)
        model.$preferences.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.updateResults(preserveSelection: true)
        }.store(in: &subscriptions)
    }

    func toggle() {
        if panel.isVisible { dismiss(restoreFocus: true) }
        else { show() }
    }

    private func show() {
        previousApp = NSWorkspace.shared.frontmostApplication
        previousWindow = NSApp.keyWindow
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            let size = NSSize(width: min(Self.preferredSize.width, max(200, frame.width - 32)),
                              height: min(Self.preferredSize.height, max(180, frame.height - 32)))
            let offset = max(0, (frame.height - size.height) * 0.64)
            panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.minY + offset,
                                  width: size.width, height: size.height), display: false)
        }

        search.stringValue = ""
        model.refreshIfNeeded()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
        updateResults()
    }

    func dismiss(restoreFocus: Bool = false) {
        guard panel.isVisible else { return }
        let app = previousApp
        let window = previousWindow
        previousApp = nil
        previousWindow = nil
        panel.orderOut(nil)
        guard restoreFocus else { return }
        if let window, window.isVisible, NSApp.isActive { window.makeKey() }
        else if NSApp.isActive, let app, app.processIdentifier != NSRunningApplication.current.processIdentifier {
            NSApp.yieldActivation(to: app)
            _ = app.activate(from: .current)
        }
    }

    private func build() {
        panel.title = "搜索应用"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.delegate = self
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }

        panel.isOpaque = false
        panel.backgroundColor = .clear
        let backdrop = FrostedBackdrop()
        panel.contentView = backdrop

        search.placeholderString = "搜索应用名称"
        search.controlSize = .large
        search.font = .systemFont(ofSize: 17, weight: .medium)
        search.sendsSearchStringImmediately = true
        search.delegate = self
        search.setAccessibilityLabel("搜索应用")

        table.headerView = nil
        table.allowsEmptySelection = true
        table.rowHeight = 46
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.style = .inset
        table.backgroundColor = .clear
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Application")))
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clickedResult)
        table.setAccessibilityLabel("应用搜索结果")

        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.documentView = table

        emptyLabel.font = .systemFont(ofSize: 13, weight: .medium)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        let emptyIcon = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) ?? NSImage())
        emptyIcon.symbolConfiguration = .init(pointSize: 22, weight: .regular)
        emptyIcon.contentTintColor = .secondaryLabelColor
        emptyIcon.setAccessibilityElement(false)
        let empty = NSStackView(views: [emptyIcon, emptyLabel])
        empty.orientation = .vertical
        empty.alignment = .centerX
        empty.spacing = 8

        let footer = NSStackView(views: [
            keyHint("↑↓", action: "选择"),
            keyHint("↩", action: "打开"),
            keyHint("Esc", action: "关闭")
        ])
        footer.spacing = 12
        footer.alignment = .centerY
        browseButton.controlSize = .small
        browseButton.bezelStyle = .rounded
        browseButton.setButtonType(.momentaryPushIn)

        for view in [search, scroll, empty, footer, browseButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            backdrop.addSubview(view)
        }
        let inset = LauncherAppearance.inset
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: inset),
            search.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: inset),
            search.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -inset),
            search.heightAnchor.constraint(equalToConstant: 36),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            footer.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            footer.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -inset),
            browseButton.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            browseButton.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            footer.trailingAnchor.constraint(lessThanOrEqualTo: browseButton.leadingAnchor, constant: -8)
        ])
    }

    private func keyHint(_ keys: String, action: String) -> NSView {
        let badge = SearchKeycap()
        badge.title = keys
        let label = NSTextField(labelWithString: action)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        let hint = NSStackView(views: [badge, label])
        hint.spacing = 5
        hint.alignment = .centerY
        hint.setAccessibilityElement(true)
        hint.setAccessibilityLabel("\(keys) \(action)")
        return hint
    }

    private func updateResults(preserveSelection: Bool = false) {
        guard panel.isVisible else { return }
        let previous = preserveSelection && results.indices.contains(table.selectedRow)
            ? results[table.selectedRow].url : nil
        results = model.catalog.search(search.stringValue, recent: model.preferences.recent)
        duplicateNames = Set(Dictionary(grouping: model.catalog.apps, by: \.name)
            .filter { $0.value.count > 1 }.keys)
        shortcutLabels = Dictionary(model.preferences.bindings.filter {
            $0.enabled && model.shortcutErrors[.launch($0.id)] == nil
        }.map { ($0.app.url, $0.key.title) }, uniquingKeysWith: { first, _ in first })
        table.reloadData()
        scroll.isHidden = results.isEmpty
        emptyLabel.superview?.isHidden = !results.isEmpty
        emptyLabel.stringValue = model.refreshed ? "没有找到匹配的应用" : "正在查找本机应用…"
        if !results.isEmpty {
            let index = results.firstIndex(where: { $0.url == previous }) ?? 0
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        updateResults()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        if textView.hasMarkedText() { return false }
        switch command {
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
            guard !results.isEmpty else { return false }
            let delta = command == #selector(NSResponder.moveUp(_:)) ? -1 : 1
            let index = min(max(table.selectedRow + delta, 0), results.count - 1)
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            open(row: table.selectedRow)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss(restoreFocus: true)
            return true
        default:
            return false
        }
    }

    func windowDidResignKey(_ notification: Notification) { dismiss() }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let app = results[row]
        let identifier = NSUserInterfaceItemIdentifier("AppResult")
        let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? AppResultCell) ?? AppResultCell()
        cell.identifier = identifier
        if icons[app.url] == nil { icons[app.url] = NSWorkspace.shared.icon(forFile: app.url.path) }
        cell.configure(app: app, icon: icons[app.url], showsFolder: duplicateNames.contains(app.name),
                       shortcut: shortcutLabels[app.url])
        return cell
    }

    @objc private func clickedResult() { open(row: table.clickedRow) }

    private func open(row: Int) {
        guard results.indices.contains(row) else { return }
        let app = results[row]
        dismiss()
        model.open(app)
    }

    @objc private func browse() {
        dismiss()
        NSApp.activate()
        if let app = model.chooseApp() { model.open(app) }
    }
}

@MainActor
private final class AppResultCell: NSTableCellView {
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let folder = NSTextField(labelWithString: "")
    private let binding = SearchKeycap()

    init() {
        super.init(frame: .zero)
        icon.imageScaling = .scaleProportionallyUpOrDown
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        folder.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        folder.textColor = .secondaryLabelColor
        folder.lineBreakMode = .byTruncatingMiddle

        let titles = NSStackView(views: [name, folder])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 3
        let row = NSStackView(views: [icon, titles, binding])
        row.spacing = LauncherAppearance.rowSpacing
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: LauncherAppearance.appIconSize),
            icon.heightAnchor.constraint(equalToConstant: LauncherAppearance.appIconSize)
        ])
        textField = name
        imageView = icon
    }

    required init?(coder: NSCoder) { nil }

    func configure(app: InstalledApp, icon: NSImage?, showsFolder: Bool, shortcut: String?) {
        self.icon.image = icon
        name.stringValue = app.name
        folder.stringValue = app.folder
        folder.isHidden = !showsFolder
        binding.title = shortcut ?? ""
        binding.isHidden = shortcut == nil
        setAccessibilityLabel(([app.name] + (showsFolder ? [app.folder] : []) + [shortcut].compactMap { $0 })
            .joined(separator: "，"))
    }
}

@MainActor
private final class SearchKeycap: NSView {
    private let label = NSTextField(labelWithString: "")

    var title: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.borderWidth = 1
        label.font = .monospacedSystemFont(ofSize: LauncherAppearance.shortcutSize, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7)
        ])
        updateColors()
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = LauncherAppearance.keyBackground.cgColor
            layer?.borderColor = LauncherAppearance.border.cgColor
        }
    }
}
