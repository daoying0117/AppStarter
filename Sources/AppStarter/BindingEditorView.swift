import Carbon.HIToolbox
import SwiftUI

struct BindingEditor: Identifiable {
    enum Mode {
        case add, replace(AppBinding), search, edit(AppBinding)
        case addWebsite, editWebsite(WebsiteBinding)
    }

    let id = UUID()
    let mode: Mode

    var title: String {
        switch mode {
        case .add: "添加应用快捷键"
        case .replace: "重新选择应用"
        case .search: "搜索快捷键"
        case .edit: "修改应用快捷键"
        case .addWebsite: "添加网站快捷键"
        case .editWebsite: "编辑网站快捷键"
        }
    }
}

struct BindingEditorView: View {
    @ObservedObject var model: LauncherModel
    let editor: BindingEditor
    @Environment(\.dismiss) private var dismiss
    @FocusState private var addressFocused: Bool
    @State private var selected: InstalledApp?
    @State private var address = ""
    @State private var website: URL?
    @State private var candidate: HotKey?
    @State private var monitor: Any?
    @State private var error: String?
    @State private var didSuspend = false

    private var choosingApp: Bool {
        switch editor.mode {
        case .add: selected == nil
        case .replace: true
        case .search, .edit, .addWebsite, .editWebsite: false
        }
    }

    private var isWebsiteEditor: Bool {
        switch editor.mode {
        case .addWebsite, .editWebsite: true
        default: false
        }
    }

    private var enteringWebsite: Bool { isWebsiteEditor && website == nil }

    private var existingWebsite: WebsiteBinding? {
        if case .editWebsite(let binding) = editor.mode { return binding }
        return nil
    }

