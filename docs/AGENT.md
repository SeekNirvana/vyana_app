# Vyana App — Agent Reference & System Architecture

Vyana is a sovereign wellness companion built for the **PRANA** (ECG) and **SVARA** (no ECG, held to talk) smart rings by **Seek Nirvana**. It bridges continuous biometric tracking, mindfulness and movement practices (*Sadhana*), and Nova, a private AI guide that runs on the phone (powered by Google Gemma) or on a server the user sets up.

---

## 1. Core Tenets & System Overview

- **Sovereign & Local-First**: Biometric data, GPS traces, journal entries and conversations are stored on the user's device in a local database (`Drift` / SQLite) held in app-private storage, readable by no other app. It is not encrypted at rest — the protection is the sandbox, not a cipher — so say "private", not "encrypted". No accounts, no telemetry and no Vyana server. Data leaves the phone only through what the user turns on: their own AI endpoint for Nova (`ai_backend_service.dart`, which sends messages and a health summary), backups, exports, map tiles and the wallet. Do not write "nothing ever leaves the phone".
- **Biometric Intelligence**: Continuous background monitoring and on-demand spot measurements via Bluetooth Low Energy (BLE) using `vyana_sdk`, for the PRANA and SVARA rings. One ring is paired at a time.
- **Sadhana Practice Hub**: Active session tracking for 25+ activities spanning mindfulness, movement, and wellness/recovery with live telemetry, visual breath pacers, GPS mapping, and voice coaching.
- **Nova, the one AI guide**: Local LLM execution using `flutter_edge_ai` (Gemma E2B; Android 11 or newer), or an OpenAI-compatible endpoint the user sets up, with real-time biometric context.
- **Optional wallet**: Mobile Wallet Adapter (MWA) on Seeker/Saga, Reown AppKit (WalletConnect) on iPhone and other Android phones. Rings are ordered on seeknirvana.com, not in the app.

---

## 2. Directory Structure & Key Files

