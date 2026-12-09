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

struct LauncherAppLabel: View {
    let app: InstalledApp

    var body: some View {
        HStack(spacing: LauncherAppearance.rowSpacing) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable()
                .frame(width: LauncherAppearance.appIconSize, height: LauncherAppearance.appIconSize)
                .accessibilityHidden(true)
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
