import AudioToolbox
import CoreAudio
import Foundation

/// Reads and writes the default output device's volume through CoreAudio and
/// reports changes made elsewhere (Control Center, other apps).
@MainActor
final class VolumeController: ObservableObject {
    @Published private(set) var volume: Float = 0
    @Published private(set) var isMuted = false
    @Published private(set) var canSetVolume = false

    var onExternalChange: (() -> Void)?

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var lastSetAt = Date.distantPast
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?

    private static var volumeAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var defaultDeviceAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    func start() {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.bindDefaultDevice() }
        }
        deviceListener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddr, .main, block)
        bindDefaultDevice()
    }

    private func bindDefaultDevice() {
        if device != kAudioObjectUnknown {
            if let v = volumeListener { AudioObjectRemovePropertyListenerBlock(device, &Self.volumeAddr, .main, v) }
            if let m = muteListener { AudioObjectRemovePropertyListenerBlock(device, &Self.muteAddr, .main, m) }
        }
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddr, 0, nil, &size, &id)
        device = id

        var settable: DarwinBoolean = false
        canSetVolume = AudioObjectHasProperty(id, &Self.volumeAddr)
            && AudioObjectIsPropertySettable(id, &Self.volumeAddr, &settable) == noErr && settable.boolValue
        read()

        let v: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.didChangeExternally() }
        }
        let m: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.didChangeExternally() }
        }
        volumeListener = v
        muteListener = m
        AudioObjectAddPropertyListenerBlock(id, &Self.volumeAddr, .main, v)
        AudioObjectAddPropertyListenerBlock(id, &Self.muteAddr, .main, m)
    }

    private func read() {
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(device, &Self.volumeAddr, 0, nil, &size, &v) == noErr { volume = v }
        var mute: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(device, &Self.muteAddr, 0, nil, &size, &mute) == noErr { isMuted = mute != 0 }
    }

    private func didChangeExternally() {
        let before = (volume, isMuted)
        read()
        // Ignore echoes of our own writes; those already show the HUD.
        if Date().timeIntervalSince(lastSetAt) > 0.4, before != (volume, isMuted) { onExternalChange?() }
    }

    func step(up: Bool, fine: Bool) {
        let step: Float = fine ? 1 / 64 : 1 / 16
        if up && isMuted { setMuted(false) }
        var target = volume + (up ? step : -step)
        target = (target / step).rounded() * step
        setVolume(min(max(target, 0), 1))
    }

    func setVolume(_ value: Float) {
        var v = Float32(value)
        lastSetAt = Date()
        AudioObjectSetPropertyData(device, &Self.volumeAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        volume = value
        if value == 0 { setMuted(true) } else if isMuted { setMuted(false) }
    }

    func toggleMute() { setMuted(!isMuted) }

    private func setMuted(_ muted: Bool) {
        var m: UInt32 = muted ? 1 : 0
        lastSetAt = Date()
        AudioObjectSetPropertyData(device, &Self.muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        isMuted = muted
    }
}
