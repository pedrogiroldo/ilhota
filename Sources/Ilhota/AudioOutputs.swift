import AppKit
import CoreAudio

/// Output-device picker shown from the player's device button.
@MainActor
enum AudioOutputs {
    nonisolated(unsafe) fileprivate static var defaultAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    static func showMenu() {
        let menu = NSMenu()
        let current = defaultDevice()
        for (id, name) in outputDevices() {
            let item = NSMenuItem(title: name, action: #selector(Target.pick(_:)), keyEquivalent: "")
            item.target = Target.shared
            item.tag = Int(id)
            item.state = id == current ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Ajustes de Som…", action: #selector(Target.openSettings), keyEquivalent: "")
        settings.target = Target.shared
        menu.addItem(settings)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @MainActor private final class Target: NSObject {
        static let shared = Target()
        @objc func pick(_ item: NSMenuItem) {
            var id = AudioObjectID(item.tag)
            AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &AudioOutputs.defaultAddr, 0, nil,
                                       UInt32(MemoryLayout<AudioObjectID>.size), &id)
        }
        @objc func openSettings() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
        }
    }

    private static func defaultDevice() -> AudioObjectID {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultAddr, 0, nil, &size, &id)
        return id
    }

    private static func outputDevices() -> [(AudioObjectID, String)] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size)
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids)

        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                     mScope: kAudioDevicePropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var s: UInt32 = 0
            AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &s)
            guard s > 0 else { return nil }
            var nameAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                      mScope: kAudioObjectPropertyScopeGlobal,
                                                      mElement: kAudioObjectPropertyElementMain)
            var name: Unmanaged<CFString>?
            var ns = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &ns, &name)
            return (id, (name?.takeRetainedValue() as String?) ?? "Dispositivo \(id)")
        }
    }
}
