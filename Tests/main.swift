import CoreAudio
import Foundation

// Run with `make test`. No test framework, so the Command Line Tools are enough.
// Nothing here changes the audio setup: BTMICGUARD_DRY_RUN disables the only function that writes
// to CoreAudio, and every scenario that switches the input runs against a simulated HAL.

guard dryRunForced, environment["BTMICGUARD_STATE_DIR"] != nil else {
    print("Refusing to run without BTMICGUARD_DRY_RUN and BTMICGUARD_STATE_DIR: use `make test`.")
    exit(2)
}

var failures = 0
func check(_ name: String, _ condition: Bool) {
    print("\(condition ? "ok  " : "FAIL") \(name)")
    if !condition { failures += 1 }
}
func skip(_ name: String) { print("skip \(name)") }

// MARK: - Policy

func device(_ id: UInt32, _ name: String, _ transport: Transport, input: Bool = true) -> Device {
    Device(id: id, uid: "uid-\(id)", name: name, transport: transport, hasInput: input)
}
// The device list a real MacBook Pro reported with a WF-1000XM6 connected (names and transports).
let headsetMic = device(1, "WF-1000XM6", .bluetooth)
let headsetOut = device(2, "WF-1000XM6", .bluetooth, input: false)
let blackHole = device(3, "BlackHole 2ch", .other("virt"))
let macMic = device(4, "Micrófono de MacBook Pro", .builtIn)
let macSpeakers = device(5, "Bocinas de MacBook Pro", .builtIn, input: false)
let laptop = [headsetMic, headsetOut, blackHole, macMic, macSpeakers]
let usbMic = device(6, "Yeti Nano", .other("usb"))
let usbSpeaker = device(7, "Yeti Speaker", .other("usb"), input: false)

func keeps(_ decision: Decision) -> Bool {
    if case .keep = decision { return true } else { return false }
}
func onHeadset(_ devices: [Device], lidClosed: Bool = false, prefer: [String] = [],
               lastUsed: Device? = nil) -> Decision {
    decide(devices: devices, defaultInputID: headsetMic.id, lidClosed: lidClosed, prefer: prefer,
           lastUsed: lastUsed?.uid)
}

check("Bluetooth mic is default -> built-in mic", onHeadset(laptop) == .switchTo(macMic))
check("built-in mic is default -> untouched",
      keeps(decide(devices: laptop, defaultInputID: macMic.id, lidClosed: false)))
check("a USB mic the user chose -> untouched, even with --prefer",
      keeps(decide(devices: laptop + [usbMic], defaultInputID: usbMic.id, lidClosed: false, prefer: ["MacBook"])))
check("paused -> untouched",
      keeps(decide(devices: laptop, defaultInputID: headsetMic.id, lidClosed: false, paused: true)))
check("no default input -> untouched", keeps(decide(devices: laptop, defaultInputID: 0, lidClosed: false)))
check("--prefer wins when connected", onHeadset(laptop + [usbMic], prefer: ["yeti"]) == .switchTo(usbMic))
check("--prefer falls back to built-in when absent", onHeadset(laptop, prefer: ["yeti"]) == .switchTo(macMic))
check("--prefer order is respected",
      onHeadset(laptop + [usbMic], prefer: ["absent", "BlackHole", "Yeti"]) == .switchTo(blackHole))
check("--prefer never picks a Bluetooth mic", onHeadset(laptop, prefer: ["WF-1000"]) == .switchTo(macMic))
check("--prefer never picks an output-only device",
      onHeadset(laptop + [usbSpeaker], prefer: ["Yeti"]) == .switchTo(macMic))
check("virtual devices are never picked on their own", keeps(onHeadset([headsetMic, headsetOut, blackHole])))
check("lid closed -> does not pick the muted built-in mic", keeps(onHeadset(laptop, lidClosed: true)))
check("lid closed + preferred USB mic -> USB mic",
      onHeadset(laptop + [usbMic], lidClosed: true, prefer: ["Yeti"]) == .switchTo(usbMic))
