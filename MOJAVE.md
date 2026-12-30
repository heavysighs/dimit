# Dimit — Mojave fork

A fork of [azakapro/dimit](https://github.com/azakapro/dimit) (MIT)
ported to **macOS 10.14 Mojave, x86_64**, for a 2009 iMac. Upstream
targets macOS 13. This branch (`mojave-fix`) keeps the feature set —
warmth slider (6500K down to deep red), brightness slider down to
10% (gamma dimming plus a black overlay below the gamma floor),
Day/Evening/Night presets with editable values, schedule (manual /
sunset→sunrise / fixed times, with ramps), global hotkeys, menu-bar
popover, settings window, launch at login — free, no account, no
trial, no telemetry, no network.

## What changed vs upstream, and why

Mojave has no SwiftUI (10.15+), no Combine (10.15+), no SF Symbols
(11+), no `os.Logger` (11+), no `SMAppService` (13+), and no
`String(localized:)` (12+). So:

- **Entry point**: SwiftUI `App` scene → plain `NSApplication` +
  delegate (`Dimit/App/DimitApp.swift`).
- **State**: `ObservableObject`/`@Published` → plain class with a
  synchronous observer list (`AppState.addObserver`). Notifications
  fire after the new value is stored, which removed upstream's
  run-loop deferral workarounds in the coordinators.
- **UI**: SwiftUI popover/settings/onboarding → AppKit
  (`PopoverViewController`, `SettingsWindowController` with
  General/Schedule/Advanced tabs, hand-drawn menu-bar icon).
  Onboarding is dropped; first launch just shows the menu-bar icon.
- **Hotkeys**: KeyboardShortcuts package → fixed Carbon
  `RegisterEventHotKey` combos in-repo (`HotkeyManager.swift`).
  Control-Option-Command-Z toggles (upstream's default), -P cycles
  presets, -Right/-Left warmth, -Up/-Down brightness. Trade-off:
  combos are not user-recordable in this build.
- **Launch at login**: `SMAppService` → per-user LaunchAgent plist in
  `~/Library/LaunchAgents/app.dimit.mac.plist` (`RunAtLoad`). The
  path inside is refreshed on every launch, so moving the app
  self-heals. No helper app, no entitlement.
- **Logging**: `os.Logger` → `os_log` wrapper with the same shape.
- **Localization**: `String(localized:)`/language override →
  `NSLocalizedString` against the same String Catalog (Xcode
  compiles it to `.strings`); follows the system language.
- **Location**: `authorizationStatus` instance property and
  `locationManagerDidChangeAuthorization` (11+) → the 10.14 pair
  (`CLLocationManager.authorizationStatus()`,
  `didChangeAuthorization`).
- **Dropped subsystems** (files kept in the repo, excluded from the
  build in `project.yml`): Sparkle updater (this build makes no
  network calls), PWM-Safe hardware-backlight pinning and DDC/CI
  external-monitor brightness (private DisplayServices/IOAVService
  APIs aimed at newer hardware; gamma + overlay already dims below
  the hardware minimum), diagnostics bundle, toast, macOS 26
  gamma-bug help. Persisted fields for these (`pwmSafe`,
  `ddcEnabled`, `updateChecksEnabled`, `locale`) are still read and
  written so state JSON stays compatible with upstream.
- **Tests**: upstream's test target is kept but not built here;
  several tests exercise the excluded Combine/SwiftUI/PWM code.
- `LSMinimumSystemVersion` 10.14, ad-hoc signing, no notarization,
  no hardened runtime, x86_64 only.

## Build

CI (`.github/workflows/mojave-build.yml`) builds on every push to
`mojave-fix`: XcodeGen → `xcodebuild` Release with
`MACOSX_DEPLOYMENT_TARGET=10.14 ARCHS=x86_64`, then the Mojave gate
(`.github/scripts/check-mojave.py`, LIEF) fails the build if any
Mach-O slice or the Info.plist declares a minimum macOS above 10.14.
The artifact is `Dimit-mojave.zip`.

Locally on a Mac: `brew install xcodegen && xcodegen generate`, then
build the Dimit scheme in Xcode, or run the same `xcodebuild` line
as CI.

Install: unzip, drag Dimit.app to Applications, right-click → Open
the first time (ad-hoc signed, not notarized).

## Known limits

- Hotkey combos are fixed (see above); if another app owns one, that
  one hotkey silently does nothing and the rest still work.
- No PWM-Safe pinning: dimming is gamma + overlay only, so the
  hardware backlight stays wherever the brightness keys put it.
- No DDC/CI: external monitors get the same gamma/overlay treatment
  as the built-in display, not hardware brightness control.
- No in-app language override; follows the system language
  (en/uz/ru catalogs ship with the app).
- Launch-at-login is a LaunchAgent plist, so it does not appear in
  System Settings → Login Items; the Settings toggle is the switch.
- Proof standard: CI green + gate pass shows it builds and targets
  10.14. It is only proven working when it launches and dims/warms
  on the actual Mojave iMac.
