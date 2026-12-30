import AppKit

/// Mojave port: AppKit replacement for upstream's SwiftUI PopoverView.
/// Same controls in the same order: ON/OFF, warmth slider, brightness
/// slider, Day/Evening/Night presets, Settings. Plain frame layout —
/// the popover is a fixed size, so Auto Layout would buy nothing here.
@MainActor
final class PopoverViewController: NSViewController {
    private let appState: AppState
    private let openSettings: () -> Void

    private let onOffButton = NSButton()
    private let warmthValueLabel = NSTextField(labelWithString: "")
    private let warmthSlider = NSSlider()
    private let brightnessValueLabel = NSTextField(labelWithString: "")
    private let brightnessSlider = NSSlider()
    private let presetControl: NSSegmentedControl
    private var observerToken: Int?

    init(appState: AppState, openSettings: @escaping () -> Void) {
        self.appState = appState
        self.openSettings = openSettings
        self.presetControl = NSSegmentedControl(
            labels: PresetID.allCases.map { NSLocalizedString($0.titleKey, comment: "") },
            trackingMode: .selectOne,
            target: nil,
            action: nil
        )
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        let width: CGFloat = 280
        let margin: CGFloat = 16
        let contentWidth = width - margin * 2
        var y: CGFloat = 0
        let view = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 10))

        func place(_ control: NSView, height: CGFloat, spacingAfter: CGFloat = 10) {
            control.frame = NSRect(x: margin, y: y, width: contentWidth, height: height)
            view.addSubview(control)
            y += height + spacingAfter
        }
        func labelRow(_ titleKey: String, valueLabel: NSTextField) -> NSView {
            let row = NSView()
            let title = NSTextField(labelWithString: NSLocalizedString(titleKey, comment: ""))
            title.frame = NSRect(x: 0, y: 0, width: contentWidth - 70, height: 17)
            valueLabel.frame = NSRect(x: contentWidth - 70, y: 0, width: 70, height: 17)
            valueLabel.alignment = .right
            row.addSubview(title)
            row.addSubview(valueLabel)
            return row
        }

        // Bottom-up layout (AppKit origin is bottom-left): Settings and
        // Quit at the bottom, ON/OFF at the top.
        let quitButton = NSButton(title: NSLocalizedString("menu.quit", comment: ""),
                                  target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quitButton.bezelStyle = .rounded
        place(quitButton, height: 28)

        let settingsButton = NSButton(title: NSLocalizedString("menu.settings", comment: ""),
                                      target: self, action: #selector(settingsClicked))
        settingsButton.bezelStyle = .rounded
        place(settingsButton, height: 28, spacingAfter: 16)

        presetControl.target = self
        presetControl.action = #selector(presetChanged)
        presetControl.segmentStyle = .rounded
        place(presetControl, height: 26, spacingAfter: 16)

        brightnessSlider.minValue = Config.minBrightness
        brightnessSlider.maxValue = Config.maxBrightness
        brightnessSlider.isContinuous = true
        brightnessSlider.target = self
        brightnessSlider.action = #selector(brightnessChanged)
        place(brightnessSlider, height: 24, spacingAfter: 2)
        place(labelRow("main.brightness", valueLabel: brightnessValueLabel), height: 17, spacingAfter: 12)

        warmthSlider.minValue = Config.minWarmthK
        warmthSlider.maxValue = Config.maxWarmthK
        warmthSlider.isContinuous = true
        warmthSlider.target = self
        warmthSlider.action = #selector(warmthChanged)
        place(warmthSlider, height: 24, spacingAfter: 2)
        place(labelRow("main.warmth", valueLabel: warmthValueLabel), height: 17, spacingAfter: 16)

        onOffButton.bezelStyle = .rounded
        onOffButton.target = self
        onOffButton.action = #selector(onOffClicked)
        place(onOffButton, height: 34, spacingAfter: 0)

        view.frame.size.height = y + margin
        self.view = view
        preferredContentSize = view.frame.size
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        refresh()
        if observerToken == nil {
            observerToken = appState.addObserver { [weak self] _ in self?.refresh() }
        }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        if let observerToken { appState.removeObserver(observerToken) }
        self.observerToken = nil
    }

    private func refresh() {
        onOffButton.title = NSLocalizedString(appState.isOn ? "main.on" : "main.off", comment: "")
        // Do not fight the user's drag: only move a slider that is not
        // currently being dragged.
        if NSApp.currentEvent?.type != .leftMouseDragged {
            warmthSlider.doubleValue = appState.warmthK
            brightnessSlider.doubleValue = appState.brightness
        }
        warmthValueLabel.stringValue = ValueFormatting.warmth(appState.warmthK, locale: .current)
        brightnessValueLabel.stringValue = ValueFormatting.brightness(appState.brightness)
        if let active = appState.activePreset,
           let index = PresetID.allCases.firstIndex(of: active) {
            presetControl.selectedSegment = index
        } else {
            for segment in 0..<presetControl.segmentCount {
                presetControl.setSelected(false, forSegment: segment)
            }
        }
    }

    @objc private func onOffClicked() {
        appState.isOn.toggle()
    }

    @objc private func warmthChanged() {
        // Round to the slider's 100K step, matching upstream.
        appState.warmthK = (warmthSlider.doubleValue / 100).rounded() * 100
    }

    @objc private func brightnessChanged() {
        appState.brightness = brightnessSlider.doubleValue
    }

    @objc private func presetChanged() {
        let index = presetControl.selectedSegment
        guard PresetID.allCases.indices.contains(index) else { return }
        appState.apply(preset: PresetID.allCases[index])
        appState.isOn = true
    }

    @objc private func settingsClicked() {
        openSettings()
    }
}
