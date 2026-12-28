import ServiceManagement
import SwiftUI

private enum SettingsSection: String, CaseIterable, Identifiable {
    case shortcuts
    case websites
    case general

    var id: Self { self }
    var title: String {
        switch self {
        case .shortcuts: "快捷键"
        case .websites: "网站直达"
        case .general: "通用"
        }
    }
    var icon: String {
        switch self {
        case .shortcuts: "keyboard"
        case .websites: "globe"
        case .general: "gearshape"
        }
    }
}

struct SettingsView: View {
    let model: LauncherModel
    let trySearch: () -> Void
    @State private var section: SettingsSection? = .shortcuts
    @State private var editor: BindingEditor?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: LauncherAppearance.margin) {
                    let current = section ?? .shortcuts
                    Text(current.title)
                        .font(.title.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    switch current {
                    case .shortcuts:
                        ShortcutSettings(model: model, trySearch: trySearch) { editor = BindingEditor(mode: $0) }
                    case .websites:
                        WebsiteSettings(model: model) { editor = BindingEditor(mode: $0) }
                    case .general:
                        GeneralSettings(model: model)
                    }
                }
                .frame(maxWidth: 720, alignment: .leading)
                .padding(LauncherAppearance.margin)
                .frame(maxWidth: .infinity)
            }
        }
        .background {
            FrostedWindowBackground()
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .sheet(item: $editor) { editor in
            BindingEditorView(model: model, editor: editor)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("应用启动器", systemImage: "sparkle.magnifyingglass")
                .font(.headline)
                .foregroundStyle(.primary)
                .symbolRenderingMode(.hierarchical)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)

            List(SettingsSection.allCases, selection: $section) { item in
                Label(item.title, systemImage: item.icon)
                    .tag(item)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .accessibilityLabel("设置分类")
        }
        .padding(.top, LauncherAppearance.inset)
        .frame(width: 168)
        .background(Color(nsColor: LauncherAppearance.surface).opacity(0.25))
    }
}

