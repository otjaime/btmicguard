import CoreAudio
import Foundation
import IOKit

// CoreAudio / IOKit glue. This file only reads and writes HAL *properties*: it never opens an
// audio stream, so it cannot record or transmit audio and needs no microphone permission.

let systemObject = AudioObjectID(kAudioObjectSystemObject)
let environment = ProcessInfo.processInfo.environment
/// Last line of defence for tests and cautious users: with this set, nothing is ever changed.
let dryRunForced = environment["BTMICGUARD_DRY_RUN"] != nil
let stateDir = URL(fileURLWithPath: environment["BTMICGUARD_STATE_DIR"]
    ?? NSHomeDirectory() + "/Library/Application Support/btmicguard")
let pauseFlag = stateDir.appendingPathComponent("paused")
let previousInputFile = stateDir.appendingPathComponent("previous-input")
let lastMicFile = stateDir.appendingPathComponent("last-mic")
let welcomedFile = stateDir.appendingPathComponent("welcomed")  // the app has shown its panel once

var logSink: (String) -> Void = { print($0) }  // the listener test swaps this to capture lines
func log(_ message: String) { logSink("\(ISO8601DateFormatter().string(from: Date())) \(message)") }

// MARK: - HAL property access

func address(_ selector: AudioObjectPropertySelector,
             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, as type: T.Type) -> T? {
    var addr = address(selector)
    var size = UInt32(MemoryLayout<T>.size)
    let pointer = UnsafeMutablePointer<T>.allocate(capacity: 1)
    defer { pointer.deallocate() }
    guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, pointer) == noErr else { return nil }
    return pointer.pointee
}

func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    guard let reference = read(object, selector, as: Unmanaged<CFString>?.self),
          let string = reference else { return nil }
    return string.takeRetainedValue() as String
}

func readIDs(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
    var addr = address(selector, scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ids) == noErr else { return [] }
    return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
}

/// Runs `handler` on the main queue whenever the property changes. False if CoreAudio refuses.
@discardableResult
func listen(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ handler: @escaping () -> Void) -> Bool {
    var addr = address(selector)
    return AudioObjectAddPropertyListenerBlock(object, &addr, DispatchQueue.main) { _, _ in handler() } == noErr
}

func fourCC(_ code: UInt32) -> String {
    if code == 0 { return "unknown" }
    let bytes = [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }
    return String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? "\(code)"
}

func readDevices() -> [Device] {
    readIDs(systemObject, kAudioHardwarePropertyDevices).map { id in
        let code = read(id, kAudioDevicePropertyTransportType, as: UInt32.self) ?? 0
        let transport: Transport
        switch code {
        case kAudioDeviceTransportTypeBuiltIn: transport = .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: transport = .bluetooth
        default: transport = .other(fourCC(code))
        }
        return Device(id: id,
                      uid: readString(id, kAudioDevicePropertyDeviceUID) ?? "",
                      name: readString(id, kAudioObjectPropertyName) ?? "?",
                      transport: transport,
                      hasInput: !readIDs(id, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput).isEmpty)
    }
}

func readDefaultInput() -> AudioObjectID {
    read(systemObject, kAudioHardwarePropertyDefaultInputDevice, as: AudioObjectID.self) ?? 0
}

/// The only write this tool ever makes to the audio system.
func writeDefaultInput(_ id: AudioObjectID) -> OSStatus {
    guard !dryRunForced else { return kAudioHardwareIllegalOperationError }
    var addr = address(kAudioHardwarePropertyDefaultInputDevice)
    var value = id
    return AudioObjectSetPropertyData(systemObject, &addr, 0, nil,
                                      UInt32(MemoryLayout<AudioObjectID>.size), &value)
}

func readLidClosed() -> Bool {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != 0 else { return false }
    defer { IOObjectRelease(root) }
    let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
    return (value?.takeRetainedValue() as? Bool) ?? false  // the key is absent on desktop Macs
}

/// An app with an input stream open, and the devices it reads from.
struct Capture {
    let pid: pid_t
    let bundleID: String
    let devices: [AudioObjectID]
}

