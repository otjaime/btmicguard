import Foundation

// Pure decision logic. Nothing here touches CoreAudio, so it is tested without real devices.

enum Transport: Equatable {
    case builtIn, bluetooth
    case other(String)  // CoreAudio four-char transport code, e.g. "usb", "virt"

    var label: String {
        switch self {
        case .builtIn: return "built-in"
        case .bluetooth: return "bluetooth"
        case .other(let code): return code
        }
    }
}

struct Device: Equatable {
    let id: UInt32
    let uid: String
    let name: String
    let transport: Transport
    let hasInput: Bool

    /// Worth going back to on its own. Virtual devices, AirPlay and an iPhone's microphone can be
    /// silent or gone by then, so the guard only uses those through --prefer.
    var isPhysicalMic: Bool {
        guard hasInput else { return false }
        switch transport {
        case .builtIn: return true
        case .bluetooth: return false
        case .other(let code): return ["usb", "thun", "pci", "1394", "hdmi", "dprt", "eavb"].contains(code)
        }
    }
}

enum Decision: Equatable {
    case keep(String)  // why nothing changes
    case switchTo(Device)
}

/// Decides what the default input should be. It only ever moves *away* from a Bluetooth mic, to the
/// first one connected of: the `prefer` names, the last mic in use (`lastUsed`, a UID), the built-in.
func decide(devices: [Device], defaultInputID: UInt32, lidClosed: Bool,
            prefer: [String] = [], lastUsed: String? = nil, paused: Bool = false) -> Decision {
    if paused { return .keep("guard is paused") }
    guard let current = devices.first(where: { $0.id == defaultInputID }) else {
        return .keep("no default input device")
    }
    guard current.transport == .bluetooth else { return .keep("default input is not Bluetooth") }

    // A MacBook's built-in mic is hardware-disconnected while the lid is closed: picking it would
    // silently mute the user, which is worse than hands-free quality.
    // ponytail: every built-in input counts as the lid mic, so a wired headset on the jack is
    // skipped too while the lid is closed. Tell them apart by UID if that ever bites someone.
    let usable = devices.filter {
        $0.hasInput && $0.transport != .bluetooth && !(lidClosed && $0.transport == .builtIn)
    }
    for pattern in prefer {
        if let match = usable.first(where: { $0.name.localizedCaseInsensitiveContains(pattern) }) {
            return .switchTo(match)
        }
    }
    if let last = usable.first(where: { $0.uid == lastUsed }) { return .switchTo(last) }
    if let builtIn = usable.first(where: { $0.transport == .builtIn }) { return .switchTo(builtIn) }
    return .keep(lidClosed ? "lid is closed and no preferred or recent input is connected"
                           : "no preferred, recent or built-in input is connected")
}

/// Circuit breaker: if something keeps re-selecting the Bluetooth mic, stop fighting it for a
/// while instead of flapping the audio route back and forth.
struct Backoff {
    var maxSwitches = 5
    var window: TimeInterval = 10
    var pause: TimeInterval = 60
    private var recent: [Date] = []
    private var blockedUntil = Date.distantPast

    func isBlocked(_ now: Date) -> Bool { now < blockedUntil }

    /// True if a switch may happen now (and counts it).
    mutating func allow(_ now: Date) -> Bool {
        if isBlocked(now) { return false }
        recent = recent.filter { now.timeIntervalSince($0) < window }
        if recent.count >= maxSwitches {
            blockedUntil = now.addingTimeInterval(pause)
            recent = []
            return false
        }
        recent.append(now)
        return true
    }
}

/// What the app's panel says. Pure, so that every case is tested without a screen.
struct PanelText: Equatable {
    let symbol: String  // SF Symbol
    let title: String
    let detail: String
    var isWarning: Bool { symbol == "exclamationmark.triangle.fill" }

    static func warning(_ title: String, _ detail: String) -> PanelText {
        PanelText(symbol: "exclamationmark.triangle.fill", title: title, detail: detail)
    }
}

/// `headsetApp` is the app using a Bluetooth mic right now, `gaveUp` whether the back-off is on, and
/// `watching` whether CoreAudio accepted the listeners.
func panelText(input: Device?, decision: Decision = .keep(""), paused: Bool = false, headsetApp: String? = nil,
               gaveUp: Bool = false, lidClosed: Bool = false, watching: Bool = true) -> PanelText {
    let onHeadset = input?.transport == .bluetooth
    if paused {
        return PanelText(symbol: "pause.circle.fill", title: "Protección en pausa", detail: onHeadset
            ? "macOS usa el micrófono de «\(input?.name ?? "")». Mientras una app lo use, todo se oirá peor."
            : "Si conectas tus audífonos, macOS puede usar su micrófono y bajar la calidad.")
    }
    if !watching {
        return .warning("No puedo vigilar el audio", "macOS no responde. Volveré a intentarlo en unos segundos.")
    }
    if let headsetApp {
        return .warning("\(headsetApp) usa el micrófono de tus audífonos",
                        "Por eso se oye peor. Elige otro micrófono en esa app o reinicia la grabación.")
    }
    if onHeadset, case .switchTo = decision {
        return .warning("El micrófono sigue en tus audífonos", gaveUp
            ? "Otra app insiste en usarlo. Volveré a intentarlo en un minuto."
            : "macOS no dejó cambiarlo. Prueba a elegir otro aquí abajo.")
    }
    if onHeadset {
        return .warning("No hay otro micrófono disponible", lidClosed
            ? "Con la tapa cerrada, el del Mac no funciona. Ábrela o conecta otro."
            : "Conecta uno para que tus audífonos mantengan su calidad.")
    }
    return PanelText(symbol: "checkmark.shield.fill", title: "Protección activa",
                     detail: input.map { "macOS usa «\($0.name)» en lugar del de tus audífonos." }
                         ?? "No hay ningún micrófono conectado.")
}

struct Options: Equatable {
    var command = "help"
    var dryRun = false
    var prefer: [String] = []
}

struct UsageError: Error, Equatable { let message: String }

let commands = ["status", "once", "run", "pause", "resume", "restore", "help"]

func parseArgs(_ args: [String]) throws -> Options {
    var options = Options()
    var rest = args[...]
    while let arg = rest.popFirst() {
        switch arg {
        case "--dry-run": options.dryRun = true
        case "--prefer":
            guard let name = rest.popFirst(), !name.isEmpty, !name.hasPrefix("--") else {
                throw UsageError(message: "--prefer needs a device name")
            }
            options.prefer.append(name)
        case "-h", "--help": options.command = "help"
        case _ where commands.contains(arg): options.command = arg
        default: throw UsageError(message: "unknown argument: \(arg)")
        }
    }
    return options
}