private struct ShortcutSettings: View {
    @ObservedObject var model: LauncherModel
    let trySearch: () -> Void
    let edit: (BindingEditor.Mode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: LauncherAppearance.margin) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeading(title: "快速搜索")
                searchCard
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeading(title: "应用直达")
                    Spacer()
                    Button { edit(.add) } label: {
                        Label("添加绑定", systemImage: "plus")
                    }
                }
                if model.preferences.bindings.isEmpty {
                    LauncherCard {
                        SettingsRow(icon: "arrow.up.forward.app", title: "还没有应用绑定",
                                    detail: "为常用应用添加快捷键，随时打开或切换。") {
                            EmptyView()
                        }
                    }
                } else {
                    LauncherCard {
                        ForEach(model.preferences.bindings) { binding in
                            VStack(spacing: 0) {
                                if binding.id != model.preferences.bindings.first?.id {
                                    Divider().padding(.horizontal, LauncherAppearance.inset)
                                }
                                AppBindingRow(binding: binding,
                                              issue: model.shortcutErrors[.launch(binding.id)],
                                              missing: isMissing(binding),
                                              edit: edit,
                                              toggle: { model.toggleBinding(binding.id) },
                                              remove: { model.removeBinding(binding.id) })
                            }
                        }
                    }
                }
            }
        }
    }

    private var searchCard: some View {
        LauncherCard {
            SettingsRow(icon: "magnifyingglass", title: "搜索应用", detail: "在任意应用中唤起搜索面板。") {
                if let key = model.preferences.searchKey {
                    Button { edit(.search) } label: { ShortcutBadge(title: key.title) }
                        .buttonStyle(.borderless)
                        .help("修改搜索快捷键")
                        .accessibilityLabel("修改搜索快捷键，当前为 \(key.title)")
                    Menu {
                        Button("修改快捷键…") { edit(.search) }
                        Button("清除搜索快捷键", role: .destructive) { model.removeSearchShortcut() }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("搜索快捷键操作")
                } else {
                    Button("录入快捷键…") { edit(.search) }
                        .buttonStyle(.borderedProminent)
                }
            }
            Divider().padding(.horizontal, LauncherAppearance.inset)
            HStack(alignment: .firstTextBaseline) {
                if let error = model.shortcutErrors[.search] {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Button("试用搜索", action: trySearch)
            }
            .padding(.horizontal, LauncherAppearance.inset)
            .padding(.vertical, 10)
        }
    }

    private func isMissing(_ binding: AppBinding) -> Bool {
        model.refreshed && !model.catalog.apps.contains {
            $0.url == binding.app.url && $0.bundleID == binding.app.bundleID
        }
    }
}

private struct AppBindingRow: View {
    let binding: AppBinding
    let issue: String?
    let missing: Bool
    let edit: (BindingEditor.Mode) -> Void
    let toggle: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LauncherAppLabel(app: binding.app).opacity(binding.enabled ? 1 : 0.6)
                Spacer(minLength: 8)
                Button { edit(.edit(binding)) } label: { ShortcutBadge(title: binding.key.title) }
                    .buttonStyle(.borderless)
                    .opacity(binding.enabled ? 1 : 0.65)
                    .help("修改快捷键")
                    .accessibilityLabel("修改 \(binding.app.name) 快捷键，当前为 \(binding.key.title)")
                Menu {
                    Button("修改快捷键…") { edit(.edit(binding)) }
                    Button("重新选择应用…") { edit(.replace(binding)) }
                    Button("删除绑定", role: .destructive, action: remove)
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("\(binding.app.name) 的绑定操作")
                Toggle("\(binding.app.name) 快捷键开关", isOn: Binding(
                    get: { binding.enabled },
                    set: { _ in toggle() }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help(binding.enabled ? "点击停用快捷键" : "点击启用快捷键")
            }
            if let issue {
                Label(issue, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.secondary)
            }
            if missing {
                Button("找不到应用，重新选择…") { edit(.replace(binding)) }
                    .buttonStyle(.link)
                    .font(.callout)
            }
        }
        .padding(LauncherAppearance.inset)
    }
}

private struct WebsiteSettings: View {
    @ObservedObject var model: LauncherModel
    let edit: (BindingEditor.Mode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("用全局快捷键在默认浏览器中打开网站。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button { edit(.addWebsite) } label: { Label("添加网站", systemImage: "plus") }
            }
            LauncherCard {
                if model.preferences.websites.isEmpty {
                    SettingsRow(icon: "globe", title: "还没有网站绑定", detail: "输入网址并录入一个组合键。") {
                        EmptyView()
                    }
                } else {
                    ForEach(model.preferences.websites) { binding in
                        VStack(alignment: .leading, spacing: 0) {
                            if binding.id != model.preferences.websites.first?.id {
                                Divider().padding(.horizontal, LauncherAppearance.inset)
                            }
                            SettingsRow(icon: "globe", title: binding.url.host() ?? binding.url.absoluteString,
                                        detail: binding.url.absoluteString, detailLineLimit: 1,
                                        siteURL: binding.url) {
                                Button { edit(.editWebsite(binding)) } label: { ShortcutBadge(title: binding.key.title) }
                                    .buttonStyle(.borderless)
                                    .opacity(binding.enabled ? 1 : 0.65)
                                    .help("编辑网址和快捷键")
                                    .accessibilityLabel("编辑网站绑定，当前快捷键为 \(binding.key.title)")
                                Menu {
                                    Button("编辑绑定…") { edit(.editWebsite(binding)) }
                                    Button("删除绑定", role: .destructive) { model.removeWebsite(binding.id) }
                                } label: { Image(systemName: "ellipsis.circle") }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                                .accessibilityLabel("网站绑定操作")
                                Toggle("网站快捷键开关", isOn: Binding(
                                    get: { binding.enabled },
                                    set: { _ in model.toggleWebsite(binding.id) }))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .help(binding.enabled ? "点击停用快捷键" : "点击启用快捷键")
                            }
                            if let error = model.shortcutErrors[.website(binding.id)] {
                                Label(error, systemImage: "exclamationmark.circle")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, LauncherAppearance.inset)
                                    .padding(.bottom, LauncherAppearance.inset)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: LauncherModel

    var body: some View {
        VStack(alignment: .leading, spacing: LauncherAppearance.margin) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeading(title: "启动")
                LauncherCard {
                    SettingsRow(icon: "power", title: "登录时启动", detail: "登录 Mac 后在菜单栏中运行。") {
                        Toggle("登录时启动", isOn: Binding(
                            get: { model.loginStatus == .enabled || model.loginStatus == .requiresApproval },
                            set: { model.setLaunchAtLogin($0) }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    if model.loginStatus == .requiresApproval {
                        Divider().padding(.horizontal, LauncherAppearance.inset)
                        Button("在系统设置中允许") { SMAppService.openSystemSettingsLoginItems() }
                            .padding(LauncherAppearance.inset)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionHeading(title: "应用目录")
                LauncherCard {
                    SettingsRow(icon: "square.grid.2x2", title: "本机应用",
                                detail: model.refreshing ? "正在查找本机应用…" : "已收录 \(model.catalog.apps.count) 项应用") {
                        if model.refreshing {
                            ProgressView().controlSize(.small).accessibilityLabel("正在刷新")
                        }
                        Button("刷新列表") { model.refresh() }.disabled(model.refreshing)
                    }
                }
            }
        }
    }
}

private struct SectionHeading: View {
    let title: String

    var body: some View {
        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
    }
}

private struct SettingsRow<Actions: View>: View {
    let icon: String
    let title: String
    let detail: String
    var detailLineLimit: Int? = nil
    var siteURL: URL? = nil
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: LauncherAppearance.rowSpacing) {
            if let siteURL {
                WebsiteIconView(url: siteURL, size: 32)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32, height: 32)
                    .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(detailLineLimit)
                    .truncationMode(.middle)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            HStack(spacing: 8) { actions }
        }
        .padding(LauncherAppearance.inset)
    }
}