func readCaptures() -> [Capture] {  // empty on the older macOS versions without process objects
    readIDs(systemObject, kAudioHardwarePropertyProcessObjectList)
        .filter { read($0, kAudioProcessPropertyIsRunningInput, as: UInt32.self) == 1 }
        .map { Capture(pid: read($0, kAudioProcessPropertyPID, as: pid_t.self) ?? -1,
                       bundleID: readString($0, kAudioProcessPropertyBundleID) ?? "?",
                       devices: readIDs($0, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput)) }
}

/// The calls the guard depends on, swappable so the tests can simulate a headset taking over the
/// input without touching the real audio setup.
struct HAL {
    var devices: () -> [Device] = readDevices
    var defaultInput: () -> AudioObjectID = readDefaultInput
    var setDefaultInput: (AudioObjectID) -> OSStatus = writeDefaultInput
    var lidClosed: () -> Bool = readLidClosed
    var isRunning: (AudioObjectID) -> Bool = {
        read($0, kAudioDevicePropertyDeviceIsRunningSomewhere, as: UInt32.self) == 1
    }
    var captures: () -> [Capture] = readCaptures
}
var hal = HAL()

// MARK: - Guard state (a few small files; nothing else is persisted)

var isPaused: Bool { FileManager.default.fileExists(atPath: pauseFlag.path) }

func setPaused(_ paused: Bool) throws {
    if paused {
        try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
        try Data().write(to: pauseFlag)
    } else if isPaused {
        try FileManager.default.removeItem(at: pauseFlag)
    }
}

func save(_ uid: String, to file: URL) {
    try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
    try? uid.write(to: file, atomically: true, encoding: .utf8)
}

