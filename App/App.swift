import AppKit
import Combine
import CoreAudio
import ServiceManagement
import SwiftUI

// The menu-bar app: one icon and one panel over the same guard that the command line uses.

final class Model: ObservableObject {
    @Published var inputs: [Device] = []
    @Published var inputID: UInt32 = 0
    @Published var paused = false
    @Published var text = PanelText(symbol: "", title: "", detail: "")
    @Published var opensAtLogin = false
    @Published var problem: String?
    private let options: Options
    private var listenedMics: Set<UInt32> = []

    init(options: Options = Options(command: "run", dryRun: dryRunForced)) { self.options = options }

    func start() {
        onChange = { [weak self] in self?.refresh() }
        startWatching(options)
        refresh()
    }

    func refresh() {
        inputs = hal.devices().filter(\.hasInput)
        inputID = hal.defaultInput()
        paused = isPaused
        let headsets = Set(inputs.filter { $0.transport == .bluetooth }.map(\.id))
        // Quality drops when an app opens one of these mics, which is not a device or default change.
        for id in headsets.subtracting(listenedMics) {
            listen(id, kAudioDevicePropertyDeviceIsRunningSomewhere) { [weak self] in self?.refresh() }
        }
        listenedMics = headsets

        var headsetApp: String?
        if headsets.contains(where: hal.isRunning) {
            let capture = hal.captures().first { !headsets.isDisjoint(with: $0.devices) }
            headsetApp = capture.map {
                NSRunningApplication(processIdentifier: $0.pid)?.localizedName ?? "Una app (\($0.bundleID))"
            } ?? "Una app"
        }
        let lidClosed = hal.lidClosed()
        text = panelText(input: inputs.first { $0.id == inputID },
                         decision: decide(devices: inputs, defaultInputID: inputID, lidClosed: lidClosed,
                                          lastUsed: savedUID(lastMicFile), paused: paused),
                         paused: paused, headsetApp: headsetApp, gaveUp: backoff.isBlocked(Date()),
                         lidClosed: lidClosed, watching: isWatching)
    }

    func protect(_ on: Bool) {
        try? setPaused(!on)
        report(!on || enforce(options, trigger: "resume"))
    }

    func use(_ id: UInt32) {
        guard let device = inputs.first(where: { $0.id == id }) else { return }
        report(choose(device, options))
    }

    private func report(_ switched: Bool) {
        problem = switched ? nil : "macOS no dejó cambiar el micrófono."
        refresh()
    }

    func openAtLogin(_ on: Bool) {
        problem = nil
        do {
            try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            problem = "macOS no lo permitió: \(error.localizedDescription)"
        }
        if on, SMAppService.mainApp.status == .requiresApproval {
            problem = "Falta permitirla en Configuración del Sistema > General > Elementos de inicio."
            SMAppService.openSystemSettingsLoginItems()
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct Panel: View {
    @ObservedObject var model: Model
    /// A login item that points to the disk image, or to the random folder where macOS runs a
    /// quarantined app, would be broken at the next login.
    var isInstalled = !["/Volumes/", "/AppTranslocation/"].contains { Bundle.main.bundlePath.contains($0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: model.text.symbol)
                    .font(.system(size: 28))
                    .foregroundStyle(model.text.isWarning ? .orange : model.paused ? .secondary : Color.green)
                    .frame(width: 34)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.text.title).font(.headline)
                    Text(model.text.detail).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            row("Proteger el sonido") {
                Toggle("Proteger el sonido", isOn: Binding(get: { !model.paused }, set: model.protect))
            }
            row("Micrófono") {
                Picker("Micrófono", selection: Binding(get: { model.inputID }, set: model.use)) {
                    names(model.inputs.filter { $0.transport != .bluetooth })
                    if model.inputs.contains(where: { $0.transport == .bluetooth }) {
                        Section("Bajan la calidad del sonido") {
                            names(model.inputs.filter { $0.transport == .bluetooth })
                        }
                    }
                }
                .frame(maxWidth: 210)
            }
            row("Abrir al iniciar sesión") {
                Toggle("Abrir al iniciar sesión", isOn: Binding(get: { model.opensAtLogin }, set: model.openAtLogin))
                    .disabled(!isInstalled)
            }
            if !isInstalled {
                Text("Para abrirla al iniciar sesión, primero arrástrala a Aplicaciones.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let problem = model.problem {
                Text(problem).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Text("BT Mic Guard").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Salir") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                    .help("Al salir, deja de proteger el sonido.")
            }
        }
        .toggleStyle(.switch)
        .labelsHidden()
        .padding(16)
        .frame(width: 330)
    }

    private func names(_ devices: [Device]) -> some View {
        ForEach(devices, id: \.id) { Text($0.name).tag($0.id) }
    }

    private func row(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(label).accessibilityHidden(true)  // the control already carries the same label
            Spacer()
            control()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Model()
    private let popover = NSPopover()
    private lazy var window: NSWindow = {
        let panel = NSHostingController(rootView: Panel(model: model))
        let window = NSWindow(contentViewController: panel)
        window.title = "BT Mic Guard"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setContentSize(panel.view.fittingSize)
        window.center()
        return window
    }()
    private var item: NSStatusItem?
    private var modelChanges: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panel = NSHostingController(rootView: Panel(model: model))
        panel.sizingOptions = .preferredContentSize
        popover.contentViewController = panel
        popover.behavior = .transient

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item?.button?.target = self
        item?.button?.action = #selector(togglePanel)
        modelChanges = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.updateIcon() }
        model.start()

        if !FileManager.default.fileExists(atPath: welcomedFile.path) {  // the first time, show where it lives
            save("yes", to: welcomedFile)
            showPanel()
        }
    }

    /// Opening the app again from Finder or Spotlight shows the panel, even if the icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel()
        return false
    }

    private func updateIcon() {
        let symbol = model.text.isWarning ? model.text.symbol : "headphones"
        item?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "BT Mic Guard: \(model.text.title)")
        item?.button?.appearsDisabled = model.paused
    }

    @objc private func togglePanel() {
        if popover.isShown { popover.performClose(nil) } else { showPanel() }
    }

    /// False until macOS places the icon, a moment after launch, and while it is hidden.
    private var iconIsPlaced: Bool {
        guard let window = item?.button?.window, let screen = window.screen else { return false }
        return window.frame.maxY >= screen.frame.maxY
    }

    /// Under the icon or, if it does not show up within a second, in a normal window.
    private func showPanel(attempts: Int = 5) {
        guard iconIsPlaced || attempts == 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.showPanel(attempts: attempts - 1) }
            return
        }
        model.problem = nil
        model.opensAtLogin = SMAppService.mainApp.status == .enabled
        model.refresh()
        if iconIsPlaced, let button = item?.button {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown { window.makeKeyAndOrderFront(nil) }
    }
}
