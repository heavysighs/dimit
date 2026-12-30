import AppKit

/// Owns the status item, the left-click popover and the right-click
/// menu. Mojave port: same behaviour as upstream, minus the PWM-Safe
/// icon dot/toast and the Sparkle "Check for Updates" item (neither
/// subsystem is in this build — see MOJAVE.md).
@MainActor
final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let appState: AppState
    private let restoreColours: () -> Void
    private let openSettings: () -> Void
    private var observerToken: Int?

    init(
        appState: AppState,
        restoreColours: @escaping () -> Void,
        openSettings: @escaping () -> Void
    ) {
        self.appState = appState
        self.restoreColours = restoreColours
        self.openSettings = openSettings
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.popover = NSPopover()
        super.init()

        popover.behavior = .transient
        popover.contentViewController = PopoverViewController(
            appState: appState,
            openSettings: { [weak self] in
                self?.popover.performClose(nil)
                self?.openSettings()
            }
        )

        if let button = statusItem.button {
            button.image = iconImage()
            button.action = #selector(statusItemClicked)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        observerToken = appState.addObserver { [weak self] field in
            if field == .isOn { self?.updateIcon() }
        }
    }

    private func iconImage() -> NSImage {
        MenuBarIcon.image(
            isOn: appState.isOn,
            accessibilityDescription: NSLocalizedString(appState.isOn ? "main.on" : "main.off", comment: "")
        )
    }

    private func updateIcon() {
        statusItem.button?.image = iconImage()
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false

        for preset in PresetID.allCases {
            let item = NSMenuItem(
                title: NSLocalizedString(preset.titleKey, comment: ""),
                action: #selector(selectPreset(_:)),
                keyEquivalent: ""
            )
            item.representedObject = preset
            item.target = self
            item.state = (appState.activePreset == preset) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let toggleItem = NSMenuItem(
            title: NSLocalizedString(appState.isOn ? "main.on" : "main.off", comment: ""),
            action: #selector(toggleOnOff),
            keyEquivalent: ""
        )
        toggleItem.target = self
        toggleItem.state = appState.isOn ? .on : .off
        menu.addItem(toggleItem)

        let restoreItem = NSMenuItem(
            title: NSLocalizedString("menu.restore_colours", comment: ""),
            action: #selector(restoreColoursClicked),
            keyEquivalent: ""
        )
        restoreItem.target = self
        menu.addItem(restoreItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: NSLocalizedString("menu.settings", comment: ""),
            action: #selector(settingsClicked),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(
            title: NSLocalizedString("menu.quit", comment: ""),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        guard let button = statusItem.button else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
    }

    @objc private func selectPreset(_ sender: NSMenuItem) {
        guard let preset = sender.representedObject as? PresetID else { return }
        appState.apply(preset: preset)
        appState.isOn = true
    }

    @objc private func toggleOnOff() {
        appState.isOn.toggle()
    }

    @objc private func restoreColoursClicked() {
        restoreColours()
    }

    @objc private func settingsClicked() {
        openSettings()
    }
}