func savedUID(_ file: URL) -> String? {
    (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - Commands

var backoff = Backoff()

/// Reads the current state, decides and (unless dry-run) applies. False only if a real switch failed.
@discardableResult
func enforce(_ options: Options, trigger: String) -> Bool {
    let devices = hal.devices()
    let currentID = hal.defaultInput()
    let current = devices.first { $0.id == currentID }
    if let current, current.isPhysicalMic, !options.dryRun, savedUID(lastMicFile) != current.uid {
        save(current.uid, to: lastMicFile)  // where to go back to when a headset takes over
    }
    let decision = decide(devices: devices, defaultInputID: currentID, lidClosed: hal.lidClosed(),
                          prefer: options.prefer, lastUsed: savedUID(lastMicFile), paused: isPaused)
    guard case .switchTo(let target) = decision else {
        if case .keep(let reason) = decision { log("\(trigger): keeping input (\(reason))") }
        return true
    }
    let change = "\"\(current?.name ?? "?")\" -> \"\(target.name)\""
    if options.dryRun {
        log("\(trigger): [dry-run] would switch input \(change)")
        return true
    }
    let now = Date()
    let wasBlocked = backoff.isBlocked(now)
    guard backoff.allow(now) else {
        if !wasBlocked {
            log("\(trigger): something keeps re-selecting the Bluetooth mic; backing off \(Int(backoff.pause))s")
            DispatchQueue.main.asyncAfter(deadline: .now() + backoff.pause) {
                _ = enforce(options, trigger: "back-off ended")
            }
        }
        return true
    }
    if let current { save(current.uid, to: previousInputFile) }  // so `restore` can undo this switch
    let status = hal.setDefaultInput(target.id)
    log(status == noErr ? "\(trigger): switched input \(change)"
                        : "\(trigger): FAILED to switch input \(change) (OSStatus \(status))")
    return status == noErr
}

/// Called after every audio event, so that the app can update what it shows.
var onChange: () -> Void = {}
/// False while CoreAudio refuses the listeners, which means that nothing is being protected.
private(set) var isWatching = false
private var registration = 0

/// Registers the listeners and applies the policy once. The caller keeps the main queue running.
func startWatching(_ options: Options) {
    registration += 1
    let current = registration
    isWatching = [(kAudioHardwarePropertyDefaultInputDevice, "default input changed"),
                  (kAudioHardwarePropertyDevices, "devices changed"),
                  (kAudioHardwarePropertyServiceRestarted, "audio service restarted")].allSatisfy { selector, trigger in
        listen(systemObject, selector) {
            guard current == registration else { return }  // superseded, in case it outlived a restart
            if selector == kAudioHardwarePropertyServiceRestarted {
                // Apple: when the audio service restarts, clients must add their listeners again.
                log("\(trigger): listening again")
                startWatching(options)
            } else {
                enforce(options, trigger: trigger)
            }
            onChange()
        }
    }
    if !isWatching {
        log("could not listen for audio changes; trying again in 5s")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { startWatching(options); onChange() }
    }
    // ponytail: the lid is only re-read on audio events (no IOKit lid notification), so opening
    // the lid does not re-evaluate until the next device/default change. Add one if it matters.
    enforce(options, trigger: "start")
}

/// A microphone picked by hand in the app. A Bluetooth one also pauses the guard, which would undo
/// it at once; any other one resumes it, and becomes the one to go back to.
func choose(_ device: Device, _ options: Options) -> Bool {
    if options.dryRun {
        log("[dry-run] would use \"\(device.name)\"")
        return true
    }
    let onHeadset = device.transport == .bluetooth
    try? setPaused(onHeadset)
    if !onHeadset { save(device.uid, to: lastMicFile) }
    return hal.setDefaultInput(device.id) == noErr
}

func restore(_ options: Options) -> Bool {
    let uid = savedUID(previousInputFile) ?? ""
    guard !uid.isEmpty, let device = hal.devices().first(where: { $0.uid == uid && $0.hasInput }) else {
        print("Nothing to restore: the guard has not switched the input, or that device is not connected.")
        return false
    }
    if options.dryRun {
        print("[dry-run] would pause the guard and set the default input back to \"\(device.name)\"")
        return true
    }
    do { try setPaused(true) } catch {
        print("Could not pause the guard: \(error.localizedDescription)")
        return false
    }
    let status = hal.setDefaultInput(device.id)
    print(status == noErr
        ? "Guard paused and default input set back to \"\(device.name)\". Run `btmicguard resume` to re-enable."
        : "FAILED to restore the input (OSStatus \(status)). The guard is now paused.")
    return status == noErr
}

func printStatus(_ options: Options) {
    let devices = hal.devices()
    let inputID = hal.defaultInput()
    let outputID = read(systemObject, kAudioHardwarePropertyDefaultOutputDevice, as: AudioObjectID.self) ?? 0
    func describe(_ id: AudioObjectID) -> String {
        guard let device = devices.first(where: { $0.id == id }) else { return "none" }
        let rate = read(id, kAudioDevicePropertyNominalSampleRate, as: Float64.self).map { ", \(Int($0)) Hz" } ?? ""
        return "\(device.name) [\(device.transport.label)\(rate)]"
    }
    print("Default input:  \(describe(inputID))")
    print("Default output: \(describe(outputID))")
    print("Lid closed:     \(hal.lidClosed() ? "yes" : "no")")
    print("Guard:          \(isPaused ? "paused" : "not paused")")
    switch decide(devices: devices, defaultInputID: inputID, lidClosed: hal.lidClosed(),
                  prefer: options.prefer, lastUsed: savedUID(lastMicFile), paused: isPaused) {
    case .keep(let reason): print("Would do now:   nothing (\(reason))")
    case .switchTo(let target): print("Would do now:   switch input to \"\(target.name)\"")
    }

    print("\nInput devices (* = default):")
    for device in devices where device.hasInput {
        var line = " \(device.id == inputID ? "*" : " ") \(device.name) [\(device.transport.label)]"
        if hal.isRunning(device.id) {
            line += device.transport == .bluetooth ? "  <- IN USE: expect hands-free (low) quality" : "  <- in use"
        }
        print(line)
    }

    // Which apps have an input stream open, and on which device. Explains the case the guard
    // cannot fix: an app that picked the Bluetooth mic itself instead of following the default.
    print("\nProcesses capturing audio right now:")
    var processList = address(kAudioHardwarePropertyProcessObjectList)
    guard AudioObjectHasProperty(systemObject, &processList) else {
        print("   not available on this macOS version")
        return
    }
    let captures = hal.captures()
    if captures.isEmpty { print("   none") }
    for capture in captures {
        let inputs = capture.devices.map { id in devices.first { $0.id == id }?.name ?? "private device \(id)" }
        print("   \(capture.bundleID) (pid \(capture.pid)) <- \(inputs.joined(separator: ", "))")
    }
}