```
vyana_app/
├── lib/
│   ├── main.dart                          # App entry point, lifecycle hooks, theme & shell binding
│   └── src/
│       ├── brand/                         # Brand assets, logos, and icons
│       ├── config/                        # EnvConfig (.env loader, RPC endpoint, Reown project ID)
│       ├── data/
│       │   ├── catalog.dart               # Static activity catalog, seed data
│       │   ├── db.dart                    # Drift database schema (tables, DAOs, migrations)
│       │   ├── db.g.dart                  # Generated Drift code
│       │   └── ring_fields.dart           # Which practice fields came from the ring, not the phone
│       ├── ring/                          # Ring kinds, ring identity, repeated heart rate readings
│       ├── repository.dart                # BLE hardware abstraction & SDK bridge
│       ├── scan_screen.dart               # Ring scanning, pairing, and RSSI discovery
│       ├── models.dart                    # Domain models (Vitals, Sleep, Session summaries)
│       ├── vitals_quality.dart            # Signal quality filters & sensor heuristics
│       ├── dashboard_widgets.dart         # Reusable dashboard metric cards & sparklines
│       ├── sleep_screen.dart              # Sleep stage breakdown & hypnogram visualization
│       ├── measurements.dart              # Spot measurements (HR, SpO2, BP, ECG)
│       ├── info_panels.dart               # Educational panels for biometric metrics
│       ├── cloud.dart                     # Local export/import and sovereign data management
│       ├── utils.dart                     # Formatting, math helpers, time computations
│       ├── mwa_wallet_picker.dart         # Solana Mobile Wallet Adapter picker
│       ├── screens/                       # Presentation screens
│       │   ├── home_screen.dart           # Home tab (readiness score, ring status, quick practices)
│       │   ├── journal_screen.dart        # Antara journal tab (reflections, dreams, meals)
│       │   ├── journal_editors.dart       # Journal & meal entry creation/editing modals
│       │   ├── practice_screen.dart       # Practice catalog tab (Mindfulness, Wellness, Movement)
│       │   ├── session_screen.dart        # Active practice HUD (metrics, controls, finish flow)
│       │   ├── session_bodies.dart        # Activity-specific HUDs (breath pacer, GPS map, timers)
│       │   ├── guides_screen.dart         # AI Guides tab (chat interface & voice conversation)
│       │   ├── ai_setup_screen.dart       # Nova: model download, or the user's own endpoint
│       │   ├── guide_persona_settings_screen.dart # Per-guide prompt tuning & response lengths
│       │   ├── you_screen.dart            # You profile tab (vitals overview, ring settings, wallet)
│       │   ├── vitals_detail_screen.dart  # Detailed multi-day charts for each vital
│       │   ├── metrics_screen.dart        # Metrics tab
│       │   ├── your_week_screen.dart      # This week card + Your week / month (replaced Weekly Insights)
│       │   ├── profile_screen.dart        # User profile, physical attributes, target metrics
│       │   ├── ring_data_screen.dart      # Monitoring interval on the ring & background sync interval
│       │   ├── ring_switch.dart           # The warning before a different ring is paired
│       │   ├── voice_notes_screen.dart    # Voice notes, and the recordings on the ring
│       │   ├── your_data_screen.dart      # Backup, restore and exports
│       │   ├── ring_onboarding_screen.dart# Initial ring pairing & setup wizard
│       │   └── wallet_screen.dart         # Wallet connection, opened from You
│       ├── services/                      # Background services and hardware managers
│       │   ├── app_startup_service.dart   # App startup sequencing & initialization
│       │   ├── ai_backend_service.dart    # On-device model or the user's own endpoint
│       │   ├── backup_service.dart        # Encrypted backups & restore, by ring
│       │   ├── device_capability_service.dart # Platform capability detector (MWA, BLE, Gemma)
│       │   ├── guide_model_manager.dart   # Gemma weights download, verification & storage
│       │   ├── guide_persona_prefs_service.dart # Persona custom system prompts & tuning
│       │   ├── guide_runtime_service.dart # Offline LLM prompt synthesis with health context
│       │   ├── guide_voice_service.dart   # Voice-driven guide chat (TTS + voice synthesis)
│       │   ├── speech_worker.dart         # Makes speech on its own isolate, for nova_voice_service.dart
│       │   ├── home_widget_service.dart   # Android & iOS Home Screen widget updates & deep links
│       │   ├── meal_photo_service.dart    # Camera & gallery image attachments for meals
│       │   ├── ring_foreground_service.dart # Foreground service & background BLE sync isolate
│       │   ├── ring_history_cache_service.dart # Offline cache of ring history pulls
│       │   ├── ring_recorded_data.dart    # What a ring recorded, and clearing it on a switch
│       │   ├── svara_history.dart         # Merging SVARA's seven days into the stored history
│       │   ├── voice_note_player.dart     # Plays a voice note: seek, skip, keep the place
│       │   ├── voice_notes_service.dart   # Voice note files and rows
│       │   ├── ring_order_service.dart    # Ring order database operations
│       │   ├── vitals_notification_service.dart # Local notification scheduler for health alerts
│       │   └── vyana_storage_service.dart # App storage directory manager
│       ├── shell/
│       │   └── vyana_shell.dart           # Persistent 5-tab root navigation shell & bottom bar
│       ├── state/                         # Riverpod state notifiers & controllers
│       │   ├── correlation_engine.dart    # Biometric correlation analysis (sleep vs. HRV)
│       │   ├── guide_service.dart         # Active guide state & messaging stream
│       │   ├── home_dashboard.dart        # Home dashboard metric aggregates & readiness
│       │   ├── location_service.dart      # GPS geolocation stream for outdoor activities
│       │   ├── ring_controller.dart       # Ring BLE controller & state machine
│       │   ├── ring_voice.dart            # Hold to talk & recordings on the ring
│       │   ├── session_controller.dart    # Active practice session state manager
│       │   ├── reown_wallet_service.dart  # Reown AppKit / WalletConnect controller
│       │   ├── solana_mobile_wallet_service.dart # Solana Mobile Wallet Adapter controller
│       │   ├── user_profile_controller.dart # User profile state notifier
│       │   ├── voice_cue_service.dart     # Spoken audio cues for exercise intervals/splits
│       │   ├── wallet_controller.dart     # Wallet session, both connection routes
│       │   └── wallet_platform.dart       # Detects a Solana phone (Seeker, Saga)
│       ├── theme/                         # App theme, typography (Manrope), and color tokens
│       ├── wellness/                      # High-level wellness state & readiness calculations
│       └── widgets/                       # Reusable UI primitives, buttons, sheets, and charts
└── docs/
    ├── AGENT.md                           # This architecture and agent reference document
    └── building.md                        # Build guides for Android, iOS, Seeker/Saga flavors
```

