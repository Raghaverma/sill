import AppKit
import Carbon.HIToolbox

struct KeyCombo: Codable, Hashable {
    var code: UInt32
    var control = false
    var option = false
    var command = false
    var shift = false

    var carbon: UInt32 {
        UInt32((control ? controlKey : 0) | (option ? optionKey : 0) | (command ? cmdKey : 0) | (shift ? shiftKey : 0))
    }

    var flags: CGEventFlags {
        var f: CGEventFlags = []
        if control { f.insert(.maskControl) }
        if option { f.insert(.maskAlternate) }
        if command { f.insert(.maskCommand) }
        if shift { f.insert(.maskShift) }
        return f
    }

    init(code: Int, control: Bool = false, option: Bool = false, command: Bool = false, shift: Bool = false) {
        self.code = UInt32(code); self.control = control; self.option = option; self.command = command; self.shift = shift
    }

    /// Nil when no modifier is held, unless it's a function key: a bare letter would swallow typing.
    init?(event: NSEvent) {
        let m = event.modifierFlags
        self.init(code: Int(event.keyCode), control: m.contains(.control), option: m.contains(.option), command: m.contains(.command), shift: m.contains(.shift))
        guard control || option || command || Self.functionKeys.contains(Int(code)) else { return nil }
    }

    private static let functionKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
                                                 kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]

    var label: String { (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + Self.name(Int(code)) }

    private static func name(_ code: Int) -> String {
        let fixed: [Int: String] = [kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Return: "↩", kVK_Delete: "⌫",
                                    kVK_ForwardDelete: "⌦", kVK_Space: "Space", kVK_Escape: "⎋", kVK_Tab: "⇥", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
                                    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9",
                                    kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        if let f = fixed[code] { return f }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, chars = [UniChar](repeating: 0, count: 4), n = 0
        _ = data.withUnsafeBytes {
            UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &n, &chars)
        }
        return String(utf16CodeUnits: chars, count: n).uppercased()
    }

    /// Types this shortcut into the front app. Needs Accessibility.
    func press() {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)
            e?.flags = flags
            e?.post(tap: .cgSessionEventTap)
        }
    }
}

/// System-wide shortcuts. These need no permission.
@MainActor
final class HotKeys {
    static let shared = HotKeys()
    private var actions: [UInt32: () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var groups: [String: [UInt32]] = [:]
    private var nextID: UInt32 = 1
    private var installed = false

    /// Replaces every shortcut in a group. Returns the ones another app already holds.
    @discardableResult
    func set(_ group: String, _ keys: [(KeyCombo, () -> Void)]) -> [KeyCombo] {
        clear(group)
        install()
        var taken: [KeyCombo] = []
        for (combo, action) in keys {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x53494C4C, id: nextID)
            let status = RegisterEventHotKey(combo.code, combo.carbon, id, GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref else { taken.append(combo); continue }
            refs[nextID] = ref
            actions[nextID] = action
            groups[group, default: []].append(nextID)
            nextID += 1
        }
        return taken
    }

    func clear(_ group: String) {
        for id in groups.removeValue(forKey: group) ?? [] {
            if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) }
            actions[id] = nil
        }
    }

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            MainActor.assumeIsolated { HotKeys.shared.actions[id.id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

enum DoubleTapKey: String, Codable, CaseIterable {
    case command, option, control, shift, off
    var label: String {
        switch self {
        case .command: "⌘ Command"
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .shift: "⇧ Shift"
        case .off: "Off"
        }
    }
    var flag: NSEvent.ModifierFlags? {
        switch self {
        case .command: .command
        case .option: .option
        case .control: .control
        case .shift: .shift
        case .off: nil
        }
    }
}

/// Two quick taps of one modifier with nothing else pressed. Holding it, or using it in a shortcut, never counts.
struct DoubleTap {
    var maxHold = 0.22
    var maxGap = 0.32
    private var downAt: TimeInterval?
    private var lastTap: TimeInterval?

    init() {}

    mutating func other() { downAt = nil; lastTap = nil }

    /// `held` is whether the watched key is down; `alone` is whether no other modifier is.
    mutating func flags(held: Bool, alone: Bool, at t: TimeInterval) -> Bool {
        guard alone else { other(); return false }
        if held {
            if let l = lastTap, t - l > maxGap { lastTap = nil }
            downAt = t
            return false
        }
        guard let d = downAt else { return false }
        downAt = nil
        guard t - d <= maxHold else { lastTap = nil; return false }
        if lastTap != nil { lastTap = nil; return true }
        lastTap = t
        return false
    }
}
