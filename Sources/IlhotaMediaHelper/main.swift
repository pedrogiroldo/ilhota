// Media helper: talks to the private MediaRemote framework and streams
// now-playing state as JSON lines on stdout. Commands arrive on stdin.
//
// Since macOS 15.4, mediaremoted only answers clients whose code-signing
// identifier starts with "com.apple.", so build.sh signs this binary with
// `-i com.apple.ilhota.mediahelper`. The main app runs it as a child process.

import AppKit
import CryptoKit
import Foundation

let mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)

func sym<T>(_ name: String, _: T.Type) -> T? {
    guard let mr, let p = dlsym(mr, name) else { return nil }
    return unsafeBitCast(p, to: T.self)
}

typealias RegisterFn = @convention(c) (DispatchQueue) -> Void
typealias GetInfoFn = @convention(c) (DispatchQueue, @escaping ([String: Any]?) -> Void) -> Void
typealias IsPlayingFn = @convention(c) (DispatchQueue, @escaping (Bool) -> Void) -> Void
typealias GetClientFn = @convention(c) (DispatchQueue, @escaping (AnyObject?) -> Void) -> Void
typealias ClientBundleFn = @convention(c) (AnyObject?) -> Unmanaged<CFString>?
typealias SendCommandFn = @convention(c) (Int, CFDictionary?) -> Bool
typealias SetElapsedFn = @convention(c) (Double) -> Void

let register = sym("MRMediaRemoteRegisterForNowPlayingNotifications", RegisterFn.self)
let getInfo = sym("MRMediaRemoteGetNowPlayingInfo", GetInfoFn.self)
let isPlaying = sym("MRMediaRemoteGetNowPlayingApplicationIsPlaying", IsPlayingFn.self)
let getClient = sym("MRMediaRemoteGetNowPlayingClient", GetClientFn.self)
let clientBundle = sym("MRNowPlayingClientGetBundleIdentifier", ClientBundleFn.self)
let clientParentBundle = sym("MRNowPlayingClientGetParentAppBundleIdentifier", ClientBundleFn.self)
let sendCommand = sym("MRMediaRemoteSendCommand", SendCommandFn.self)
let setElapsed = sym("MRMediaRemoteSetElapsedTime", SetElapsedFn.self)

let out = FileHandle.standardOutput
var lastArtworkHash = ""
var lastPayload = ""

func emit(_ obj: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
          var line = String(data: data, encoding: .utf8) else { return }
    if line == lastPayload { return }
    lastPayload = line
    line += "\n"
    out.write(line.data(using: .utf8)!)
}

func refresh() {
    guard let getInfo else { return }
    getInfo(.main) { info in
        let info = info ?? [:]
        isPlaying?(.main) { playing in
            getClient?(.main) { client in
                var bundle: String?
                if let client {
                    bundle = clientParentBundle?(client)?.takeUnretainedValue() as String?
                    if bundle == nil { bundle = clientBundle?(client)?.takeUnretainedValue() as String? }
                }
                var obj: [String: Any] = [
                    "type": "state",
                    "playing": playing,
                    "title": info["kMRMediaRemoteNowPlayingInfoTitle"] as? String ?? "",
                    "artist": info["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? "",
                    "album": info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? "",
                    "duration": info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double ?? 0,
                    "elapsed": info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double ?? 0,
                    "rate": info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double ?? (playing ? 1 : 0),
                    "timestamp": (info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date ?? Date()).timeIntervalSince1970,
                    "bundle": bundle ?? "",
                    "shuffle": info["kMRMediaRemoteNowPlayingInfoShuffleMode"] as? Int ?? 0,
                ]
                if let art = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data, !art.isEmpty {
                    let hash = SHA256.hash(data: art).prefix(8).map { String(format: "%02x", $0) }.joined()
                    obj["artworkId"] = hash
                    if hash != lastArtworkHash {
                        lastArtworkHash = hash
                        obj["artwork"] = art.base64EncodedString()
                    }
                } else {
                    obj["artworkId"] = ""
                    lastArtworkHash = ""
                }
                emit(obj)
            }
        }
    }
}

// Commands (MRMediaRemoteCommand): 0 play, 1 pause, 2 toggle, 4 next, 5 previous, 6 shuffle.
func handle(_ line: String) {
    let parts = line.split(separator: " ")
    guard let cmd = parts.first else { return }
    switch cmd {
    case "toggle": _ = sendCommand?(2, nil)
    case "play": _ = sendCommand?(0, nil)
    case "pause": _ = sendCommand?(1, nil)
    case "next": _ = sendCommand?(4, nil)
    case "prev": _ = sendCommand?(5, nil)
    case "shuffle": _ = sendCommand?(6, nil) // advance shuffle mode
    case "seek": if parts.count > 1, let t = Double(parts[1]) { setElapsed?(t) }
    case "refresh": lastPayload = ""
    default: break
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { refresh() }
}

guard mr != nil, getInfo != nil else {
    emit(["type": "error", "message": "MediaRemote unavailable"])
    exit(1)
}

register?(.main)
for name in [
    "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
    "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
    "kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
] {
    NotificationCenter.default.addObserver(forName: .init(name), object: nil, queue: .main) { _ in refresh() }
}

var buffer = Data()
FileHandle.standardInput.readabilityHandler = { h in
    let chunk = h.availableData
    if chunk.isEmpty { exit(0) } // parent went away
    DispatchQueue.main.async {
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            if let s = String(data: lineData, encoding: .utf8) { handle(s.trimmingCharacters(in: .whitespaces)) }
        }
    }
}

Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in refresh() }
refresh()
RunLoop.main.run()
