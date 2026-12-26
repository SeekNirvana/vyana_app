# iOS home-screen widget

`VyanaWidget` is a widget extension target in `ios/Runner.xcodeproj`, embedded in
Runner for every configuration and flavor. Nothing needs adding by hand in Xcode.

| | |
|---|---|
| Bundle ID | `com.seeknirvana.vyana.VyanaWidget` |
| Team | Seek Nirvana Ltd (`VJ9JM65S89`), same as Runner |
| App Group | `group.com.seeknirvana.vyana`, on both Runner and the widget |
| Minimum iOS | 16.0 |
| Version | `FLUTTER_BUILD_NAME` / `FLUTTER_BUILD_NUMBER`, from `Generated.xcconfig` |

## App Group status

On 19 Dec 2026 Apple refused to register `group.com.seeknirvana.vyana` for Seek
Nirvana Ltd as "not available": another team holds it. Until Apple releases it, a
signed build that includes the widget cannot be exported.

To use a different ID instead, change it in all of these together:
`HomeWidgetService.appGroupId`, `VyanaWidget.swift`, `Runner.entitlements`,
`VyanaWidgetExtension.entitlements`, `test/ios_identity_test.dart` and
`test/low_items_test.dart`.

## Verify
1. `flutter run` (or a flavor scheme) on a device/simulator.
2. Long-press the home screen → **+** → search **Vyana**. Add both:
   - **State of being** (small/medium) — shows the latest felt readings.
   - **Monitor all vitals** (small) — tap launches the app and starts a run.
3. Do a Monitor-all-vitals run in the app; the state-of-being widget should
   refresh within a few seconds (the app calls `WidgetCenter.reloadTimelines`).

## How it's wired
- Dart writes state into `UserDefaults(suiteName: "group.com.seeknirvana.vyana")`
  via `HomeWidgetService.pushState` after every sync.
- The widgets read those keys (`state_title`, `state_line`, `state_tone`,
  `updated_label`, …) in `loadEntry()`.
- Tapping a widget opens `vyanawidget://monitor?homeWidget` (action) or
  `vyanawidget://open?homeWidget` (display). The plugin ignores URLs without
  `homeWidget`. `home_widget`'s plugin surfaces the URL; `VyanaShell` starts
  `runAllVitals()` on the `monitor` host.