---

## 3. Subsystem Architecture

### 3.1 Smart Ring Subsystem (BLE)
- **Ring kinds (`RingKind`)**: names and capabilities live there and nowhere else. A saved ring without a kind is a PRANA. Take "PRANA ring" wording from `ringKind.ringName`.
- **One SDK for both rings (`RingRepository`)**: every ring command goes through the SDK's `RingManager`, which runs one maker's SDK at a time. The one exception is renaming a PRANA, over the native channel `vyana/ring_device`; it must never run with another ring paired. A connected ring's events do not say its kind, so the repository adds it.
- **Reconnecting**: a saved ring is reconnected by address first (`RingRepository.reconnect`). A PRANA that does not answer is then scanned for; SVARA's SDK does its own looking. `kReconnectTimeout` must stay longer than both together.
- **SVARA's history (`svara_history.dart`)**: the ring cannot erase its history, so records from before `RingDataOwner.since` are dropped. Its steps are amounts per record, so each day read replaces that stored day whole; two reads of a day are never merged. Unlike a PRANA sync, one that partly fails stores nothing. Sleep of under an hour, apart from any other, is left out (`_withoutShortSleep`), because a day's sleep counts as one night from its first record to its last.
- **Stress (`stressOfRecord`)**: a SVARA record has the ring's own figure, 1 to 100, or none. A PRANA record has none, so its stress is worked out from HRV. Never work out a SVARA's from its HRV: the scale is not known to be the same.
- **What a ring measures**: three questions, each saved with the ring so screens stay right while it is out of reach. `RingController.tracksBody` is HRV or sleep, which readiness, baselines, patterns and alerts need. `takesReadings` is that, or heart rate, blood oxygen or temperature when asked. `countsSteps` is steps. `hasMic` is for sound from the ring while it is held; `canHoldToTalk` is for the hold, which every SVARA has. Recordings on the ring are a separate question (`RingVoiceController.keepsRecordings`): a ring can keep them and still send no sound when held. New screens and alerts about readings must check the right one, and anything about ECG checks `RingKind.hasEcg`. Practices are described by `practiceBlurb` and `practiceSteps`. `test/voice_ring_test.dart` reads the screens for promises such a ring cannot keep.
- **A SVARA without a history (`withLiveReading`, `withStepTotal`)**: some send readings only as they are taken. The controller keeps the last value of each when the ring says it is finished, not during a practice, and the day's step total. `mergeSvaraHistory` never drops these.
- **Check vitals (`checkVitalsActionsFor`)**: heart rate, blood oxygen, blood pressure and temperature, as far as the ring takes them. HRV and glucose arrive with a sync and are measured only one at a time. A PRANA never says that a temperature is final, so that reading ends five seconds after its first value.
- **SVARA readings**: it takes one reading at a time and says when each ends, so a measurement ends on that event and not on the first value. It can keep HRV without being able to take it on request, so what to offer comes from `measurementActionsFor`, not from what the ring reports in its history. Live events carry the time they were taken (`readingTakenAt`).
- **One ring's readings at a time (`RingDataKeeper`)**: every path that saves a ring goes through `admit`, and no sync stores anything for a ring that was not admitted. A different ring clears what the last one recorded before its first sync; `RingSwitchMarker` finishes an interrupted clear at launch. `RingDataOwnerStore` remembers whose readings these are, also after unpairing. **Anything new that a ring records must be added to `clearRingRecordedData`, `kRingRecordedPrefsKeys` or `_forgetRecordedData`, and to `kRingBackupTables` if it is a table.**
- **Practice heart rate (`PracticeHeartRate`)**: PRANA streams, so its last value is saved every second. A ring that takes repeated readings has each one saved once, at its own time, and it counts as live for 10 seconds. Such a ring is asked again after every reconnect (`RingController.linkEvents`), also a short one that `isConnected` does not show.
- **Ring Controller (`RingController`)**: Manages the BLE connection state machine (`disconnected` → `connecting` → `connected`), pairing persistence via `PranaRingStore`, auto-reconnects, battery status, and sport mode bridging.
- **Hold to talk (`RingVoiceController`)**: the ring waits only 350 ms, so the destination is set before the press: Nova if she can answer and the speech model is installed, otherwise a voice note. It is set again after every reconnect and whenever Nova's readiness changes. Every hold is saved as a voice note first; Nova's full answer removes it, and anything else leaves it. Never use the SDK's `startListening` or `startSpeechRecognition`: they are PRANA's maker's and use a cloud service.
- **Hold to talk without a ring mic (`HoldRecorder`)**: the ring still says when it is pressed and released, so the phone records in between, only with the app on screen. Such a ring is never told a destination or a result: it answers those by dropping the connection.
- **Recordings on the ring**: it hands over only its oldest one. `moveAll` lets the ring delete each after its file is complete here. The ring does not answer a delete, so its count decides whether it worked, and `moveAll` stops if it did not. The Voice notes screen asks for the count and whether one is running, every 3 seconds while it is in front, and nothing else: what a ring recorded can be private, so nothing is copied, deleted or stopped without a tap.
- **Exponential Reconnect Backoff**: To conserve device battery while the ring is out of range, passive background reconnection attempts scale from `5s` up to `90s` (`_reconnectBackoff`). User-driven actions reset the backoff immediately.
- **Background Sync (`RingForegroundService`)**: On Android, a foreground service isolate (`ringForegroundServiceCallback`) runs a periodic heartbeat (`kRingForegroundSyncTick`) that instructs the main isolate to pull ring history even while the app is backgrounded.
- **Spot Measurements (`measurements.dart`)**:
  - Live Heart Rate & Real-Time PPG Waveform
  - Blood Oxygen ($SpO_2$)
  - Stress is not one of them, on any ring: it is worked out from HRV (`stressLevelForHrv`), and the ring's own `deviceRealPressure` is ignored.
  - Blood Pressure (Systolic / Diastolic estimation)
  - ECG Waveform (Lead-I equivalent contact measurement with live 500Hz rendering)
