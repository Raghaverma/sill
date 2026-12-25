import AppKit
import AudioToolbox
import CoreAudio

/// The volume of whatever is playing sound right now.
@MainActor
enum Volume {
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static var device: AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }

    static var level: Float? {
        get {
            var v = Float(0)
            var size = UInt32(MemoryLayout<Float>.size)
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
            return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v) == noErr ? v : nil
        }
        set {
            guard var v = newValue.map({ min(max($0, 0), 1) }) else { return }
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float>.size), &v)
            if v > 0, muted { muted = false }
        }
    }

    static var muted: Bool {
        get {
            var v = UInt32(0)
            var size = UInt32(MemoryLayout<UInt32>.size)
            var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v) == noErr && v == 1
        }
        set {
            var v = UInt32(newValue ? 1 : 0)
            var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
        }
    }

    static var deviceName: String {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var a = address(kAudioObjectPropertyName)
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &name) == noErr, let name else { return "Speakers" }
        return name.takeRetainedValue() as String
    }

    private static var watched: AudioDeviceID = 0
    private static var onLevel: (() -> Void)?
    private static var onDevice: (() -> Void)?
    private static let levelBlock: AudioObjectPropertyListenerBlock = { _, _ in MainActor.assumeIsolated { Volume.onLevel?() } }
    private static let deviceBlock: AudioObjectPropertyListenerBlock = { _, _ in
        MainActor.assumeIsolated { Volume.watchLevel(); Volume.onDevice?() }
    }

    static func watch(level: @escaping () -> Void, device: @escaping () -> Void) {
        let first = onLevel == nil
        onLevel = level
        onDevice = device
        guard first else { return }
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, deviceBlock)
        watchLevel()
    }

    private static func watchLevel() {
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var a = address(selector, kAudioDevicePropertyScopeOutput)
            if watched != 0 { AudioObjectRemovePropertyListenerBlock(watched, &a, .main, levelBlock) }
            AudioObjectAddPropertyListenerBlock(device, &a, .main, levelBlock)
        }
        watched = device
    }
}

/// Brightness of the built-in display, or else of the first one that lets macOS set it. Most displays from other makers don't, and then it's nil.
@MainActor
enum Brightness {
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n)
        let on = ids.prefix(Int(n))
        return on.first { CGDisplayIsBuiltin($0) != 0 } ?? on.first { read($0) != nil }
    }

    private static func read(_ display: CGDirectDisplayID) -> Float? {
        typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
        guard let lib, let f = dlsym(lib, "DisplayServicesGetBrightness") else { return nil }
        var v = Float(0)
        return unsafeBitCast(f, to: Get.self)(display, &v) == 0 ? v : nil
    }

    static var level: Float? {
        get { display.flatMap(read) }
        set {
            typealias Set = @convention(c) (UInt32, Float) -> Int32
            guard let newValue, let lib, let f = dlsym(lib, "DisplayServicesSetBrightness"), let display else { return }
            _ = unsafeBitCast(f, to: Set.self)(display, min(max(newValue, 0), 1))
        }
    }
}

@MainActor
enum Appearance {
    static var isDark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    static func toggle() {
        typealias Set = @convention(c) (Bool) -> Void
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let f = dlsym(lib, "SLSSetAppearanceThemeLegacy") else { return }
        unsafeBitCast(f, to: Set.self)(!isDark)
    }
}
