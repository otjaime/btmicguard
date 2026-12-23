import Foundation

// ponytail: flags only, no config file or menu-bar UI. Add a config file if the options grow.

setvbuf(stdout, nil, _IOLBF, 0)  // launchd sends stdout to a file: keep log lines timely

let usage = """
    btmicguard - keeps the macOS default input off Bluetooth microphones, so that Bluetooth
    headphones stay in their high-quality playback mode.

    Usage: btmicguard <command> [--dry-run] [--prefer <device name>]...

      status    Show devices, what is using a microphone, and what the guard would do. Read-only.
      once      Apply the policy once and exit.
      run       Apply the policy now and whenever audio devices change (Ctrl-C to stop).
      pause     Stop enforcing until `resume` (a running `run` obeys it too).
      resume    Enforce again, applying the policy now.
      restore   Pause, and set the input back to the device the guard last switched away from.

      --dry-run        Never change the audio input; only log what would happen.
                       BTMICGUARD_DRY_RUN=1 in the environment forces this for every command.
      --prefer <name>  Input to switch to, matched by part of its name; repeat to give an order.
                       Default: the last microphone in use that is not Bluetooth, or else the
                       Mac's built-in one (never while the lid is closed).
    """

do {
    var options = try parseArgs(Array(CommandLine.arguments.dropFirst()))
    options.dryRun = options.dryRun || dryRunForced
    switch options.command {
    case "status":
        printStatus(options)
    case "once":
        exit(enforce(options, trigger: "once") ? 0 : 1)
    case "run":
        guard startWatching(options) else { exit(1) }
        dispatchMain()
    case "pause":
        try setPaused(true)
        print("Guard paused. Run `btmicguard resume` to re-enable.")
    case "resume":
        try setPaused(false)
        exit(enforce(options, trigger: "resume") ? 0 : 1)
    case "restore":
        exit(restore(options) ? 0 : 1)
    default:
        print(usage)
    }
} catch let error as UsageError {
    FileHandle.standardError.write(Data("btmicguard: \(error.message)\n\n\(usage)\n".utf8))
    exit(64)
} catch {
    FileHandle.standardError.write(Data("btmicguard: \(error.localizedDescription)\n".utf8))
    exit(1)
}