check("a USB mic was in use -> back to it, not to the built-in mic",
      onHeadset(laptop + [usbMic], lastUsed: usbMic) == .switchTo(usbMic))
check("...unless it was unplugged", onHeadset(laptop, lastUsed: usbMic) == .switchTo(macMic))
check("...or --prefer says otherwise",
      onHeadset(laptop + [usbMic], prefer: ["MacBook"], lastUsed: usbMic) == .switchTo(macMic))
check("lid closed + a USB mic was in use -> USB mic",
      onHeadset(laptop + [usbMic], lidClosed: true, lastUsed: usbMic) == .switchTo(usbMic))
check("lid closed + the built-in mic was in use -> untouched",
      keeps(onHeadset(laptop, lidClosed: true, lastUsed: macMic)))
check("only physical microphones are worth going back to",
      [macMic, usbMic].allSatisfy(\.isPhysicalMic)
          && ![headsetMic, blackHole, macSpeakers, usbSpeaker, device(8, "iPhone", .other("ccwl"))]
              .contains(where: \.isPhysicalMic))

// MARK: - Back-off

let start = Date(timeIntervalSince1970: 0)
var burst = Backoff()
check("back-off allows 5 quick switches", (0..<5).allSatisfy { burst.allow(start + Double($0)) })
check("back-off trips on the 6th", !burst.allow(start + 5))
check("back-off holds for its whole pause", !burst.allow(start + 64))
check("back-off recovers afterwards", burst.allow(start + 65))
var slow = Backoff()
check("occasional switches never trip it", (0..<50).allSatisfy { slow.allow(start + Double($0) * 3) })

// MARK: - What the app says

func says(_ title: String, _ text: PanelText, warning: Bool = true) -> Bool {
    text.title == title && text.isWarning == warning
}
check("panel: protected, and it names the mic in use",
      says("Protección activa", panelText(input: macMic), warning: false) && panelText(input: macMic).detail.contains(macMic.name))
check("panel: paused by the user is not a warning",
      says("Protección en pausa", panelText(input: headsetMic, paused: true, headsetApp: "WhatsApp"), warning: false))
check("panel: an app on the headset's mic is named, even if the default input is fine",
      says("WhatsApp usa el micrófono de tus audífonos", panelText(input: macMic, headsetApp: "WhatsApp")))
check("panel: the headset has the only mic", says("No hay otro micrófono disponible", panelText(input: headsetMic)))
check("panel: with the lid closed it explains why",
      panelText(input: headsetMic, lidClosed: true).detail.contains("tapa cerrada"))
check("panel: the input stays on the headset although there is another mic",
      says("El micrófono sigue en tus audífonos", panelText(input: headsetMic, decision: .switchTo(macMic)))
          && panelText(input: headsetMic, decision: .switchTo(macMic), gaveUp: true).detail.contains("en un minuto"))
check("panel: never claims to protect while it cannot listen",
      says("No puedo vigilar el audio", panelText(input: macMic, watching: false)))

// MARK: - Arguments

func rejects(_ args: [String]) -> Bool { (try? parseArgs(args)) == nil }
check("no arguments -> help", (try? parseArgs([])) == Options())
check("flags parse in any position",
      (try? parseArgs(["--dry-run", "run", "--prefer", "A", "--prefer", "B b"]))
          == Options(command: "run", dryRun: true, prefer: ["A", "B b"]))
check("unknown command is rejected", rejects(["rum"]))
check("--prefer without a name is rejected", rejects(["run", "--prefer"]) && rejects(["--prefer", "--dry-run"]))

// MARK: - Real CoreAudio, read-only

func defaultOutput() -> AudioObjectID? {
    read(systemObject, kAudioHardwarePropertyDefaultOutputDevice, as: AudioObjectID.self)
}
func waitUntil(_ condition: () -> Bool) -> Bool {
    let deadline = Date() + 5
    while !condition() && Date() < deadline { RunLoop.main.run(until: Date() + 0.05) }
    return condition()
}

