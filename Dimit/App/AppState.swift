import Foundation

/// The single mutable source of truth — ARCHITECTURE.md §2 "AppState is
/// the only mutable source of truth. UI mutates it; a single apply()
/// pipeline reacts to it. No UI code calls a controller directly."
///
/// Mojave port: upstream used Combine's ObservableObject/@Published
/// (macOS 10.15+). This is the same shape with a plain observer list:
/// every mutation notifies observers synchronously, after the new value
/// is stored, with the field that changed. That ordering is actually
/// simpler than upstream's (Combine fired from willSet, forcing
/// subscribers to defer reads to the next run-loop turn).
@MainActor
final class AppState {
    enum Field {
        case isOn, warmth, brightness, scheduleConfig, other
    }

    var isOn: Bool { didSet { notify(.isOn) } }
    var warmthK: Double { didSet { clearPresetIfDrifted(); notify(.warmth) } }
    var brightness: Double { didSet { clearPresetIfDrifted(); notify(.brightness) } }
    /// Kept for persisted-JSON compatibility; PWM-Safe itself is not in
    /// the Mojave build (see MOJAVE.md).
    var pwmSafe: Bool { didSet { notify(.other) } }
    var activePreset: PresetID? { didSet { notify(.other) } }

    /// Only presets that differ from PresetID.defaultValues need an
    /// entry — read through values(for:), never this dictionary
    /// directly.
    private(set) var presetOverrides: [PresetID: PresetValues] = [:] {
        didSet { notify(.other) }
    }

    /// Kept for persisted-JSON compatibility. The Mojave build follows
    /// the system language (NSLocalizedString); there is no in-app
    /// language override.
    var locale: String? { didSet { notify(.other) } }

    /// Kept for persisted-JSON compatibility. The Mojave build has no
    /// updater and makes no network calls at all.
    var updateChecksEnabled: Bool { didSet { notify(.other) } }

    /// ScheduleCoordinator is the only thing that reads this to drive
    /// anything; AppState itself has no scheduling logic.
    var scheduleConfig: ScheduleConfig { didSet { notify(.scheduleConfig) } }

    /// Kept for persisted-JSON compatibility; DDC/CI is not in the
    /// Mojave build (see MOJAVE.md).
    var ddcEnabled: Bool { didSet { notify(.other) } }

    private let persistence: Persistence
    private var observers: [Int: (Field) -> Void] = [:]
    private var nextObserverToken = 0
    private var pendingSave: DispatchWorkItem?

    init(persistence: Persistence = .shared) {
        self.persistence = persistence
        let saved = persistence.load()
        self.isOn = saved.isOn
        self.warmthK = saved.warmthK
        self.brightness = saved.brightness
        self.pwmSafe = saved.pwmSafe
        self.activePreset = saved.activePreset.flatMap(PresetID.init(rawValue:))
        self.presetOverrides = Dictionary(
            uniqueKeysWithValues: saved.presetOverrides.compactMap { key, value in
                PresetID(rawValue: key).map { ($0, value) }
            }
        )
        self.locale = saved.locale
        self.updateChecksEnabled = saved.updateChecksEnabled
        self.scheduleConfig = saved.scheduleConfig
        self.ddcEnabled = saved.ddcEnabled
    }

    // MARK: - Observation (Combine replacement)

    @discardableResult
    func addObserver(_ handler: @escaping (Field) -> Void) -> Int {
        nextObserverToken += 1
        observers[nextObserverToken] = handler
        return nextObserverToken
    }

    func removeObserver(_ token: Int) {
        observers.removeValue(forKey: token)
    }

    private func notify(_ field: Field) {
        schedulePersist()
        // Copy first: a handler may add/remove observers while running.
        for handler in Array(observers.values) {
            handler(field)
        }
    }

    /// Debounced 250 ms persistence, same as upstream.
    private func schedulePersist() {
        pendingSave?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.persist() }
        pendingSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    /// Sets warmth, brightness and the active-preset marker together.
    /// Moving a slider afterwards clears activePreset so the preset
    /// picker stops highlighting a preset the user has drifted from.
    /// activePreset is assigned last and unconditionally, after the
    /// warmthK/brightness didSet chain has had its chance to clear it,
    /// so it always wins (same reasoning as upstream).
    func apply(preset: PresetID) {
        let effective = values(for: preset)
        warmthK = effective.warmthK
        brightness = effective.brightness
        activePreset = preset
    }

    private func clearPresetIfDrifted() {
        guard activePreset != nil else { return }
        activePreset = nil
    }

    // MARK: - Preset editing

    func values(for preset: PresetID) -> PresetValues {
        presetOverrides[preset] ?? preset.defaultValues
    }

    func setPresetValues(_ values: PresetValues, for preset: PresetID) {
        if values == preset.defaultValues {
            presetOverrides.removeValue(forKey: preset)
        } else {
            presetOverrides[preset] = values
        }
        if activePreset == preset {
            warmthK = values.warmthK
            brightness = values.brightness
            activePreset = preset
        }
    }

    func resetPreset(_ preset: PresetID) {
        setPresetValues(preset.defaultValues, for: preset)
    }

    func resetAllPresets() {
        for preset in PresetID.allCases { resetPreset(preset) }
    }

    // MARK: - Hotkey adjustments

    func cycleToNextPreset() {
        let all = PresetID.allCases
        guard let current = activePreset, let index = all.firstIndex(of: current) else {
            apply(preset: all[0])
            return
        }
        apply(preset: all[(index + 1) % all.count])
    }

    func adjustWarmth(by delta: Double) {
        warmthK = (warmthK + delta).clamped(to: Config.minWarmthK...Config.maxWarmthK)
    }

    func adjustBrightness(by delta: Double) {
        brightness = (brightness + delta).clamped(to: Config.minBrightness...Config.maxBrightness)
    }

    /// Writes current state immediately, bypassing the 250 ms debounce.
    /// Called from applicationWillTerminate.
    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        persist()
    }

    private func persist() {
        persistence.save(
            PersistedState(
                isOn: isOn,
                warmthK: warmthK,
                brightness: brightness,
                pwmSafe: pwmSafe,
                activePreset: activePreset?.rawValue,
                presetOverrides: Dictionary(
                    uniqueKeysWithValues: presetOverrides.map { ($0.key.rawValue, $0.value) }
                ),
                locale: locale,
                updateChecksEnabled: updateChecksEnabled,
                scheduleConfig: scheduleConfig,
                ddcEnabled: ddcEnabled
            )
        )
    }

    var renderState: RenderState {
        RenderState(isOn: isOn, warmthK: warmthK, brightness: brightness)
    }
}
