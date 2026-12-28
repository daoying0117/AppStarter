import SwiftUI

enum LauncherAppearance {
    static let margin: CGFloat = 24
    static let inset: CGFloat = 16
    static let radius: CGFloat = 12
    static let appIconSize: CGFloat = 30
    static let rowSpacing: CGFloat = 12
    static let shortcutSize: CGFloat = 12

    static let canvas = NSColor.windowBackgroundColor
    static let surface = NSColor.controlBackgroundColor
    static let frostedSurface = surface.withAlphaComponent(0.40)
    static let border = NSColor.separatorColor
    static let keyBackground = NSColor.quaternaryLabelColor.withAlphaComponent(0.09)
}

@MainActor
final class FrostedBackdrop: NSView {
    private let effect = NSVisualEffectView()

    init() {
        super.init(frame: .zero)
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.translatesAutoresizingMaskIntoConstraints = false
        addSubview(effect)
        NSLayoutConstraint.activate([
            effect.leadingAnchor.constraint(equalTo: leadingAnchor),
            effect.trailingAnchor.constraint(equalTo: trailingAnchor),
            effect.topAnchor.constraint(equalTo: topAnchor),
            effect.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(updateMaterial),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        updateMaterial()
    }

    required init?(coder: NSCoder) { nil }

    @objc private func updateMaterial() {
        effect.isHidden = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if effect.isHidden {
            LauncherAppearance.canvas.setFill()
            dirtyRect.fill()
        }
    }
}

struct FrostedWindowBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> FrostedBackdrop { FrostedBackdrop() }
    func updateNSView(_ view: FrostedBackdrop, context: Context) {}
}

struct LauncherCard<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: reduceTransparency ? LauncherAppearance.surface : LauncherAppearance.frostedSurface),
                        in: shape)
            .overlay { shape.strokeBorder(Color(nsColor: LauncherAppearance.border)).allowsHitTesting(false) }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: LauncherAppearance.radius)
    }
}

@MainActor
final class IconCache {
    static let shared = IconCache()

    private let cache = NSCache<NSURL, NSImage>()
    private var pending: [URL: [(NSImage?) -> Void]] = [:]
    private var failedWebsites: [URL: Date] = [:]

    init() { cache.countLimit = 500 }

    func cachedIcon(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func loadIcon(for url: URL, completion: @escaping (NSImage?) -> Void) {
        if let cached = cachedIcon(for: url) {
            completion(cached)
            return
        }
        pending[url, default: []].append(completion)
        guard pending[url]?.count == 1 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let image = NSWorkspace.shared.icon(forFile: url.path)
            self.cache.setObject(image, forKey: url as NSURL)
            for callback in self.pending.removeValue(forKey: url) ?? [] { callback(image) }
        }
    }

    func cachedWebsiteIcon(for url: URL) -> NSImage? {
        cachedIcon(for: WebsiteIconFetcher.origin(of: url))
    }

    func loadWebsiteIcon(for url: URL, completion: @escaping (NSImage?) -> Void) {
        let origin = WebsiteIconFetcher.origin(of: url)
        if let cached = cachedIcon(for: origin) {
            completion(cached)
            return
        }
        if let failedAt = failedWebsites[origin], Date().timeIntervalSince(failedAt) < 60 {
            completion(nil)
            return
        }
        pending[origin, default: []].append(completion)
        guard pending[origin]?.count == 1 else { return }
        Task { [weak self] in
            let data = await WebsiteIconFetcher.imageData(for: origin)
            let image = data.flatMap(NSImage.init(data:))
            guard let self else { return }
            if let image {
                self.cache.setObject(image, forKey: origin as NSURL)
                self.failedWebsites[origin] = nil
            } else {
                self.failedWebsites[origin] = Date()
            }
            for callback in self.pending.removeValue(forKey: origin) ?? [] { callback(image) }
        }
    }
}

struct WebsiteIconView: View {
    let url: URL
    var size: CGFloat = 32
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .clipShape(RoundedRectangle(cornerRadius: max(3, size * 0.18)))
            } else {
                Image(systemName: "globe")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.2)
                    .foregroundStyle(Color.accentColor)
                    .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: url) {
            if let cached = IconCache.shared.cachedWebsiteIcon(for: url) {
                image = cached
            } else {
                IconCache.shared.loadWebsiteIcon(for: url) { loaded in image = loaded }
            }
        }
    }
}

struct AppIconView: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable()
            } else {
                Image(systemName: "app").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: LauncherAppearance.appIconSize, height: LauncherAppearance.appIconSize)
        .accessibilityHidden(true)
        .task(id: url) {
            if let cached = IconCache.shared.cachedIcon(for: url) {
                image = cached
            } else {
                IconCache.shared.loadIcon(for: url) { loaded in image = loaded }
            }
        }
    }
}

struct LauncherAppLabel: View {
    let app: InstalledApp

    var body: some View {
        HStack(spacing: LauncherAppearance.rowSpacing) {
            AppIconView(url: app.url)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.body.weight(.medium)).lineLimit(1)
                Text(app.folder)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ShortcutBadge: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: LauncherAppearance.shortcutSize, weight: .medium, design: .monospaced))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(nsColor: LauncherAppearance.keyBackground), in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color(nsColor: LauncherAppearance.border))
            }
            .fixedSize()
    }
}
