import CoreGraphics

/// The apply pipeline — ARCHITECTURE.md §2.1. Owns nothing about how
/// to enumerate displays or touch gamma/overlay; this just wires
/// "something changed" to "render, diff, apply."
///
/// Mojave port: upstream subscribed to Combine publishers. AppState now
/// notifies observers synchronously after each mutation is stored, so
/// reapply() can read current values directly — no run-loop deferral.
/// A single user action that sets several fields (apply(preset:)) may
/// trigger this more than once; Applier's diff makes every call after
/// the first a no-op once state has settled. PWM-Safe sync is gone
/// with the rest of that subsystem (see MOJAVE.md).
@MainActor
final class DisplayCoordinator {
    private let appState: AppState
    private let displayManager: DisplayProviding
    private let gammaController: GammaApplying
    private let overlayDimmer: OverlayDimming

    private var lastApplied: [DisplayCommand] = []
    private var observerToken: Int?

    init(
        appState: AppState,
        displayManager: DisplayProviding,
        gammaController: GammaApplying,
        overlayDimmer: OverlayDimming
    ) {
        self.appState = appState
        self.displayManager = displayManager
        self.gammaController = gammaController
        self.overlayDimmer = overlayDimmer

        observerToken = appState.addObserver { [weak self] _ in
            self?.reapply()
        }
        displayManager.onDisplaysChanged = { [weak self] in
            self?.reapply(displaysChanged: true)
        }

        // Apply once for whatever state was already loaded at launch.
        reapply()
    }

    private func reapply(displaysChanged: Bool = false) {
        let displays = displayManager.displays
        let currentUUIDs = Set(displays.map(\.uuid))
        if displaysChanged {
            // Wake/resolution changes can reset gamma without changing
            // UUIDs or requested values. Restore before any new
            // baseline is read, then invalidate the achieved commands
            // and overlay backing stores.
            gammaController.restoreAll()
            lastApplied = []
            overlayDimmer.handleDisplaysChanged()
        }
        gammaController.evictBaselines(keepingOnly: currentUUIDs)

        let uuidByID = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0.uuid) })
        let commands = Renderer.render(appState.renderState, displays: displays)
        let diff = Applier.diff(previous: lastApplied, current: commands)

        // Restore BEFORE apply, not after: CGDisplayRestoreColorSyncSettings
        // is global, so restoring after an apply would wipe it.
        if !diff.toRestore.isEmpty {
            gammaController.restoreAll()
        }

        // Record what we actually achieved, not what we attempted, so a
        // failed apply is retried on the next change instead of being
        // diffed away as "unchanged" forever.
        let previousByID = Dictionary(uniqueKeysWithValues: lastApplied.map { ($0.displayID, $0) })
        var nextApplied: [DisplayCommand] = []
        for command in commands {
            let isBeingApplied = diff.toApply.contains { $0.displayID == command.displayID }
            guard isBeingApplied else {
                nextApplied.append(command)
                continue
            }
            guard let uuid = uuidByID[command.displayID] else {
                Log.display.error("display \(command.displayID) in render output has no known UUID; skipping apply")
                if let previous = previousByID[command.displayID] { nextApplied.append(previous) }
                continue
            }
            let succeeded = gammaController.apply(command, uuid: uuid)
            if succeeded {
                nextApplied.append(command)
            } else if let previous = previousByID[command.displayID] {
                nextApplied.append(previous)
            }
        }
        lastApplied = nextApplied

        overlayDimmer.sync(commands: commands, displays: displays)
    }

    /// The "Restore colours" safety valve, independent of isOn. Turns
    /// the filter off and forces an immediate restore rather than
    /// waiting for the normal pipeline. lastApplied is updated
    /// synchronously so a same-values turn-on right after cannot be
    /// diffed away as unchanged while the screen stays restored.
    func restoreColours() {
        appState.isOn = false
        gammaController.restoreAll()
        overlayDimmer.removeAll()
        lastApplied = lastApplied.map { command in
            var restored = command
            restored.gamma = nil
            return restored
        }
    }
}
