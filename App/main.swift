import AppKit
import os

let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "btmicguard", category: "guard")
logSink = { logger.notice("\($0, privacy: .public)") }

// Otherwise macOS may slow down an app without windows (App Nap), and the guard would react late.
let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                     reason: "Watching the audio input")

let delegate = AppDelegate()  // NSApplication keeps only a weak reference to it
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