let inputBefore = readDefaultInput()
let outputBefore = defaultOutput()
let realDevices = readDevices()
var lines: [String] = []
logSink = { lines.append($0) }

if realDevices.isEmpty {
    skip("real CoreAudio checks: this machine has no audio devices")
} else {
    check("every real device has a name and a UID", realDevices.allSatisfy { !$0.name.isEmpty && !$0.uid.isEmpty })
    check("the default input is one of the real input devices",
          inputBefore == 0 || realDevices.contains { $0.id == inputBefore && $0.hasInput })
    var inputAddress = address(kAudioHardwarePropertyDefaultInputDevice)
    var settable: DarwinBoolean = false
    check("CoreAudio lets this process set the default input",
          AudioObjectIsPropertySettable(systemObject, &inputAddress, &settable) == noErr && settable.boolValue)
    // Passes the *current* input, so even if the block were broken this would change nothing.
    check("BTMICGUARD_DRY_RUN blocks the only write", writeDefaultInput(inputBefore) != noErr)

    if let mic = realDevices.first(where: { $0.transport == .bluetooth && $0.hasInput }) {
        let decision = decide(devices: realDevices, defaultInputID: mic.id, lidClosed: false)
        if case .switchTo(let target) = decision {
            check("real headset \"\(mic.name)\" would be replaced by \"\(target.name)\"", target.transport != .bluetooth)
        } else {
            skip("real headset connected, but this Mac has no built-in mic to use instead")
        }
    } else {
        skip("decision with a real headset: none is connected")
    }

    // A private, empty aggregate device exists only inside this process and carries no audio. It is
    // a harmless way to make CoreAudio deliver a genuine "devices changed" notification.
    var events = 0
    listen(systemObject, kAudioHardwarePropertyDevices) { events += 1 }
    startWatching(Options(command: "run", dryRun: true))
    startWatching(Options(command: "run", dryRun: true))  // again, as after the audio service restarts
    check("listeners register", isWatching)
    var aggregate = AudioObjectID(0)
    let created = AudioHardwareCreateAggregateDevice([
        kAudioAggregateDeviceNameKey: "btmicguard test",
        kAudioAggregateDeviceUIDKey: "btmicguard-test-\(UUID().uuidString)",
        kAudioAggregateDeviceIsPrivateKey: 1,
    ] as CFDictionary, &aggregate)
    if created == noErr {
        check("a real device change reaches the guard, once even if it had to listen again", waitUntil {
            events > 0 && lines.filter { $0.contains("devices changed") }.count == events
        })
        check("the test device is removed", AudioHardwareDestroyAggregateDevice(aggregate) == noErr)
    } else {
        skip("device-change notification: could not create the test device (OSStatus \(created))")
    }
}

// MARK: - Simulated headset: the whole guard cycle

var connected = laptop
var simulatedInput = macMic.id
var writes = 0
var writeResult = noErr
hal = HAL(devices: { connected }, defaultInput: { simulatedInput },
          setDefaultInput: { id in
              writes += 1
              if writeResult == noErr { simulatedInput = id }
              return writeResult
          },
          lidClosed: { false })
let options = Options(command: "run")
func headsetTakesOver() { simulatedInput = headsetMic.id }  // what macOS does when it connects
func reset() { backoff = Backoff(); writes = 0; lines = [] }

check("restore before any switch does nothing", !restore(options) && writes == 0 && !isPaused)

reset(); headsetTakesOver()
check("headset takes over -> guard moves the input back", enforce(options, trigger: "test") && simulatedInput == macMic.id)
check("...exactly once, and it logs it", writes == 1 && lines.last?.contains("switched input") == true)

reset(); headsetTakesOver()
_ = enforce(Options(command: "run", dryRun: true), trigger: "test")
check("--dry-run logs but does not write", writes == 0 && lines.last?.contains("[dry-run]") == true)

try setPaused(true)
reset(); _ = enforce(options, trigger: "test")
check("pause is obeyed", isPaused && writes == 0 && simulatedInput == headsetMic.id)
try setPaused(false)
_ = enforce(options, trigger: "test")
check("resume enforces again", !isPaused && simulatedInput == macMic.id)