- **Ring History Cache (`RingHistoryCacheService`)**: Ring data frames (steps, sleep, HR, BP) are cached locally in SQLite to instantly hydrate dashboards on cold start before BLE handshake completes.

### 3.2 Sadhana Practice Engine
- **Activity Catalog (`catalog.dart`)**: Over 25 curated activities organized into three categories:
  1. **Mindfulness**: Meditation, Breathwork, Classical Pranayama, Yoga Nidra, Body Scan, Mantra Meditation, Walking Meditation, Sound Bath, HRV Breathing.
  2. **Wellness & Recovery**: Sun Salutation (*Surya Namaskar*), Yoga Flow, Stretching, Mobility, Pilates, Warm-up, Cool-down, Sauna, Cold Plunge, Recovery Session, NSDR / Nap, Physiotherapy.
  3. **Movement / Sport**: Outdoor Run, Trail Run, Walk, Hike/Trek, Cycling, Indoor Cycling, Treadmill, Rowing, Elliptical, Strength Training, Functional Fitness, HIIT, Jump Rope, Dance, Basketball, Football, Badminton, Tennis, Golf, Swimming, Rock Climbing, Free Workout.
- **Active HUD & Sensors (`session_screen.dart`, `session_bodies.dart`)**:
  - Visual animated breath pacer for breathwork and ratio pranayama (inhale, hold, exhale, hold).
  - Live GPS tracking with route polyline, speed, altitude, and split times (`flutter_map` + `geolocator`).
  - Spoken audio splits and interval cues via `VoiceCueService` and `AppTtsService`.
  - Raw SDK event logging and continuous sample capture into SQLite.

### 3.3 Nova, the AI Guide
- **Two backends (`AiBackend`)**: `local` runs Google's **Gemma E2B** on the phone via `flutter_edge_ai` with its LiteRT-LM engine, on Android 11 (API 30) or newer and iOS (`DeviceCapabilityService.runsOnDeviceModel`); `cloud` is an OpenAI-compatible endpoint the user sets up. The default is `local`.
- **One guide**: Nova covers sleep, mind, movement and nourishment. The earlier personas (Luna, Maya, Aran, Ravi, Tara) were merged into her.
- **Dynamic Context Injection (`GuideRuntimeService`)**: Prompts are augmented on-the-fly with the user's latest readiness score, sleep duration, resting HR, active streak, recent practices, and journal notes. With `local` none of it leaves the phone; with the user's own endpoint it is sent there.
- **Voice (`GuideVoiceService`, `NovaVoiceService`)**: on-device Whisper turns speech into text; Nova's replies are spoken on the phone. The voice is loaded and speech generated on an isolate of their own (`SpeechWorker`): one sentence is a second or more in a single native call, which on the main isolate freezes the screen. A reply is spoken a sentence at a time, and the next one is made while one plays.

