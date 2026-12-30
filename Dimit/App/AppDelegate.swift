import AppKit

/// Mojave port: same wiring as upstream minus the subsystems that are
/// not in this build (PWM-Safe/DDC brightness backends, Sparkle
/// updates, onboarding). What remains is the chosen feature set:
/// gamma warmth + dimming with overlay below the floor, presets,
/// schedule, fixed Carbon hotkeys, menu-bar popover, settings,
/// launch at login.
private struct DisplayPipeline {
    let displayManager: DisplayManager
    let gammaController: GammaController
    let overlayDimmer: OverlayDimmer
    let displayCoordinator: DisplayCoordinator
    let menuBarController: MenuBarController
    let hotkeyManager: HotkeyManager
    let settingsWindowController: SettingsWindowController
    let scheduleCoordinator: ScheduleCoordinator
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let appState = AppState()
    private var pipeline: DisplayPipeline?

    func applicationDidFinishLaunching(_ notification: Notification) {
        SignalHandlers.install()

        // Before anything else: a previous crash may have left a stale
        // tint on screen, and DisplayCoordinator's first apply reads
        // the current gamma table as its restore baseline. Restoring
        // first keeps a leftover tint from being captured as neutral.
        let gammaController = GammaController()
        gammaController.restoreAll()

        NSApp.setActivationPolicy(.accessory)
        LaunchAtLogin.refreshPathIfEnabled()

        let displayManager = DisplayManager()
        let overlayDimmer = OverlayDimmer()
        let coordinator = DisplayCoordinator(
            appState: appState,
            displayManager: displayManager,
            gammaController: gammaController,
            overlayDimmer: overlayDimmer
        )
        let restoreColours: () -> Void = { [weak coordinator] in
            coordinator?.restoreColours()
        }
        let settingsWindowController = SettingsWindowController(
            appState: appState,
            restoreColours: restoreColours
        )
        let menuBarController = MenuBarController(
            appState: appState,
            restoreColours: restoreColours,
            openSettings: { [weak settingsWindowController] in
                settingsWindowController?.show()
            }
        )
        pipeline = DisplayPipeline(
            displayManager: displayManager,
            gammaController: gammaController,
            overlayDimmer: overlayDimmer,
            displayCoordinator: coordinator,
            menuBarController: menuBarController,
            hotkeyManager: HotkeyManager(appState: appState),
            settingsWindowController: settingsWindowController,
            scheduleCoordinator: ScheduleCoordinator(appState: appState)
        )

        Log.app.info("Dimit launched, version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Stop the schedule first so a queued tick cannot re-tint the
        // display after the restore below.
        pipeline?.scheduleCoordinator.stop()
        // Persistence is debounced 250 ms; flush synchronously.
        appState.flush()
        pipeline?.gammaController.restoreAll()
        pipeline?.overlayDimmer.removeAll()
    }
}
