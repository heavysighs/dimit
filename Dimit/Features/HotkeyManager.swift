import AppKit
import Carbon

/// Global hotkeys, Mojave port: upstream used the KeyboardShortcuts
/// package (user-recordable shortcuts). This build registers fixed
/// Carbon hotkeys in-repo instead — no dependency, no Accessibility or
/// Input Monitoring permission (RegisterEventHotKey needs neither for
/// a plain key-combo listener), and nothing to record or persist.
/// The trade-off is documented in MOJAVE.md: combos are fixed.
///
///   Control-Option-Command-Z     toggle on/off (upstream's default)
///   Control-Option-Command-P     cycle presets
///   Control-Option-Command-Right warmer      Left  cooler
///   Control-Option-Command-Up    brighter    Down  dimmer
@MainActor
final class HotkeyManager {
    private let appState: AppState
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandler: EventHandlerRef?

    // Carbon virtual key codes.
    private enum KeyCode: UInt32 {
        case z = 6, p = 35, left = 123, right = 124, down = 125, up = 126
    }

    private enum Action: UInt32 {
        case toggle = 1, cycle, warmthUp, warmthDown, brightnessUp, brightnessDown
    }

    init(appState: AppState) {
        self.appState = appState
        sharedHotkeyManager = self
        installEventHandler()
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        register(.z, modifiers: modifiers, action: .toggle)
        register(.p, modifiers: modifiers, action: .cycle)
        register(.right, modifiers: modifiers, action: .warmthUp)
        register(.left, modifiers: modifiers, action: .warmthDown)
        register(.up, modifiers: modifiers, action: .brightnessUp)
        register(.down, modifiers: modifiers, action: .brightnessDown)
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr, let action = Action(rawValue: hotKeyID.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                // Carbon delivers hotkey events on the main run loop.
                MainActor.assumeIsolated {
                    sharedHotkeyManager?.perform(action)
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &eventHandler
        )
        if status != noErr {
            Log.app.error("InstallEventHandler for hotkeys failed: \(status)")
        }
    }

    private func register(_ key: KeyCode, modifiers: UInt32, action: Action) {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x444D_5431), id: action.rawValue) // "DMT1"
        let status = RegisterEventHotKey(key.rawValue, modifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        if status != noErr {
            // Most likely another app already owns the combo. The rest
            // of the hotkeys still work; log and carry on.
            Log.app.error("RegisterEventHotKey \(action.rawValue) failed: \(status)")
        }
        hotKeyRefs.append(ref)
    }

    private func perform(_ action: Action) {
        switch action {
        case .toggle:
            appState.isOn.toggle()
        case .cycle:
            appState.cycleToNextPreset()
        case .warmthUp:
            appState.adjustWarmth(by: Config.warmthHotkeyStepK)
        case .warmthDown:
            appState.adjustWarmth(by: -Config.warmthHotkeyStepK)
        case .brightnessUp:
            appState.adjustBrightness(by: Config.brightnessHotkeyStep)
        case .brightnessDown:
            appState.adjustBrightness(by: -Config.brightnessHotkeyStep)
        }
    }
}

// The Carbon callback is a C function and cannot capture context; it
// reaches the one manager through this weak reference. The app creates
// exactly one HotkeyManager for its whole lifetime. File-scope (not a
// static on the @MainActor class) so the nonisolated C callback can
// read it; perform() itself is only called inside assumeIsolated.
private weak var sharedHotkeyManager: HotkeyManager?