### 3.4 Antara Journal (Inner Vault)
- **Reflections & Dreams**: Rich text journaling categorized into Dreams, Reflections, and Ideas with tag filtering.
- **Backups (`backup_file.dart`)**: written to and read from disk one file at a time, on an isolate of their own. Keep it so: in memory, one long recording took over 1 GB. `test/fixtures/backup_v1_2_0.vyana` was made by v1.2.0 and must keep opening.
- **Voice notes**: WAV files in `wellness/voice_notes`, a row each in `voice_notes`. A finished file without a row is picked up before hold to talk is first set up. One can be 30 minutes and 58 MB, so never read a note whole on the main isolate. `VoiceNotePlayer` plays one at a time and remembers each one's place. Transcribe stops at `kLongestTranscribed`, because the speech model takes a file in one go and reports no progress.
- **Meal Diary**: Visual meal logging with camera capture (`image_picker`), meal type classification (Breakfast, Lunch, Dinner, Snack, Hydration), and nutritional reflection.
- **AI Refinement**: On-demand guide analysis for journal entries (e.g., Nova on dream themes or meal balance).

### 3.5 Solana & Web3 Integration
- **Optional wallet, opened from You → Wallet, on every phone** (`WalletController`, `WalletScreen`):
  - **Solana phones (Seeker, Saga)**: Mobile Wallet Adapter only. `isSolanaMobileDevice()` keeps Reown from starting there.
  - **iPhone and other Android phones**: Reown AppKit (WalletConnect), Solana and Ethereum. It starts when Wallet opens, never at launch. The project ID comes from `.env`.
- **Ring orders**: buying opens seeknirvana.com in the browser; `RingOrdersScreen` only lists orders placed in earlier versions.

---

## 4. Database Schema (Drift / SQLite)

The local database is stored at `VyanaStorageService.instance.wellnessPath` under `vyana_vault`:

| Table Name | Description |
|---|---|
| `activity_sessions` | Tracks each completed or active practice (category, activity ID, timestamps, GPS flag, summary JSON). |
| `samples` | Time-series sensor samples (HR, $SpO_2$, HRV, stress, temperature, steps, GPS lat/lng, elevation). |
| `route_points` | High-resolution GPS polyline points for outdoor map rendering. |
| `raw_sdk_events` | Unmodified BLE frames from the ring to guarantee zero data loss. |
| `journal_entries` | Private user notes, dream logs, and reflections with AI refinement status. |
| `meals` | Food and hydration logs with local photo file paths. |
| `guide_persona_prefs`| Custom system prompts, response length (`short`, `balanced`, `detailed`), and temperature overrides per guide. |
| `guide_voice_prefs` | User's preferred TTS voice ID and auto-speech toggles. |
| `ring_history_caches`| Serialized ring history pulls (steps, sleep stages, HR curves) for cold-start hydration. |
| `ring_orders` | Ring orders placed in earlier versions, with their Solana transaction signatures. |
| `ecg_recordings` | ECG recordings with their waveforms. |
| `voice_notes` | Voice notes from a ring with a mic: when, how long, the audio's file name, and its words. |
| `patterns` | Nova's findings across journal, sleep and practices. |
| `cycle_days` | Cycle calendar. |
| `weekly_plans`, `practice_targets`, `user_activities` | Planned practices, targets and the user's own sports. |
| `chat_sessions`, `chat_messages` | Conversations with Nova. |

---

## 5. Navigation & UI Structure

