import Carbon.HIToolbox
import SwiftUI

struct BindingEditor: Identifiable {
    enum Mode {
        case add, replace(AppBinding), search, edit(AppBinding)
    }

    let id = UUID()
    let mode: Mode

    var title: String {
        switch mode {
        case .add: "添加应用快捷键"
        case .replace: "重新选择应用"
        case .search: "搜索快捷键"
        case .edit: "修改应用快捷键"
        }
    }
}

struct BindingEditorView: View {
    @ObservedObject var model: LauncherModel
    let editor: BindingEditor
    @Environment(\.dismiss) private var dismiss
    @State private var selected: InstalledApp?
    @State private var candidate: HotKey?
    @State private var monitor: Any?
    @State private var error: String?
    @State private var didSuspend = false

    private var choosingApp: Bool {
        switch editor.mode {
        case .add: selected == nil
        case .replace: true
        case .search, .edit: false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: LauncherAppearance.inset) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(editor.title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(choosingApp ? "选择要打开或切换的应用。" : "按下要使用的组合键。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if choosingApp {
                    ApplicationPicker(model: model, select: select)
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
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if !choosingApp {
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
        .onAppear {
            if choosingApp { model.refreshIfNeeded() }
            else { beginCapture() }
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
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed = MainActor.assumeIsolated {
                guard event.window?.isSheet == true else { return false }
                let unmodified = event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
                if event.keyCode == UInt16(kVK_Escape), unmodified {
                    dismiss()
                    return true
                }
                if event.isARepeat { return true }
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
            case .search: try model.saveShortcut(candidate, for: .search)
            case .edit(let binding): try model.saveShortcut(candidate, for: .launch(binding.id))
            case .add: try model.saveShortcut(candidate, for: .launch(editor.id), app: selected)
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
