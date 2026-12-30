import AppKit

/// Mojave port: AppKit replacement for upstream's SwiftUI Settings
/// window (SettingsView + four tabs). Three tabs here — General,
/// Schedule, Advanced. Upstream's Displays tab (DDC toggle, backend
/// diagnostics), language picker, update toggle and hotkey recorders
/// are not in this build; hotkeys are fixed Carbon combos listed as
/// text on the General tab. See MOJAVE.md.
@MainActor
final class SettingsWindowController: NSWindowController {
    private let appState: AppState
    private let restoreColours: () -> Void
    private let locationProvider = LocationProvider()

    private var launchAtLoginCheckbox: NSButton?
    private var launchAtLoginErrorLabel: NSTextField?
    private var presetSliders: [PresetID: (warmth: NSSlider, brightness: NSSlider,
                                            warmthValue: NSTextField, brightnessValue: NSTextField)] = [:]
    private var scheduleModePopup: NSPopUpButton?
    private var cityPopup: NSPopUpButton?
    private var locationStatusLabel: NSTextField?
    private var bedtimePicker: NSDatePicker?
    private var dayStartPicker: NSDatePicker?
    private var eveningStartPicker: NSDatePicker?
    private var rampStepper: NSStepper?
    private var rampValueLabel: NSTextField?
    private var observerToken: Int?

    init(appState: AppState, restoreColours: @escaping () -> Void) {
        self.appState = appState
        self.restoreColours = restoreColours
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 520),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = NSLocalizedString("settings.title", comment: "")
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildTabs()
        observerToken = appState.addObserver { [weak self] _ in
            if self?.window?.isVisible == true { self?.refresh() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Construction helpers

    private func stack(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        return stack
    }

    private func label(_ key: String, bold: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: NSLocalizedString(key, comment: ""))
        if bold { field.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize) }
        return field
    }

