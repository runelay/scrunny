import AppKit
import Carbon.HIToolbox

struct HotKeySpec: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let label: String

    init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !flags.intersection([.command, .option, .control]).isEmpty else { return nil }
        guard let key = HotKeySpec.keyName(for: event) else { return nil }
        var modifiers = 0
        var label = ""
        if flags.contains(.control) { modifiers |= controlKey; label += "⌃" }
        if flags.contains(.option) { modifiers |= optionKey; label += "⌥" }
        if flags.contains(.shift) { modifiers |= shiftKey; label += "⇧" }
        if flags.contains(.command) { modifiers |= cmdKey; label += "⌘" }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), label: label + key)
    }

    private static func keyName(for event: NSEvent) -> String? {
        let digits: [Int: String] = [
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
            kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: L10n.tr("hotkey.space")
        ]
        if let digit = digits[Int(event.keyCode)] { return digit }
        guard let character = event.characters(byApplyingModifiers: [])?.uppercased().first else { return nil }
        guard character.isLetter || character.isNumber || character.isPunctuation || character.isSymbol else { return nil }
        guard let scalar = character.unicodeScalars.first, scalar.value < 0xF700 || scalar.value > 0xF8FF else { return nil }
        return String(character)
    }
}

enum HotKeyConfig {
    static let standard = HotKeySpec(keyCode: UInt32(kVK_ANSI_4), modifiers: UInt32(cmdKey | shiftKey), label: "⌘⇧4")
    static let alternative = HotKeySpec(keyCode: UInt32(kVK_ANSI_4), modifiers: UInt32(controlKey | shiftKey), label: "⌃⇧4")
    static let recording = HotKeySpec(keyCode: UInt32(kVK_ANSI_6), modifiers: UInt32(cmdKey | shiftKey), label: "⌘⇧6")
}

@MainActor
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter(key: "hotKeySpec", fallback: HotKeyConfig.standard)
    static let recording = HotKeyCenter(key: "recordingHotKeySpec", fallback: HotKeyConfig.recording)

    static var all: [HotKeyCenter] { [shared, recording] }

    private let key: String

    @Published private(set) var spec: HotKeySpec
    @Published private(set) var isRegistered = false
    var action: (() -> Void)?
    private var hotKey: HotKey?

    private init(key: String, fallback: HotKeySpec) {
        self.key = key
        let stored = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(HotKeySpec.self, from: $0) }
        spec = stored ?? fallback
    }

    @discardableResult
    func register() -> Bool {
        hotKey = nil
        guard action != nil else {
            isRegistered = false
            return false
        }
        hotKey = HotKey(keyCode: spec.keyCode, modifiers: spec.modifiers) { [weak self] in
            MainActor.assumeIsolated { self?.action?() }
        }
        isRegistered = hotKey != nil
        return isRegistered
    }

    func suspend() {
        hotKey = nil
    }

    @discardableResult
    func use(_ newSpec: HotKeySpec) -> Bool {
        let previous = spec
        spec = newSpec
        guard register() else {
            spec = previous
            register()
            return false
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(newSpec), forKey: key)
        return true
    }
}

final class HotKey {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var eventHandlerInstalled = false
    private static var nextID: UInt32 = 1

    private var hotKeyRef: EventHotKeyRef?
    private let identifier: UInt32

    init?(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        HotKey.installEventHandlerIfNeeded()
        identifier = HotKey.nextID
        HotKey.nextID += 1
        let hotKeyID = EventHotKeyID(signature: OSType(0x4D4C4452), id: identifier)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return nil }
        hotKeyRef = ref
        HotKey.handlers[identifier] = action
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        HotKey.handlers[identifier] = nil
    }

    private static func installEventHandlerIfNeeded() {
        guard !eventHandlerInstalled else { return }
        eventHandlerInstalled = true
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr else { return status }
            let id = hotKeyID.id
            DispatchQueue.main.async {
                HotKey.handlers[id]?()
            }
            return noErr
        }, 1, &eventType, nil, nil)
    }
}