The root interface is managed by `VyanaShell` with 5 tabs — **Home · Metrics · Practice · Journal · You** — and **Nova on every screen** as a right-aligned pill above the nav (`NovaPill` in `shell/vyana_chrome.dart`; opens the pushed `GuideChatScreen`, or Nova's setup when she has no model or endpoint yet). The Vyana 2.0 handover (Claude Design project "SeekNirvana Vyana redesign") is the source of truth for these screens; every element there is a change from the previously shipped app.

1. **Home (`tabIndex: 0`, `screens/home_screen.dart`)** — "how am I today": ring-status eyebrow + battery pill, readiness arc + state word, one read sentence, three **fixed** metric cards (HRV · Sleep · Resting HR — never rotating), the **intent row** (Recover / Perform / Settle, pre-set from weekday history in `state/day_intent.dart`), one suggested practice, and a capture row into the Journal composers. Everything above the intent row is measured; everything below is chosen — intent colour never touches the score. The layout is the same with every ring (`_ReadFrame`): one without sleep or HRV (`tracksBody` false) gets `_CheckedRead`, which says what Check vitals read and when and never puts a number in the circle, and `checkedMetricCards` (Heart rate · Blood oxygen · Steps). The hold-to-talk card comes last.
2. **Metrics (`tabIndex: 1`, `screens/metrics_screen.dart`)** — owns the time axis: 62px score, 7D/30D/90D range driving the readiness chart, peak badges and Movement averages; the Nova pattern card; Movement · TODAY; all vitals in KEY METRICS / OTHER VITALS with delta-vs-baseline and a reference-range caption (`vitals_quality.dart` `referenceRangeFor`); ECG section; "Export reports → IN YOU".
3. **Practice (`tabIndex: 2`)** — intent status chip (editable), the same suggested practice, the pinned-practice rail (`state/pinned_practices.dart`, colour per pin slot), then the catalogue (Movement default).
4. **Journal (`tabIndex: 3`)** — wake capture (armed by Lucid Dreaming via `state/lucid_arm.dart`), New entry / Log a meal, the Nova pattern card, filter chips or a tag filter, and one day-grouped timeline of entries and meals; search sheet (text + tags + date scope). Reflections come from Nova and are stored on `JournalEntries.reflection`.
5. **You (`tabIndex: 4`)** — profile, ring management only (routine vs destructive groups), commerce, Nova footprint, Notifications (`state/notification_prefs.dart`), training frequency → resting-HR band, Your data exports (`screens/you_subscreens.dart`), theme, cloud sync, voice cues, About, Privacy.

**Colour rules** (`theme/app_colors.dart`): three channels, never mixed — quality (`qGood/qLevel/qPoor`: score, arc, verdicts, deltas only), identity (`idHrv/idSleep/idRestHr/idStress`, journal kinds, pin palette: icons/eyebrows only), intent (`intentRecover/Perform/Settle`: selected chip + suggested practice tile and play only). Anything else is grey.

**Patterns** (`state/pattern_engine.dart`, `Patterns` table): Nova's findings join journal tags to ring data (journal) and sessions to next-day HRV (metrics), persisted with a lifecycle — holding → weakening → broken — and shown as one card per surface, with the evidence on `PatternDetailScreen` and the full history on `YourWeekScreen`.

## 6. Build Flavors & Platform Targets

Refer to [`docs/building.md`](building.md) for full build instructions:

- **`googlePlay`** (Default): Standard Android build with Reown AppKit and Google Play Services compatibility.
- **`dappStore`**: Optimized for Solana Mobile devices (Saga, Seeker) with direct Solana Mobile Wallet Adapter integration and Seed Vault support.
- **iOS**: Targets iOS 16.0+ via Xcode schemes matching the Android flavors, signed by Seek Nirvana Ltd (`VJ9JM65S89`). The home-screen widgets are the `VyanaWidget` extension target — see `ios/VyanaWidget/SETUP.md`.

---

## 7. Guidelines for AI Agents Modifying Vyana

1. **Maintain Sovereignty**: Never add external HTTP calls that send user vitals, notes or prompts anywhere the user did not set up. Analytics run on the phone; Nova runs there too unless the user points her at their own endpoint.
2. **Preserve BLE State Safety**: Always release streams, cancel tickers (`_ecgSnapshotTicker`, `_connectionStateTimer`), and unregister foreground callbacks when controllers or screens are disposed.
3. **Respect Reconnect Backoff**: Always utilize `_resetReconnectBackoff()` for user-initiated actions and `_growReconnectBackoff()` for failed passive background scans to avoid battery drain.
4. **Coordinate UI Theming**: Use `context.vyana` / `VyanaColors` / `VyanaType` rather than hardcoded Material colors to preserve the custom warm ivory/emerald/dark mode design system.
