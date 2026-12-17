import Accelerate
import CoreAudio
import Foundation

/// Levels of the audio the Mac is playing, in six bands, for the live waveform.
/// Uses a private CoreAudio process tap: nothing is stored, only the six levels are kept.
final class LiveSpectrum: @unchecked Sendable {
    static let shared = LiveSpectrum()
    static let bands = 6

    private let queue = DispatchQueue(label: "ilhota.spectrum", qos: .userInteractive)
    private let lock = NSLock()
    private var levels = [Float](repeating: 0, count: bands)
    private var lastSignal = Date.distantPast

    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?

    private static let size = 1024
    private let fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
    private var samples: [Float] = []
    private var peak: Float = 1e-4
    private var sampleRate: Float = 48_000

    /// nil while there is no captured sound (no permission, silence): callers animate instead.
    func current() -> [Float]? {
        lock.lock(); defer { lock.unlock() }
        return Date().timeIntervalSince(lastSignal) < 1 ? levels : nil
    }

    func setRunning(_ on: Bool) { queue.async { self.wanted = on; on ? self.start() : self.stop() } }
    private var wanted = false

    private func start() {
        guard proc == nil else { return }
        guard AudioCapturePermission.isGranted else {
            // CoreAudio only checks the permission and hands over silence; asking is up to the app.
            // macOS shows the question once, later calls just return the answer.
            return AudioCapturePermission.request { ok in
                self.queue.async { if ok, self.wanted, AudioCapturePermission.isGranted { self.start() } }
            }
        }
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "Ilhota waveform"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return stop() }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) == noErr, format.mSampleRate > 0 {
            sampleRate = Float(format.mSampleRate)
        }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ilhota waveform",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr,
              AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue, { [weak self] _, input, _, _, _ in
                  self?.process(input)
              }) == noErr,
              AudioDeviceStart(device, proc) == noErr else { return stop() }
    }

    private func stop() {
        if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc) }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        proc = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        samples.removeAll()
    }

    private func process(_ input: UnsafePointer<AudioBufferList>) {
        let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let buffer = list.last, let data = buffer.mData else { return }
        let channels = max(1, Int(buffer.mNumberChannels))
        let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        let pointer = data.assumingMemoryBound(to: Float.self)
        for i in stride(from: 0, to: count, by: channels) { samples.append(pointer[i]) }
        guard samples.count >= Self.size else { return }
        let block = Array(samples.suffix(Self.size))
        samples.removeAll(keepingCapacity: true)
        analyze(block)
    }

    private func analyze(_ block: [Float]) {
        let half = Self.size / 2
        let windowed = vDSP.multiply(block, window)
        var real = [Float](repeating: 0, count: half), imag = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { r in
            imag.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                windowed.withUnsafeBytes {
                    vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half))
                }
                fft?.forward(input: split, output: &split)
                vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(half))
            }
        }
        let edges: [Float] = [60, 160, 400, 1_000, 2_500, 6_000, 14_000]
        let binWidth = sampleRate / Float(Self.size)
        let raw = (0..<Self.bands).map { b -> Float in
            let lo = max(1, Int(edges[b] / binWidth)), hi = min(half - 1, max(lo, Int(edges[b + 1] / binWidth)))
            // Music has less energy up high; weight the bands so all of them move.
            return vDSP.mean(magnitudes[lo...hi]) * powf(1.9, Float(b))
        }
        let loudest = raw.max() ?? 0
        peak = max(loudest, peak * 0.995, 1e-4)
        lock.lock()
        for b in 0..<Self.bands {
            let target = sqrtf(raw[b] / peak)
            levels[b] += (target - levels[b]) * (target > levels[b] ? 0.6 : 0.22)
        }
        if loudest > 1e-3 { lastSignal = Date() }
        lock.unlock()
    }
}

/// "System audio recording" permission. There is no public API to ask for it, so this uses TCC directly.
enum AudioCapturePermission {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    private static let service = "kTCCServiceAudioCapture" as CFString
    nonisolated(unsafe) private static let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_NOW)

    static var isGranted: Bool {
        guard let f = dlsym(tcc, "TCCAccessPreflight") else { return false }
        return unsafeBitCast(f, to: Preflight.self)(service, nil) == 0
    }

    static func request(_ done: @escaping @Sendable (Bool) -> Void) {
        guard let f = dlsym(tcc, "TCCAccessRequest") else { return done(false) }
        unsafeBitCast(f, to: Request.self)(service, nil) { done($0) }
    }
}
