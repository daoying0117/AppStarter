import AppKit
import Carbon.HIToolbox

struct HotKey: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let label: String

    var title: String {
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return symbols.filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + label
    }

    func matches(_ other: Self) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    static func record(_ event: NSEvent) throws -> Self {
        let flags = event.modifierFlags
        guard !flags.intersection([.command, .control, .option]).isEmpty else {
            throw HotKeyError.modifierRequired
        }
        let modifiers = (flags.contains(.command) ? cmdKey : 0)
            | (flags.contains(.control) ? controlKey : 0)
            | (flags.contains(.option) ? optionKey : 0)
            | (flags.contains(.shift) ? shiftKey : 0)
        let reserved: [Int] = [kVK_Space, kVK_Tab, kVK_ANSI_Grave, kVK_ANSI_Q, kVK_ANSI_H]
        if modifiers == cmdKey && reserved.contains(Int(event.keyCode)) {
            throw HotKeyError.reserved
        }

        let labels: [Int: String] = [
            kVK_Space: "Space", kVK_Tab: "⇥", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤",
            kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
            kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
            kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
            kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"
        ]
        let character = event.characters(byApplyingModifiers: [])?.uppercased()
        guard let label = labels[Int(event.keyCode)] ?? character, !label.isEmpty,
              label.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw HotKeyError.unsupported
        }
        return Self(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), label: label)
    }
}

enum HotKeyError: LocalizedError {
    case modifierRequired, reserved, unsupported, duplicate, registration(OSStatus)

    var errorDescription: String? {
        switch self {
        case .modifierRequired: return "请同时按住 ⌘、⌃ 或 ⌥ 中的至少一个修饰键。"
        case .reserved: return "这个组合是 macOS 的常用快捷键，请换一组。"
        case .unsupported: return "无法录入这个按键，请换一组。"
        case .duplicate: return "这个组合已用于另一项绑定。请修改原绑定，或录入其他组合。"
        case .registration(let status):
            return "系统未能注册这个组合（\(status)）。请检查系统或其他工具的快捷键设置，或换一组。"
        }
    }
}

enum ShortcutAction: Hashable, Identifiable {
    case search
    case launch(UUID)
    case website(UUID)
    var id: Self { self }
}

@MainActor
final class HotKeys {
    private struct Registration {
        let reference: EventHotKeyRef
        let eventID: UInt32
        let key: HotKey
    }
    private static let signature: OSType = 0x41505354 // APST
    private var nextID: UInt32 = 1
    private var registrations: [ShortcutAction: Registration] = [:]
    private var eventHandler: EventHandlerRef?
    private var installationStatus: OSStatus = -1
    var onRelease: ((ShortcutAction) -> Void)?

    init() {
        var events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        installationStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, OSType(kEventParamDirectObject),
                OSType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr, identifier.signature == 0x41505354 else {
                return OSStatus(eventNotHandledErr)
            }
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
                let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { owner.deliver(identifier.id) }
            }
            return noErr
        }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }

    func assign(_ key: HotKey, to action: ShortcutAction) throws {
        if registrations[action]?.key.matches(key) == true { return }
        guard installationStatus == noErr else { throw HotKeyError.registration(installationStatus) }
        let id = nextID
        nextID &+= 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(key.keyCode, key.modifiers,
            EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { throw HotKeyError.registration(status) }
        remove(action)
        registrations[action] = Registration(reference: reference, eventID: id, key: key)
    }

    func remove(_ action: ShortcutAction) {
        if let old = registrations.removeValue(forKey: action) { UnregisterEventHotKey(old.reference) }
    }

    func suspend() {
        for action in Array(registrations.keys) { remove(action) }
    }

    func shutDown() {
        suspend()
        if let eventHandler { RemoveEventHandler(eventHandler) }
        eventHandler = nil
    }

    private func deliver(_ id: UInt32) {
        if let action = registrations.first(where: { $0.value.eventID == id })?.key {
            // Give AppKit a turn to finish processing the hot-key event before changing windows.
            Task { @MainActor [weak self] in
                guard self?.registrations[action]?.eventID == id else { return }
                self?.onRelease?(action)
            }
        }
    }
}