reset()
check("restore puts the headset mic back and pauses", restore(options) && simulatedInput == headsetMic.id && isPaused)
_ = enforce(options, trigger: "default input changed")
check("...and a running guard does not undo it", simulatedInput == headsetMic.id)
try setPaused(false)

reset(); simulatedInput = macMic.id; connected = [blackHole, macMic, macSpeakers]
check("restore without the headset connected changes nothing", !restore(options) && writes == 0 && !isPaused)
connected = laptop

reset()
for _ in 0..<20 { headsetTakesOver(); _ = enforce(options, trigger: "test") }
check("if another app keeps re-selecting the headset, the guard stops fighting", writes == backoff.maxSwitches)
check("...and says so once", lines.filter { $0.contains("backing off") }.count == 1)

connected = laptop + [usbMic]; simulatedInput = usbMic.id
reset(); _ = enforce(options, trigger: "test")
simulatedInput = blackHole.id; _ = enforce(options, trigger: "test")  // some app's virtual device passes by
headsetTakesOver(); _ = enforce(options, trigger: "test")
check("the guard goes back to the USB mic that was in use", simulatedInput == usbMic.id)
connected = laptop; headsetTakesOver(); _ = enforce(options, trigger: "test")
check("...and to the built-in mic once it is unplugged", simulatedInput == macMic.id)
_ = enforce(options, trigger: "test")
connected = laptop + [usbMic]; simulatedInput = usbMic.id
_ = enforce(Options(command: "run", dryRun: true), trigger: "test")
check("--dry-run does not update the last microphone", savedUID(lastMicFile) == macMic.uid)
connected = laptop

reset(); headsetTakesOver(); writeResult = kAudioHardwareUnspecifiedError
check("a failed switch is reported", !enforce(options, trigger: "test") && lines.last?.contains("FAILED") == true)

// MARK: - The app's controls

var micInUse = false
hal.isRunning = { micInUse && $0 == headsetMic.id }
hal.captures = { [Capture(pid: -1, bundleID: "com.example.recorder", devices: micInUse ? [headsetMic.id] : [])] }
writeResult = noErr; connected = laptop; simulatedInput = macMic.id; try setPaused(false); reset()
let model = Model(options: options)
model.refresh()
check("the app lists the inputs, not the outputs", model.inputs == laptop.filter(\.hasInput) && model.inputID == macMic.id)
model.use(headsetMic.id)
_ = enforce(options, trigger: "default input changed")
check("picking the headset pauses the guard, so the choice stays", simulatedInput == headsetMic.id && model.paused)
model.use(macMic.id)
check("picking another mic protects again", simulatedInput == macMic.id && !model.paused && !isPaused)
model.protect(false); headsetTakesOver(); _ = enforce(options, trigger: "test")
check("switched off, it leaves the input alone", simulatedInput == headsetMic.id && model.paused)
model.protect(true)
check("switched on, it acts right away", simulatedInput == macMic.id && !model.paused && model.problem == nil)
micInUse = true; model.refresh()
check("an app using the headset's mic is reported", model.text.isWarning && model.text.title.contains("com.example.recorder"))
micInUse = false; model.refresh()
check("...until it stops", !model.text.isWarning)
connected = laptop + [usbMic]; model.refresh(); model.use(usbMic.id); headsetTakesOver(); _ = enforce(options, trigger: "test")
check("a mic picked in the app is the one it goes back to", simulatedInput == usbMic.id)
connected = laptop; headsetTakesOver(); writeResult = kAudioHardwareUnspecifiedError; model.protect(true)
check("a failed switch is shown, not hidden", model.problem != nil && model.text.isWarning)

// MARK: - Nothing real changed

check("the real default input and output are the same as before the tests",
      readDefaultInput() == inputBefore && defaultOutput() == outputBefore)
print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) FAILED.")
exit(failures == 0 ? 0 : 1)