    private var instruction: String {
        if choosingApp { return "选择要打开或切换的应用。" }
        if enteringWebsite { return "输入要用默认浏览器打开的网址。" }
        return "按下要使用的组合键。"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: LauncherAppearance.inset) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(editor.title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(instruction)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if choosingApp {
                    ApplicationPicker(model: model, select: select)
                } else if enteringWebsite {
                    TextField("网址", text: $address, prompt: Text("example.com"))
                        .textFieldStyle(.roundedBorder)
                        .focused($addressFocused)
                        .autocorrectionDisabled()
                        .onSubmit(confirmAddress)
                } else {
                    recorder
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(LauncherAppearance.margin)

            Divider()
            HStack {
                if choosingApp {
                    Button("浏览其他应用…") {
                        if let app = model.chooseApp() { select(app) }
                    }
                } else if isWebsiteEditor && !enteringWebsite {
                    Button("返回网址", action: editAddress)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if enteringWebsite {
                    Button("继续", action: confirmAddress)
                        .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                } else if !choosingApp {
                    Button("保存", action: save).disabled(candidate == nil)
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, LauncherAppearance.margin)
            .padding(.vertical, 12)
        }
        .frame(width: 490)
        .background { FrostedWindowBackground().allowsHitTesting(false) }
        .defaultFocus($addressFocused, true)
        .onAppear {
            if isWebsiteEditor {
                address = existingWebsite?.url.absoluteString ?? ""
                candidate = existingWebsite?.key
            } else if choosingApp {
                model.refreshIfNeeded()
            } else {
                beginCapture()
            }
        }
        .onDisappear {
            endCapture()
            resumeHotKeys()
        }
    }

    private var targetApp: InstalledApp? {
        if case .edit(let binding) = editor.mode { return binding.app }
        return selected
    }

    private var recorder: some View {
        LauncherCard {
            if let targetApp {
                LauncherAppLabel(app: targetApp).padding(LauncherAppearance.inset)
                Divider().padding(.horizontal, LauncherAppearance.inset)
            }
            if let website {
                HStack(spacing: LauncherAppearance.rowSpacing) {
                    WebsiteIconView(url: website, size: 24)
                    Text(website.absoluteString)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(LauncherAppearance.inset)
                Divider().padding(.horizontal, LauncherAppearance.inset)
            }
            VStack(spacing: 8) {
                Image(systemName: "keyboard")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                if let candidate {
                    ShortcutBadge(title: candidate.title)
                        .accessibilityLabel("录入的快捷键 \(candidate.title)")
                } else {
                    Text("等待按键").font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            if case .search = editor.mode {
                Text("例如 ⌃⌥Space")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, LauncherAppearance.inset)
            }
        }
    }

    private func confirmAddress() {
        guard enteringWebsite else { return }
        guard let url = WebsiteBinding.address(from: address) else {
            error = "请输入有效的网址，例如 https://example.com。"
            return
        }
        website = url
        error = nil
        beginCapture()
    }

    private func editAddress() {
        endCapture()
        resumeHotKeys()
        website = nil
        error = nil
    }

    private func select(_ app: InstalledApp) {
        if case .replace(let binding) = editor.mode {
            model.replaceApp(for: binding.id, with: app)
            dismiss()
        } else {
            selected = app
            beginCapture()
        }
    }

    private func beginCapture() {
        guard monitor == nil else { return }
        model.hotKeys.suspend()
        didSuspend = true
        let modifierKeyCodes: Set<UInt16> = [UInt16(kVK_Shift), UInt16(kVK_RightShift),
            UInt16(kVK_Command), UInt16(kVK_RightCommand), UInt16(kVK_Option), UInt16(kVK_RightOption),
            UInt16(kVK_Control), UInt16(kVK_RightControl), UInt16(kVK_Function), UInt16(kVK_CapsLock)]
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed = MainActor.assumeIsolated {
                guard event.window?.isSheet == true else { return false }
                let unmodified = event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
                if event.keyCode == UInt16(kVK_Escape), unmodified {
                    dismiss()
                    return true
                }
                if event.isARepeat || modifierKeyCodes.contains(event.keyCode) { return true }
                if unmodified, [kVK_Return, kVK_Tab, kVK_Space, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)) {
                    return false
                }
                do {
                    candidate = try HotKey.record(event)
                    error = nil
                } catch {
                    candidate = nil
                    self.error = error.localizedDescription
                }
                return true
            }
            return consumed ? nil : event
        }
    }

    private func endCapture() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func resumeHotKeys() {
        if didSuspend { model.restoreHotKeys() }
        didSuspend = false
    }

    private func save() {
        guard let candidate else { return }
        endCapture()
        resumeHotKeys()
        do {
            switch editor.mode {
            case .search:
                try model.saveSearchShortcut(candidate)
            case .edit(let binding):
                try model.saveAppShortcut(candidate, id: binding.id, app: binding.app)
            case .add:
                guard let selected else { return }
                try model.saveAppShortcut(candidate, id: editor.id, app: selected)
            case .addWebsite, .editWebsite:
                guard let website else { return }
                try model.saveWebsiteShortcut(candidate, id: existingWebsite?.id ?? editor.id, url: website)
            case .replace: return
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
            beginCapture()
        }
    }
}

private struct ApplicationPicker: View {
    @ObservedObject var model: LauncherModel
    let select: (InstalledApp) -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("搜索应用名称", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(nsColor: reduceTransparency ? LauncherAppearance.surface : LauncherAppearance.frostedSurface),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(searchFocused ? Color.accentColor : Color(nsColor: LauncherAppearance.border))
                    .allowsHitTesting(false)
            }
            LauncherCard {
                let apps = model.catalog.search(query, recent: model.preferences.recent, limit: Int.max)
                if apps.isEmpty {
                    if model.refreshing {
                        ProgressView("正在查找本机应用…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView("没有找到匹配的应用", systemImage: "magnifyingglass")
                    }
                } else {
                    List(apps) { app in
                        Button { select(app) } label: {
                            HStack {
                                LauncherAppLabel(app: app)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .clipShape(RoundedRectangle(cornerRadius: LauncherAppearance.radius))
                }
            }
            .frame(height: 252)
        }
        .onAppear { searchFocused = true }
    }
}