    private func wrappingLabel(_ key: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: NSLocalizedString(key, comment: ""))
        field.preferredMaxLayoutWidth = 400
        return field
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func fixedWidth(_ view: NSView, _ width: CGFloat) -> NSView {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: width).isActive = true
        return view
    }

    private func buildTabs() {
        let tabs = NSTabView()
        let general = NSTabViewItem(identifier: "general")
        general.label = NSLocalizedString("settings.tab.general", comment: "")
        general.view = generalTab()
        let schedule = NSTabViewItem(identifier: "schedule")
        schedule.label = NSLocalizedString("schedule.title", comment: "")
        schedule.view = scheduleTab()
        let advanced = NSTabViewItem(identifier: "advanced")
        advanced.label = NSLocalizedString("settings.tab.advanced", comment: "")
        advanced.view = advancedTab()
        tabs.addTabViewItem(general)
        tabs.addTabViewItem(schedule)
        tabs.addTabViewItem(advanced)
        window?.contentView = tabs
    }

    // MARK: - General tab

    private func generalTab() -> NSView {
        var views: [NSView] = []

        let checkbox = NSButton(
            checkboxWithTitle: NSLocalizedString("settings.launch_at_login", comment: ""),
            target: self, action: #selector(launchAtLoginChanged))
        launchAtLoginCheckbox = checkbox
        views.append(checkbox)

        let errorLabel = NSTextField(wrappingLabelWithString: "")
        errorLabel.textColor = .systemRed
        errorLabel.preferredMaxLayoutWidth = 400
        errorLabel.isHidden = true
        launchAtLoginErrorLabel = errorLabel
        views.append(errorLabel)

        views.append(label("settings.hotkeys", bold: true))
        views.append(NSTextField(labelWithString:
            "Control-Option-Command-Z — \(NSLocalizedString("hotkey.toggle", comment: ""))\n" +
            "Control-Option-Command-P — \(NSLocalizedString("hotkey.cycle_presets", comment: ""))\n" +
            "Control-Option-Command-Right / Left — \(NSLocalizedString("hotkey.warmth_up", comment: "")) / \(NSLocalizedString("hotkey.warmth_down", comment: ""))\n" +
            "Control-Option-Command-Up / Down — \(NSLocalizedString("hotkey.brightness_up", comment: "")) / \(NSLocalizedString("hotkey.brightness_down", comment: ""))"))

        views.append(label("settings.presets_title", bold: true))
        for preset in PresetID.allCases {
            let warmth = NSSlider()
            warmth.minValue = Config.minWarmthK
            warmth.maxValue = Config.maxWarmthK
            warmth.isContinuous = true
            warmth.target = self
            warmth.action = #selector(presetSliderChanged(_:))
            warmth.identifier = NSUserInterfaceItemIdentifier("warmth-\(preset.rawValue)")
            let brightness = NSSlider()
            brightness.minValue = Config.minBrightness
            brightness.maxValue = Config.maxBrightness
            brightness.isContinuous = true
            brightness.target = self
            brightness.action = #selector(presetSliderChanged(_:))
            brightness.identifier = NSUserInterfaceItemIdentifier("brightness-\(preset.rawValue)")
            let warmthValue = NSTextField(labelWithString: "")
            let brightnessValue = NSTextField(labelWithString: "")
            presetSliders[preset] = (warmth, brightness, warmthValue, brightnessValue)

            let reset = NSButton(title: NSLocalizedString("settings.preset_reset", comment: ""),
                                 target: self, action: #selector(resetPresetClicked(_:)))
            reset.bezelStyle = .rounded
            reset.identifier = NSUserInterfaceItemIdentifier(preset.rawValue)

            views.append(row([label(preset.titleKey, bold: true), reset]))
            views.append(row([fixedWidth(label("main.warmth"), 80),
                              fixedWidth(warmth, 220), warmthValue]))
            views.append(row([fixedWidth(label("main.brightness"), 80),
                              fixedWidth(brightness, 220), brightnessValue]))
        }
        let resetAll = NSButton(title: NSLocalizedString("settings.preset_reset_all", comment: ""),
                                target: self, action: #selector(resetAllPresetsClicked))
        resetAll.bezelStyle = .rounded
        views.append(resetAll)

        return stack(views)
    }

    // MARK: - Schedule tab

    private func scheduleTab() -> NSView {
        var views: [NSView] = []

        let modePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        modePopup.addItems(withTitles: [
            NSLocalizedString("schedule.manual", comment: ""),
            NSLocalizedString("schedule.sun", comment: ""),
            NSLocalizedString("schedule.fixed", comment: ""),
        ])
        modePopup.target = self
        modePopup.action = #selector(scheduleModeChanged)
        scheduleModePopup = modePopup
        views.append(row([fixedWidth(label("schedule.mode_title"), 120),
                          fixedWidth(modePopup, 220)]))
        views.append(wrappingLabel("schedule.manual_help"))

        let cityPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        cityPopup.addItem(withTitle: NSLocalizedString("schedule.city_choose", comment: ""))
        for city in CityList.all {
            cityPopup.addItem(withTitle: NSLocalizedString(city.titleKey, comment: ""))
        }
        cityPopup.target = self
        cityPopup.action = #selector(cityChanged)
        self.cityPopup = cityPopup
        views.append(row([fixedWidth(label("schedule.city"), 120),
                          fixedWidth(cityPopup, 220)]))

        let useLocation = NSButton(title: NSLocalizedString("schedule.use_location", comment: ""),
                                   target: self, action: #selector(useLocationClicked))
        useLocation.bezelStyle = .rounded
        views.append(useLocation)

        let status = NSTextField(wrappingLabelWithString: "")
        status.preferredMaxLayoutWidth = 400
        locationStatusLabel = status
        views.append(status)

        func timeRow(_ titleKey: String) -> NSDatePicker {
            let picker = NSDatePicker()
            picker.datePickerStyle = .textFieldAndStepper
            picker.datePickerElements = .hourMinute
            picker.target = self
            picker.action = #selector(scheduleTimeChanged)
            views.append(row([fixedWidth(label(titleKey), 180), picker]))
            return picker
        }
        dayStartPicker = timeRow("schedule.fixed_day_start")
        eveningStartPicker = timeRow("schedule.fixed_evening_start")
        bedtimePicker = timeRow("schedule.bedtime")

        let stepper = NSStepper()
        stepper.minValue = 0
        stepper.maxValue = 120
        stepper.increment = 5
        stepper.target = self
        stepper.action = #selector(rampChanged)
        rampStepper = stepper
        let rampValue = NSTextField(labelWithString: "")
        rampValueLabel = rampValue
        views.append(row([fixedWidth(label("schedule.transition"), 180), stepper, rampValue]))
        views.append(wrappingLabel("schedule.transition_help"))

        return stack(views)
    }

    // MARK: - Advanced tab

    private func advancedTab() -> NSView {
        let restore = NSButton(title: NSLocalizedString("menu.restore_colours", comment: ""),
                               target: self, action: #selector(restoreColoursClicked))
        restore.bezelStyle = .rounded
        return stack([restore])
    }

    // MARK: - Refresh from state

    private func refresh() {
        launchAtLoginCheckbox?.state = LaunchAtLogin.isEnabled ? .on : .off
        for preset in PresetID.allCases {
            guard let controls = presetSliders[preset] else { continue }
            let values = appState.values(for: preset)
            if NSApp.currentEvent?.type != .leftMouseDragged {
                controls.warmth.doubleValue = values.warmthK
                controls.brightness.doubleValue = values.brightness
            }
            controls.warmthValue.stringValue = ValueFormatting.warmth(values.warmthK, locale: .current)
            controls.brightnessValue.stringValue = ValueFormatting.brightness(values.brightness)
        }
        let config = appState.scheduleConfig
        scheduleModePopup?.selectItem(at: ScheduleMode.allCases.firstIndex(of: config.mode) ?? 0)
        if let cityID = config.selectedCityID,
           let index = CityList.all.firstIndex(where: { $0.id == cityID }) {
            cityPopup?.selectItem(at: index + 1)
        } else {
            cityPopup?.selectItem(at: 0)
        }
        locationStatusLabel?.stringValue = locationDescription(config)
        bedtimePicker?.dateValue = date(from: config.bedtime)
        dayStartPicker?.dateValue = date(from: config.fixedDayStart)
        eveningStartPicker?.dateValue = date(from: config.fixedEveningStart)
        rampStepper?.integerValue = config.rampMinutes
        rampValueLabel?.stringValue = String(
            format: NSLocalizedString("schedule.ramp_minutes_value", comment: ""),
            config.rampMinutes)
    }

    private func locationDescription(_ config: ScheduleConfig) -> String {
        guard let location = config.location else {
            return NSLocalizedString("schedule.location_none", comment: "")
        }
        if let cityID = config.selectedCityID, let city = CityList.city(id: cityID) {
            return String(format: NSLocalizedString("schedule.location_using_city", comment: ""),
                          NSLocalizedString(city.titleKey, comment: ""))
        }
        if let nearest = CityList.nearest(to: location) {
            return String(format: NSLocalizedString("schedule.location_using_city", comment: ""),
                          NSLocalizedString(nearest.titleKey, comment: ""))
        }
        return String(format: "%.3f, %.3f", location.latitude, location.longitude)
    }

    private func date(from time: TimeOfDay) -> Date {
        Calendar.current.date(bySettingHour: time.hour, minute: time.minute,
                              second: 0, of: Date()) ?? Date()
    }

    private func timeOfDay(from date: Date) -> TimeOfDay {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    private func updateSchedule(_ mutate: (inout ScheduleConfig) -> Void) {
        var config = appState.scheduleConfig
        mutate(&config)
        appState.scheduleConfig = config
    }

    // MARK: - Actions

    @objc private func launchAtLoginChanged() {
        let enabled = launchAtLoginCheckbox?.state == .on
        do {
            try LaunchAtLogin.setEnabled(enabled)
            launchAtLoginErrorLabel?.isHidden = true
        } catch {
            var message = String(format: NSLocalizedString("settings.launch_at_login_error", comment: ""),
                                 error.localizedDescription)
            if !LaunchAtLogin.isInApplicationsFolder {
                message += "\n" + NSLocalizedString("settings.launch_at_login_move_hint", comment: "")
            }
            launchAtLoginErrorLabel?.stringValue = message
            launchAtLoginErrorLabel?.isHidden = false
            launchAtLoginCheckbox?.state = LaunchAtLogin.isEnabled ? .on : .off
        }
    }

    @objc private func presetSliderChanged(_ sender: NSSlider) {
        guard let identifier = sender.identifier?.rawValue else { return }
        let parts = identifier.split(separator: "-")
        guard parts.count == 2, let preset = PresetID(rawValue: String(parts[1])),
              let controls = presetSliders[preset] else { return }
        appState.setPresetValues(
            PresetValues(warmthK: (controls.warmth.doubleValue / 100).rounded() * 100,
                         brightness: controls.brightness.doubleValue),
            for: preset)
    }

    @objc private func resetPresetClicked(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let preset = PresetID(rawValue: raw) else { return }
        appState.resetPreset(preset)
        refresh()
    }

    @objc private func resetAllPresetsClicked() {
        appState.resetAllPresets()
        refresh()
    }

    @objc private func scheduleModeChanged() {
        guard let index = scheduleModePopup?.indexOfSelectedItem,
              ScheduleMode.allCases.indices.contains(index) else { return }
        updateSchedule { $0.mode = ScheduleMode.allCases[index] }
    }

    @objc private func cityChanged() {
        guard let index = cityPopup?.indexOfSelectedItem else { return }
        if index == 0 {
            updateSchedule { $0.selectedCityID = nil }
        } else if CityList.all.indices.contains(index - 1) {
            let city = CityList.all[index - 1]
            updateSchedule {
                $0.selectedCityID = city.id
                $0.location = city.coordinate
            }
        }
        refresh()
    }

    @objc private func useLocationClicked() {
        locationProvider.requestOneTimeLocation { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let coordinate):
                self.updateSchedule {
                    $0.location = coordinate
                    $0.selectedCityID = nil
                }
            case .denied:
                self.locationStatusLabel?.stringValue =
                    NSLocalizedString("schedule.location_denied", comment: "")
                return
            case .failed:
                self.locationStatusLabel?.stringValue =
                    NSLocalizedString("schedule.location_failed", comment: "")
                return
            }
            self.refresh()
        }
    }

    @objc private func scheduleTimeChanged() {
        updateSchedule { config in
            if let picker = bedtimePicker { config.bedtime = timeOfDay(from: picker.dateValue) }
            if let picker = dayStartPicker { config.fixedDayStart = timeOfDay(from: picker.dateValue) }
            if let picker = eveningStartPicker { config.fixedEveningStart = timeOfDay(from: picker.dateValue) }
        }
    }

    @objc private func rampChanged() {
        guard let stepper = rampStepper else { return }
        updateSchedule { $0.rampMinutes = stepper.integerValue }
        refresh()
    }

    @objc private func restoreColoursClicked() {
        restoreColours()
    }
}
