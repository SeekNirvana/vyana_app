# Changelog

## v1.2.1 — 2026-12-28 · Recordings made on the ring, and a player for them

**TL;DR**

- **Recordings on the ring:** a SVARA that records by itself now shows its
  recordings in Voice notes, also when it sends no sound while you hold it.
  Tap the ring four times to start one, and four times to end it.
- **A player for voice notes:** drag to any point, jump ten seconds, and pause
  without losing your place.
- **Background switch:** Keep collecting in the background works again for
  anyone who turned it off while setting up a ring.

### Added

- Voice notes says when the ring is recording and how many recordings it
  holds, and can stop one. Nothing is copied or deleted until you ask.
- Copy a recording and keep it on the ring, or move them all to the phone. The
  ring deletes each one only after it is saved.
- The player shows the time played and the length. Each note keeps its place
  until you leave the screen.

### Changed

- Transcribe is for notes of up to five minutes for now. Longer ones say so,
  and play and share as before.

### Fixed

- A backup with a long recording in it could run out of memory. Backups are now
  written and restored one file at a time, away from the screen. Recordings stay
  in full quality; half an hour adds about 77 MB. Older backups still open.
- An iPhone could not turn speech into words, in voice notes, the journal or
  with Nova. The code for it was missing from the app.
- Pairing or unpairing a SVARA restarted Vyana on Android, so setup never
  opened: no name to choose, and nothing about the background service. Setup now
  also opens if you go back during the first sync.
- A weekly backup on Android that fails partway no longer leaves half a file in
  your folder.
- Turning Always-on service off during ring setup locked Keep collecting in the
  background in Ring data. It can be turned on again, and asks for notifications
  if they are off (#14).

## v1.2.0 — 2026-12-26 · The SVARA ring, and switching rings starts clean

**TL;DR**

- **SVARA:** Vyana works with a second ring. Hold it and speak: Nova answers
  if she is set up, otherwise it is kept as a voice note. It also takes your
  heart rate and blood oxygen, and a sync brings your sleep, HRV, stress and
  steps. It has no ECG.
- **PRANA reconnects sooner:** Vyana now connects to your saved ring
  directly, and scans only if that fails.
- **Switching rings:** pairing a different ring clears everything the last
  one recorded, ECGs and voice notes included, so one history never mixes two
  rings. Vyana warns first and offers to export them. Your journal, meals, cycle,
  plans, chats and practices stay. The same ring again clears nothing.
- **Nova runs on a new engine**, and the app is a third smaller to download.
  On Android she now needs Android 11 or newer to run on the phone; older
  phones can still use an AI server you set up.
- **Backups:** restoring one made with another ring brings back your own
  entries and leaves that ring's readings out.

### Added

- One scan finds PRANA and SVARA, and says which is which.
- A sync brings up to seven days from a SVARA: sleep with its stages, HRV,
  stress, heart rate, blood oxygen and steps, also from when the phone was
  away. Readiness, baselines and patterns work with it as they do with a PRANA.
- Stress from a SVARA is the ring's own figure, not one worked out from HRV.
- With a SVARA, sleep of less than an hour, apart from any other, is left out:
  it is more often sitting still.
- When a SVARA does not answer a sync, Vyana asks again after a minute, up to
  three times.
- Screens show only what the paired ring can do. A SVARA has no ECG, and
  its HRV comes with a sync, not from a test. One that keeps no sleep or HRV
  has heart rate and blood oxygen in Check vitals, Measurements, Metrics,
  practices and exports, with its steps. It has no readiness, sleep, stress,
  baselines or health alerts, and Nova is told so.
- Home has one layout for both rings: today's read, three cards, your day and
  a practice. With a ring that keeps no sleep or HRV the read says what was
  checked and when, and the cards are heart rate, blood oxygen and steps.
- Readings such a ring sends by itself are kept as they arrive, so the phone
  has to be near. Metrics says that sleep and HRV are not available from it.
- Hold to talk with the phone's mic, for a SVARA that sends no sound. Vyana
  has to be open on the screen.
- You › Hold to talk leads to voice notes and the recordings on the ring, and
  You › Export your journal can export every voice note.
- Voice notes, in the Journal: play, transcribe on the phone, share, delete.
  They are in backups with their sound.
- Recordings a SVARA made by itself can be moved to the phone. The ring
  deletes each one only after it is saved.
- What a SVARA measures, from the moment it is paired. What the ring recorded
  before that is left out, because it cannot be erased from the ring.
- Help with pairing in Bluetooth settings, and a way to remove a SVARA that is
  lost.
- One warning before a different ring takes the last one's place, with
  Export first. Nothing is cleared until the new ring has connected and said
  which ring it is, and it is cleared before the first sync. If the app is
  closed partway, it finishes on the next launch.
- When Vyana cannot tell whether a ring, or a backup made before this
  version, is the one you use, it asks.
- Backups say which ring made the readings in them.

### Fixed

- A reading could stay on "Measuring…" when the ring did not answer. It now ends
  after 30 seconds at the latest, or 65 for blood oxygen, for HRV, and with a
  SVARA, which take longer. That counts from the tap, and Cancel stops it, and
  Check vitals too.
- A stray touch on a new reading started another one and lost the result. The
  result now stays until the next reading has started on the ring, and "Take
  another reading" starts it.
- "New reading" could show a different number from "Latest". Vyana took the first
  number the ring sent; it now waits for the final one, shows what the ring
  saved, and lists each reading once.
- Metrics said "No weekly average yet" on a day without a readiness score, even
  when there was an average. It now shows the average and says that there is no
  read for today; the same for 30 and 90 days.
- The welcome tour now says to charge the ring every few days, not roughly once
  a week.
- Reconnecting to a saved PRANA by its address failed every time, so each
  reconnect waited for a scan. It uses a new call in vyana_sdk 3.1.0, with the
  scan kept as the fallback.
- A PRANA beside the phone was often missing from the pairing list: it sends
  its signal only once every 3 seconds. Vyana now looks for 15 seconds
  instead of 8.
- After unpairing a ring on Android, the ongoing notification could keep that
  ring's name and readings, and background syncs and alerts stayed off for the
  next ring until Vyana was restarted.
- The pairing screen kept saying "Bluetooth is off" after it was turned on. It
  now starts looking by itself.
- After Check vitals, a vital's own screen could show the last reading of
  another one as its new reading, such as blood oxygen under heart rate.
- Naming a PRANA added the last four characters of its address again each
  time, as in "alpha 0C4A 0C4A".
- A PRANA leaves for a few seconds after it is named, so turning on automatic
  monitoring at the end of setup could fail. Vyana now asks again when the
  ring is back.
- Sleep the ring gave no stage is drawn as unstaged, not as light sleep.
- Spot readings, personal baselines, sleep corrections and heart rate inside
  past practices no longer carry over from one ring to the next.
- A sync still running when a ring is unpaired can no longer save that ring
  again.
- Unpairing a PRANA asks first, as it does for a SVARA. Both can also be
  unpaired from You.
- Without a ring, Home names both PRANA and SVARA and offers pairing first.
- Vyana could call a ring back while it was being unpaired. It was then paired
  again, kept connecting in the background with no ring shown, or, with a
  SVARA, brought up a Bluetooth pairing request.
- The README no longer says nothing ever leaves the phone (Nova can use an AI
  server you set up), and gives the right size for Nova's model.
- Vyana no longer freezes while Nova's voice is loaded or prepared. On Android
  a long sentence could end with the offer to close the app. Stopping her works
  while she is still preparing, and on iPhone she starts after the first
  sentence instead of the whole reply.
- Nova pauses less between sentences: the next one is prepared while she
  speaks, and on Android she prepares it faster.

### Changed

- **Stress is no longer a test, on either ring.** It describes a stretch of
  time, so it is gone from Measurements and from Check vitals. PRANA's is
  worked out from your HRV, and a figure from the ring no longer replaces it
  until the next sync.
- **Check vitals is shorter with a PRANA:** heart rate, blood oxygen, blood
  pressure and temperature. The ring takes HRV and glucose by itself and a sync
  brings them. You can still measure each in Metrics.
- **Nova's engine is flutter_edge_ai**, which replaces flutter_gemma, no longer
  maintained. The model already on your phone is kept: nothing downloads again.
  Gemma now runs at full precision on the phone's graphics chip, because at
  half precision it can copy numbers wrongly from a long prompt. On Android it
  needs Android 11 or newer; on an older phone Vyana says so and offers the
  server setup instead. Vyana itself still runs on Android 8.
- Every other package is up to date, except four held back on purpose:
  reown_appkit 1.6 (a new licence), flutter_local_notifications 23 (a newer
  Android toolchain), Riverpod 3 (it changes when screens refresh) and
  cupertino_icons 2. go_router was not used and is gone.
- vyana_sdk 3.1.0, which speaks to both rings and runs only one at a time.
- Ring setup is the same two steps for every ring: its name, and keeping
  Vyana running (Android only). A ring that can measure on its own starts
  doing so. How often it does, and erasing what a PRANA still holds, are in
  You › Ring data.

### Known

- Tried on one SVARA with one Android phone and one iPhone: pairing, Check
  vitals, its history with sleep, and holding it to talk. With a PRANA:
  finding it, pairing, its history, naming it, and coming back by itself
  after it was gone. On both phones also switching between the two, both ways,
  and the new readings, though with a PRANA on Android only heart rate and
  Cancel. Not tried on a ring yet: the fix to unpairing above, exporting
  before a switch, and a SVARA that sends sound.
- Syncing a SVARA takes 12 to 19 seconds on iPhone, against about 3 on Android.
  Its step counts have not been compared between the two.
- A SVARA's HRV may be on another scale than a PRANA's. Compare it with
  itself, not with figures from another device.

## v1.1.9 — 2026-12-22 · Android finds the ring, and setup says to keep it charging

**TL;DR**

- **Pairing on Android:** the ring is found even when the phone has no
  saved name for it, the cause of "no ring found" on some phones (vyana_sdk
  0.2.9).
- **Readings on Android:** a live glucose test keeps its decimal (5.6, not
  5), and blood pressure that arrives with HRV is kept (vyana_sdk 0.2.8).
- **Setup:** every first-setup screen, up to the dashboard, says "Keep your
  ring on its charger until setup is done."

### Added

- The charger note on the welcome tour, profile, ring setup and scan
  screens during first setup only; the tour replayed from You has none.

### Fixed

- Android scans also keep any device whose advert carries the ring's
  product code, so a ring with no cached Bluetooth name is listed (by its
  advertised name, or its address).
- Android live glucose keeps its decimal and no longer drops temperature;
  blood pressure sent with HRV is saved.

### Known

- vyana_sdk has no v0.2.9 tag yet, so the app pins the SDK main commit
  31a1eac (PRs #1 and #2 merged).
- The new Android scan was tried on one phone, with a build where only the
  new scan could find the ring. It has not been run on the Huawei Mate 9
  that could not find the ring.

## v1.1.8 — 2026-12-16 · Help pairing the ring, and reading your charts by touch

**TL;DR**

- **Pairing:** a looping walkthrough shows the ring in its charger with its
  red and green lights on, near the phone. It opens once before the first
  pair, from "How to pair" any time, and from "Connection help" or "Show me"
  when a paired ring won't reconnect.
- **Charts:** drag a finger sideways along any chart, Night Time Sleep
  included, to read each day and value. Let go and "Ask Nova" asks about
  that exact point.
- **Nova:** last night is last night (not the night before), she knows when
  it started and ended, she speaks only once her reply is written, and she
  says once when a long conversation forgets its start.
- **Glucose:** on a ring that reports it, the readings reach the Glucose
  chart (a test guards that). A ring without glucose no longer shows a
  greyed-out row for it.
- **Still open:** most of this release has not been run on a phone. See Known.

### Added

- A how-to-pair walkthrough on the ring screen, also offered when a
  reconnect fails (pairing).
- Finger reading on the Stress, Readiness, Sleep, Night Time Sleep and
  vitals charts: drag sideways, or hold, with Ask Nova about the point
  (charts).
- Share log on About → Diagnostics → Sync log, to send the ring's log, with
  its feature list from every sync, to whoever is debugging.
- A welcome tour on first open, and Help in the app (#143).
- A nudge after two hours of sitting still, which you can turn off (#141).
- The sauna practices run with the ring off, with a start card and safety
  line on all four (#142).

### Fixed

- Readings no longer report failure when the ring did measure (#144).
- Nova no longer gives the night before last as last night (#139), and is
  told when last night started and ended.
- Nova speaks her reply only after it is fully written (#134); the speaker
  icon follows how you sent again after a tap (#135).
- Workout report counts every second, with heart-rate zones from your age
  (#137).
- Sleep turns red only under 7 hours (#138).
- The Nova heading on You reads "Model and voice" (#136).
- A vital the ring neither offers nor has ever recorded is left out of
  Other vitals, instead of showing as "Not measured by this ring".

### Known

- The pairing walkthrough, chart reading and Ask Nova were checked in tests
  and rendered frames, not yet on a phone.
- vyana_sdk v0.2.8 is not in this release: it keeps the decimal of a live
  glucose test on Android (5.6, not 5) and keeps blood pressure that arrives
  with HRV. It waits on SDK PR #1 being merged and tagged; this release is
  built on v0.2.7.

## v1.1.7 — 2026-11-19 · Nova finishes her sentences, and nothing is lost on the way

**TL;DR**

- **Nova:** a bigger window (2,048 tokens on phones with 6 GB or more),
  her numbers sent once a conversation instead of every message, and long
  conversations trimmed behind the scenes. A reply that stops early now says
  "Cut off" with Try again instead of being saved as an answer. Typed
  questions get typed answers, spoken ones get spoken answers.
- **Conversations:** keep or delete one when you end it, and a "Save
  conversations" switch to stop saving altogether.
- **Your data:** backups now carry your profile and pins; a restore shows up
  at once; the weekly backup keeps its folder permission and, on Android,
  runs without opening the app. The storage move from v1.1.6 can no longer
  lose new data if it is interrupted. iPhone data stays out of iCloud backup.
- **Readings:** "New reading" shows the value the ring actually sent, or says
  it got none. The charging pill leaves Charging when the ring leaves the
  charger. Sleep counts the unlabelled minutes inside a record.
- **Practice:** the breathing voice starts with the phase on screen; voice
  cues ask once to download Nova's voice instead of going quiet; "Not today"
  works at once and stops its reminder; a finished suggestion moves on.
- **Still open:** PRANA rings are not yet found on Android, and most of this
  release has not been run on a phone. See Known.

This release is the 15–19 November handover: the follow-ups to v1.1.6, ten
problems found by using it, and four changes to how Nova talks. The common
thread was work that looked finished and was not — a backup that never held
the profile it promised, a storage move with one path that lost data, a
reply guard that cut Nova off mid-sentence, a "New reading" that showed an
old one.

### Fixed

- **Backups never held the profile or pins.** The settings were looked up
  with SharedPreferences' own `flutter.` prefix added twice, so nothing was
  found, and a first-launch restore skipped profile setup for a profile that
  was not in the file. Now tested through SharedPreferences itself.
- **Nova stopped after six to eight words.** The repeat guard counted the
  empty pieces between words as a loop; it now ignores them. Each reply logs
  how many tokens it was sent and why it ended, and one that ends without the
  model finishing is shown as "Cut off" with Try again, never stored.
- **Nova re-sent her numbers on nearly every message**, because the block
  carried the clock and the battery. It now goes with the first message and
  again only when the night, the readiness word, an alert or the sync state
  changes; the time is its own short line.
- **An interrupted storage move could lose new data.** The move is now one
  unit: any folder failing rolls back every folder copied, a killed attempt
  is redone from scratch, a stale copy left by v1.1.6 is replaced from the
  newer one, and the database must open at the new location first.
- **iPhone data went into iCloud backup** while Privacy said it did not.
  The vault, preferences and photos are excluded at every launch.
- **"Not today" changed nothing until something else redrew the screen**,
  and the skipped practice's reminder still fired.
- **The day suggestion invented a length** ("2 MIN") for practices done
  fewer than three times.
- **Sleep lost minutes inside a record** whose stages did not cover it. The
  length is now fell asleep to woke up, minus awake and not recorded, the
  chart draws unstaged sleep in a neutral tone, and deep and REM shares are
  of staged sleep only.
- **The breathing voice lagged the countdown.** Cue audio is prepared before
  the pacer starts, the pacer is timed from the clock rather than by counting
  ticks, and a new cue never cuts off the one playing.
- **"New reading" could show an old value, or "1.0 mmHg".** A reading counts
  only if the ring sent one during the measurement; it is written as the top
  of the screen writes it, reaches the list, and a failed one says so.
- **"Your normal" leftovers.** Metrics now offers the same three answers as
  You, and a vital not yet asked about is no longer called "within the
  typical range" when it is not.
- **"Skipped for today · Undo" never went away** and followed you to other
  screens.
- **A finished morning or evening suggestion stayed the suggestion.** The
  morning moves on to the midday one; the evening to the next wind-down.
- **The pill said Charging after the ring left the charger.**
- **Voice cues were silent without Nova's voice installed**, with no word
  why. The first practice with cues asks once to download it; until then
  cues show as text.
- **Unpairing a ring cancelled the weekly plan reminder.**
- **The offline alert was re-armed every two seconds on iPhone**, the
  service notification re-sent on every poll, and Diagnostics showed an old
  heartbeat log.
- **A ring already connected in Android's Bluetooth settings skipped setup**,
  and a greyed-out Pair gave no reason. The ring screen's Sync and Reconnect
  now say when they fail.
- **Readiness words still differed** in the notification and widget with no
  score, an HRV-only score, and the Recovery line.
- **Session length and day differed between screens.** One running time,
  "under 1m" everywhere, and a session belongs to the day it ended.
- **Two save buttons could save twice or lock.**
- **Nova read "this sun" as Sunday**, added a week of numbers for "lately",
  and did not hear the offline and not-synced alerts.
- **Out of reach, the ring was taken to be charging for two hours**, muting
  the battery and out-of-reach alerts.
- **The sync log could hold the ring's MAC address** and had no way in. It
  is now under About → Diagnostics.
- **Six suspected risks were checked.** Reopening Wallet left Connect with a
  dead screen; the plan reminder was cancelled at a cold start; sleep nights
  were recomputed on every read; worn time could read "Not recorded" with a
  ring sampling every 10–30 minutes; the iPad share sheet had no anchor. All
  fixed. A double SDK callback after Retry was ruled out.

### Added

- **Keep or Delete when ending a conversation**, and a **Save
  conversations** switch in Nova's settings. Off, nothing is written.
- **Typed messages get typed replies; spoken get spoken.** The speaker icon
  overrides it for the conversation.
- **The You row says where your history lives**, with Back up now and the
  date of the last backup, and a one-time card after the first sync.
- **Long conversations make room** instead of running out: a fresh session
  behind the scenes with the instructions, current numbers and last turns.

### Changed

- **Nova's window is 2,048 tokens**, or 1,024 on a phone under 6 GB, the same
  on Android and iPhone.
- **The weekly backup's folder is kept with the platform's own permission**
  (a document-tree grant on Android, a security-scoped bookmark on iPhone),
  and on Android it also runs on the background service's heartbeat. A
  folder chosen in v1.1.6 has to be chosen again.
- **The iPhone app is "Vyana" with its own bundle ID**
  (`com.seeknirvana.vyana`) and app group.
- **The exact-alarm permission is removed** from the Android build.
- **Privacy:** uninstalling says a saved passphrase may stay in the iPhone
  Keychain, and backups are described in one line.
- **The ring order link carries `utm_source=vyana_app`.**

### Known

- **Most of this release has not been run on a phone.** It was checked by
  695 tests, by building the Android and iPhone apps, and by reading the
  built APK. The fixes that need a phone, a night or a ring stay unverified
  until one confirms them — above all the storage move, which the handover
  asked to be tested on a phone with real v1.1.5 history before release.
- **PRANA rings are still not found on Android.** Confirmed on a Huawei Mate
  9 on 19 Nov: the ring SDK's scan runs and returns no device. The scanner
  patch is not in this release. An iPhone finds them.
- **The iPhone build needs the Apple developer account** to register the new
  bundle ID and app group before it can be signed.
- **The lock screen shows Android's generic "contents hidden"** for Vyana's
  notifications. Neither notification plugin can set a public version yet.

## v1.1.6 — 2026-11-15 · What the app knows, and what it only claimed

This release started as a model-selection fix and became an audit. Three
problems reported against v1.1.5 shared a cause: screens asserted things the
settings below them no longer controlled. Looking for that shape on purpose
found six more, and then the bugs underneath — a validator that made any
model under 1.5 GB uninstallable, a load order that took the whole phone
down, a chat an endpoint user could not open, and a model picker that
downloaded something other than what it named.

Reading the rest of the app for the same shape found forty more, and they
turned out to be one shape: the app told you things it could not back. A
night's length that did not match the times above it. "YOUR USUAL · 15 MIN"
for a practice never done once. A readiness word that meant one thing on
screen and another in the notification about it. "Nova runs entirely on your
phone", with your own server configured. A Cloud sync switch with nothing
behind it. A greyed-out Pair button with no reason. Nine actions that failed
without a word.

Two things from this release were introduced inside it and caught before it
shipped. One claim an earlier draft of this entry made about a model's
quality was wrong about its cause, and is corrected below rather than
quietly dropped.

The largest single change is that your history can now be backed up and
restored, because until now deleting the app deleted it and no platform
backup held a copy.

### Fixed

- **A night's length did not match the times above it.** Fell asleep 00:07,
  woke 09:00, awake 0m, sleep length 8h 05m — 48 minutes unaccounted for.
  The times were the ring's first and last sleep record; the length added up
  only minutes labelled deep, light or REM. Unlabelled minutes were counted
  as neither sleep nor awake and simply vanished. Sleep length is now fell
  asleep to woke up minus awake minutes: unlabelled time the ring was still
  taking readings through is unstaged sleep, and time with no readings at
  all is not counted and is named. Twenty-eight call sites each worked the
  night out for themselves; they all read one answer now.
- **Upgrading from schema 4 or older never opened the database.** The
  migration created the ring-orders table with its current columns and then
  added three of them again, so `onUpgrade` threw "duplicate column name"
  and the app was dead on launch with every record intact and unreachable.
- **A planned practice claimed a length the app did not know.** "YOUR USUAL
  · 15 MIN" appeared for practices never done once, and My week's picker put
  a length beside every practice as though the plan set one. A length is now
  shown only when it is the person's own — three sessions, not one — or when
  the practice is timed, where it is a fact about the practice.
- **The notification and the widget used different readiness words.** A 68
  was "Balanced" on screen and "Steady" in the notification about the same
  reading, on different cut-offs. One set of words now, and the colour comes
  from the same function as the word so they cannot disagree. A score built
  from HRV with no night behind it reads as a partial read on all three
  surfaces instead of earning a verdict.
- **Health values were on the lock screen.** The ongoing notification
  carried heart rate, SpO₂ and HRV, and alerts name values; none set a
  lock-screen visibility and the foreground plugin defaults to public.
- **The session map fetched tiles before you asked.** Zoom-16 tiles of the
  live route went to OpenStreetMap from the moment a GPS session started,
  which tells a third party roughly where you are every few seconds. It
  waits for "Show map" now, and the privacy panel says what that tap does.
- **Tapping Save twice saved twice** — and popped twice, the second pop
  closing whatever screen had come up underneath.
- **Nova showed canned text as if she wrote it**, and "Ask Nova again"
  overwrote a real reflection with it on any error. Nothing becomes a
  reflection now unless Nova said it.
- **Your own AI server was sent your health data with none of Nova's
  instructions**, and an API key followed a changed address — the secret for
  one server went to whatever host was typed next. There is now one line
  before the first message to a server, naming both halves of what travels.
- **WalletConnect started at launch** on every non-Solana phone, opening
  relay connections and asking Reown's API whether to report on you, before
  anyone had been near the Wallet screen.
- **Android asked for "Allow all the time" location on every session.** The
  foreground service needs only "while using"; the extra permission bought
  nothing and is a common reason for Play Store rejection.
- **An overnight sync could drop stored sleep from the cache**, because the
  cache was saved from the sync's own history, which deliberately has no
  sleep in it.
- **Session minutes differed between four screens.** The summary excluded
  pauses; everything else counted end minus start. Three fifty-second
  sessions summed to "0m".
- **Nine actions failed without a word** — a ring already paired in system
  Bluetooth skipped setup, a failed rename showed the new name anyway, a
  snack-bar Retry did nothing once its screen had closed, Resume on a
  recovered session failed silently, "Allow" on the battery card hid it
  forever whether or not settings opened, Begin on one practice opened
  another, and an SDK that would not start left Pair greyed with no reason.
- **"Your normal" asked about questions it had never put** — three options,
  no values, for vitals Metrics had not asked about. It now says what it is,
  shows only what was asked, and shows the numbers behind it.
- **The sync log grew forever**, with the ring's MAC address in it and a
  hard-coded `/data/user/0/…` path. It keeps seven days and drops the
  address.
- **iPhone was promised a background service it has not got**, and alerts
  never asked for permission — the switches defaulted on and nothing
  arrived. GPS also stopped when the phone locked, because
  `allowBackgroundLocationUpdates` was set with no `location` background
  mode.
- **The iPhone app was named "Test Vyana"**, and its widget used another
  app's app group.
- **Smaller gaps from v1.1.5's items:** editing any month confirmed the
  latest period; a failed sync left "Reading last night…" until noon; a
  night the ring had measured was reported as "ring not worn"; charging
  never withdrew a standing out-of-reach alert and a stale "charging" muted
  alerts indefinitely; the scheduled battery alert ignored charging; and the
  pill said CONNECTING after the reconnect had already been called a
  failure.


- **A model smaller than Gemma could never install.** The download validator
  read `fileLength > 1500 * 1024 * 1024`, commented "Gemma models are
  typically > 1.5GB" — a floor written for one model and applied to all of
  them. A 614 MB bundle downloaded perfectly and was then deleted as corrupt,
  which from outside looked like the progress bar filling and the model
  simply never appearing. It now checks against the size each model is
  supposed to be, with 2% of slack; truncated files are still refused, and
  more precisely than before.
- **A phone short of memory now tries CPU before GPU.** Loading on the GPU
  path inflates well past the file's size, and on a 4 GB phone it does not
  fail politely: the low-memory killer took the app and the system launcher
  with it. A SIGKILL is not an exception, so the existing GPU→NPU fallback
  never ran. Phones with memory keep the previous order, and a phone whose
  RAM could not be measured keeps it too.
- **The model picker did not change what was downloaded.** It wrote the
  chosen model to one place and the downloader, validator, registrar and
  loader all read another, with nothing connecting them — so picking Qwen3
  1.7B put "Install Qwen3 1.7B · 977 MB" on the button and then fetched
  `gemma-4-E2B-it.litertlm`. Found by looking at the file on the phone while
  the screen said it was downloading the other one. There is one writer now,
  and changing the model re-registers and re-checks what is installed,
  because "installed" is a question about a particular file. The backend card
  above the picker also quoted one flat "2.6 GB" beside a row offering
  977 MB; it reads the chosen model.
- **Saving your profile wiped the training answer.** The editor rebuilt the
  whole profile from the five fields on screen and carried the rest over by
  hand. It carried the three cycle fields and missed `trainingFrequency`,
  which was added to the profile later — so every save silently dropped the
  one behaviour answer behind the personal resting-heart-rate band, and the
  band fell back to the clinical 60–100 with nothing said. Anyone whose
  gender is female walks straight from that save into the cycle sheet, so
  that is the path it always happened on. The editor copies from the stored
  profile now, which means a field added after it cannot be dropped by it
  again.
- **The profile accepted a height nobody has.** A mistyped 17 showed on the
  You row as "17 cm", sitting there looking like a measurement. Nothing
  computes from height, so nothing broke — it was just wrong in public.
  Height and weight are now held to a range the fields state, and Save greys
  out until they are, the way an out-of-range age already did.
- **An endpoint user could not reach the chat at all.** The Nova pill worked
  out readiness from the backend the user chose; the chat screen worked it out
  from `modelReady` alone. So with an endpoint set up and tested the pill said
  "Ask Nova" and the screen behind it offered a 2.6 GB download instead of a
  conversation — the endpoint could be configured and then never used. One
  function answers for both now. The chat's app bar also said "on-device"
  whatever the backend was, and the gate offered that download to someone
  whose endpoint was merely half filled in; both read the backend.
- **Nova in You said "On-device model · nothing leaves the phone"** whatever
  the user had chosen, so anyone pointing her at their own endpoint was told
  the opposite of what was happening. It reads the backend now, as does the
  footprint screen and the guide store's privacy line.
- **"Where is the audio model in settings" had no answer** — there was no
  voice row in You at all, only a card under Practice named after something
  else. There is one, and the voice-cue toggle says it stays silent until the
  voice is installed rather than promising sound it cannot make.
- **The footprint screen counted the voice and the listening model as one
  row.** With the voice never installed, `VOICE (VANI)` showed Whisper's
  74 MB — the right number against the wrong thing. They are two models doing
  opposite jobs and are now `LISTENING` and `SPEAKING`.
- **"Vani Voice" named both and downloaded one**, which is why installing it
  produced no audio and no explanation.
- **The install size was wrong.** It read "3.1 GB" against a 2,588,147,712
  byte file. Sizes come from measured byte counts now, so they cannot drift
  from the files they describe.
- **The store hard-coded "Gemma E2B"** rather than reading the model
  definition, so a build pointed at another model still said Gemma.

### Added

- **Your data: back up, restore, and where your history lives.** Deleting the
  app deleted everything, and neither Android nor iPhone tells an app it is
  being removed. One encrypted file now holds the whole vault — ring history,
  sessions, journal, meals, cycle, patterns, the weekly plan and Nova's
  conversations — with AES-256-GCM and a key from your passphrase through
  Argon2id. Vyana never stores the passphrase and says so once: without it
  the backup cannot be opened. Restore is offered on a phone with nothing on
  it, before profile setup, and again in You → Your data. A backup from a
  newer version says "Update Vyana first" rather than failing; a wrong
  passphrase and a damaged file are told apart, because they send you to
  different places. Weekly automatic backup is there and off by default.
- **Exports can be reached.** They were written to Application Support,
  which Files cannot see, and the only action was "Copy path" — the file
  existed and there was no way to get it. Every export now goes through the
  system sheet, and the saved-path panel gained a Share button so a sheet
  closed by accident does not mean exporting again.
- **"Not today" on a planned practice.** A planned practice stayed on Home
  until done or 22:00, and the only way to change it was editing My week,
  which changes it every week. It can now be stood down for today alone,
  with Undo, and the plan is untouched.
- **A night says when the ring recorded nothing.** Where minutes used to
  vanish, the breakdown says "Not recorded" and the sleep screen names the
  times.


- **Conversations are kept.** The chat lived in the chat screen's own state:
  leaving the screen dropped every word of it. It is now written to the local
  vault as it happens, and the chat's app bar opens **Conversations** — each
  row the question that opened it, the time, and which model answered. Opening
  one shows the transcript as it was on screen; it can be deleted on its own
  or all at once. Nothing leaves the phone, and You → Nova now counts them
  rather than listing only the models.
- **"New conversation", which the model is told about too.** The screen's
  messages and the model's own history were two records of one conversation
  and only one of them was ever cleared — leave the chat and come back and a
  fresh-looking greeting was answered by a model still carrying the previous
  conversation. Starting a new one now ends both.

A reopened conversation is for reading, and says so instead of offering a
"continue" that could not work: the whole context window is 1,024 tokens on
Android and 512 on iOS, shared between the system prompt, the DATA block of
the user's own numbers, the question and the reply — replaying a stored
conversation into that would cost the room the next answer needs.

### Changed

- **The vault moved to app-private storage.** It was under
  `Android/data/com.seeknirvana.vyana/files`, which is readable over USB and
  adb on every Android version. Ring history, journal and cycle days are
  app-private now; model and voice downloads stay where they were, since
  they are public weights and run to gigabytes. The move copies, verifies
  every byte, and keeps the old copy until a later launch has proved the new
  one.
- **Vyana is excluded from Google and iCloud backups**, which were taking
  the vault to a cloud nobody had opted into. Backing up is now something
  you do on purpose, with a passphrase only you hold.
- **Ordering a ring happens on the website.** The in-app checkout put the
  buyer's country and a free-text message into a public, permanent Solana
  memo while collecting no name, address or phone — an order could be paid
  for and undeliverable.
- **The baseline answers are renamed everywhere:** This is normal for me ·
  Keep flagging it · Ask me later. "It is a real signal" did not say what it
  does. Behaviour is unchanged.
- **Two unused Android permissions are gone**, along with the service one of
  them existed for. `SCHEDULE_EXACT_ALARM` is no longer declared by this
  app, though it remains in the merged manifest: the ring SDK declares it
  for itself, and forcing it out would leave a vendor blob calling
  `setExact` without it.
- **About and Privacy describe this release.** Several lines had stopped
  being true, and the connections that carry data outward — your own AI
  server, backups, exports, map tiles — were not all listed. The positioning
  is unchanged: no account, nothing uploaded to SeekNirvana servers, no sale
  of data, never a platform-owned dataset.
- **The Cloud sync row is gone.** It was a switch with no backend, and
  "not yet live" under a switch somebody has turned on is a thing they will
  reasonably forget they read.


- **One screen for Nova's model, in the order the choices happen.** The AI
  settings were three screens with overlapping jobs and five doors between
  them. Your AI is now the whole flow: where she thinks, then — only once
  "on this phone" is chosen — which model and its install, or the endpoint
  form; then her voice. The guide store is gone; it was built for a
  multi-guide world that never arrived and had become the place the model and
  voice downloads were parked.
- **The model picker, built — and then stood down to one model, because
  the second one cannot answer.** Qwen3 4B Instruct (2.7 GB) was never the
  smaller-phone option it was offered as: larger than Gemma, and more memory
  than these phones have. Qwen3 1.7B at int4 (977 MB) is the right size and
  downloads, validates and loads cleanly on a 4 GB phone — and then answers
  nothing, because the prompt never reaches it. The native prefill log shows
  378 characters going in and an empty user turn coming out:

        <|im_start|>user
        <|im_end|>

  Asked "What is 2 plus 2" it replied "Sure! I'm here to help with anything
  you need." Qwen3-0.6B did the same thing earlier in this release and was
  read as a model too small to be useful; it was never given the question
  either. On `.litertlm` the native LiteRT-LM applies the chat template, and
  under flutter_gemma 0.13.6 the Qwen3 one renders the message away — so no
  entry in the catalogue can work around it, and none should pretend to.

  There is no ungated small Gemma-family `.litertlm` to put there instead:
  Gemma3-1B-IT and Gemma2-2B-IT both answer 401 without a Hugging Face
  licence acceptance this app has no way to carry. flutter_gemma is at
  1.11.4 against our 0.13.6, so that upgrade is the route to a second model,
  re-tested against this same prefill log. The picker's plumbing stays; with
  one model the heading and the rows fold away, and a phone too small for
  Gemma is served by an endpoint, one tap away on the same screen.
- **The RAM warning sits on the model row it concerns**, with the phone's
  measured memory in it, instead of a banner above a screen that also serves
  people running no local model at all.
- **Nova's voice can arrive now, and speak when it does.** It had never been
  downloadable: the pinned list was empty, so v1.1.5 shipped a voice that
  could not be fetched. The four files are hosted on seeknirvana.com and
  pinned by SHA-256, checked after download and again before first load.
- **The voice would not have spoken even once the files were there.** The
  runtime was handed an espeak-ng directory and no lexicon, which is the one
  combination sherpa-onnx refuses: every sentence came back as an empty
  waveform. Kokoro is tokenised from the lexicon now, which is also 18 MB
  less to download — 341 MB, not the 355 MB the prompt used to quote.
- **Unpairing a ring stops the alerts about it.** Unpair and reset cleared
  the ring but not the notifications already handed to the OS, nor the
  flags that decide whether to warn about one — so "Nothing is reading you
  right now" arrived about a ring that had been removed. Both are cleared
  now.
- **The stale and out-of-range alerts stop arriving twice.** Each was both
  scheduled in advance and checked live, and the scheduled one never
  recorded that it had fired. One path each now: scheduled on iPhone,
  which has no background timer, and checked live on Android, which has a
  service that can see what is actually true.
- **Overnight alerts work from what is known, not what was true at
  bedtime.** The background service judged alerts from a snapshot only the
  app writes, so once your phone suspended Vyana the readings stopped
  moving: the battery never fell, the ring never went out of range, and a
  "charging" that was true when you plugged in muted every battery warning
  until morning. A snapshot older than half an hour is now treated as
  unknown rather than current — which lets the out-of-range alert fire and
  stops the others deciding from stale numbers. The 15% warning no longer
  fires between 22:00 and 07:00, when there is nothing to be done about it;
  the evening check that catches it in time still does.
- **Vyana stops claiming Android killed it when it did not.** The app read
  the background heartbeat from a cache it filled at launch, so the longer
  it stayed open the larger the gap appeared.
- **The background service stops being restarted every two seconds.** The
  connection poll reached it on every tick: re-checking notification
  permission — and re-asking anyone who had tapped "Don't allow" — reading
  whether the service was running, and resetting the twenty-minute
  heartbeat's timer before it could ever elapse. It is touched only when
  something it depends on actually changes now, and permission is asked
  once, at pairing.
- **Your data: back up, restore, and a plain word about where history
  lives.** Everything Vyana holds is on your phone, so deleting the app
  deletes it — and neither Android nor iPhone warns an app it is being
  removed, so there was never a moment to say so. You → Your data says it,
  and answers it: one encrypted file holding the vault, your settings and
  your meal photos, saved wherever you choose through the system sheet.
  Restoring asks for the passphrase and puts it all back. A new phone is
  offered the restore before anything else, and after thirty days the row
  quietly says how long it has been — in grey, with no notification.
  Without the passphrase a backup cannot be opened, by anyone, including
  us.
- **Pinned practices come first in their category.** With a few pins, the
  rail at the top became a scroll hunt and the list below still showed every
  practice in catalogue order with your pinned ones mixed in — so finding one
  you had deliberately marked meant scrolling past the ones you hadn't. Each
  category now leads with PINNED, in your own pin order, then ALL. Nothing
  appears twice, and searching stays one flat list.
- **Two labels in Wallet stop pretending to be buttons.** The currency beside
  your address and a row's status badge rippled under a finger and did
  nothing. They are text, and are drawn as text now.
- **Android no longer copies your health data to Google Drive.** The manifest
  set no backup attribute, and Android's default is on — so the vault, with
  ring history, journal entries and cycle days, could be uploaded to your
  Drive. Nobody chose that, it contradicts "on this phone only", and on the
  14 Nov reinstall nothing came back from it anyway. Cloud backup is off and
  every data domain excluded; a phone-to-phone transfer is still allowed,
  because that never leaves your own hands.
- **Buying a ring happens on seeknirvana.com now, on every phone.** The
  in-app checkout wrote your shipping country and a free-text message into
  the Solana memo — public and permanent, and where people reasonably typed
  their address — while collecting no name, address or phone, so an order
  could be paid for and undeliverable. The website already takes card and
  USDC on Solana or Base and asks for everything needed, privately. Orders
  placed before this release stay under Your orders; the app no longer
  creates any.
- **Ring setup no longer offers to erase your ring by default.** "Erase what
  the ring stored" arrived switched on, with the main button reading "Wipe
  ring data", so a first pairing erased the readings held on the ring itself
  — which after a reinstall is the only copy of them left. It starts off now,
  and switches on only when you are replacing a different ring, which is the
  case it was meant for. Its caption said Vyana would "start fresh from your
  first sync"; the sync had already happened.
- **A ring that will not take a name no longer traps setup on its first
  step.** The step decided whether the rename had worked by looking for the
  word "failed" in a status line, so a failure worded any other way read as
  success — and a ring that was merely out of range walked straight past the
  step without renaming anything. The rename reports its own result now, the
  reason appears under the field, and because setup cannot be backed out of
  there is a "Skip, keep current name".
- **She says the numbers.** Kokoro has no lexicon entry for any digit, and a
  word it cannot find is skipped rather than mispronounced, so every figure
  came out as a hole in the sentence: "Halfway. 5 minutes." was spoken as
  "Halfway. minutes.", and "Your HRV is 48 milliseconds" as "Your HRV is
  milliseconds". A cue whose only content is the number said nothing at all.
  Numbers become words now, at the one point text turns into speech.
- **She can say "Vyana".** A word the lexicon doesn't carry is skipped
  silently, and the lexicon carried neither our name nor most of our
  catalogue: "Try the Nadi Shodhana pranayama for seven cycles" would have
  spoken as "Try the for seven cycles". Twenty-three entries added — the
  product names, the Sanskrit practice names, breathwork, physiotherapy,
  padel, HIIT, and HRV, ECG and BPM as spoken letters.

- **The chat's app bar plus no longer opens the AI settings.** It was a
  leftover from the guide library and the fourth way into a screen You already
  offers twice; it opens Conversations now, where starting a new one also
  lives.
- **A size under a megabyte reads in kilobytes.** The footprint screen
  rounded everything to megabytes, so the stored conversations would have read
  "0 MB" — which is not nothing, and is the sort of number that gets believed.

### Known

- Nothing in this release has been run on a phone. Everything above was
  checked by test and by reading the built APK; the fixes that need a night,
  a walk or a ring are listed as unverified in the handover and stay there
  until a device confirms them.
- PRANA rings are still not discovered on Android by this app, while an
  iPhone sees them. The ring SDK's scanner rejects a device whose cached
  name is empty and requires one of five manufacturer prefixes; a patch
  exists and is deliberately not in this release, because it has not been
  tested against a real ring.
- Gemma E2B wants 6 GB of memory and is the only on-device model this
  release ships. On a smaller phone the endpoint is the honest answer, and
  the screen says so on the row that offers the download. A second, smaller
  model waits on the flutter_gemma upgrade described above.

## v1.1.5 — 2026-11-13 · Last night, the day's shape, and Nova with her eyes open

The 13 Nov handover in full: five bugs that made the app misread its own
data, nine that made it confusing, and four changes. One commit per item.

### Added

- **Nova's own voice (#42).** Nova spoke through the phone's system
  text-to-speech, which is built for screen reading. She now speaks with
  Kokoro (Apache 2.0) run on the phone through sherpa-onnx (Apache 2.0),
  installed in the same step as Nova herself. Every file is fetched only
  from our own HTTPS host, pinned by SHA-256 and verified after download
  and again before first load. Never a cloud voice: every reply would
  otherwise leave the phone. *Corrected in v1.1.7 (#98): no system-voice
  fallback shipped. When the voice is missing, cues show as text and Nova
  does not speak; v1.1.7 asks once to download the voice instead.*
- **The suggestion changes through the day (#45).** One card, in one
  place, chosen by the moment: the morning keeps its four-minute practice,
  the afternoon suggests something you actually do ("YOUR USUAL · 32 MIN",
  from a pin that fits the intent, then your history, then a mindfulness
  practice), and the evening winds down on a rotation. Home and the
  Practice tab read the same rule, so they can never disagree.
- **My week (#46).** An optional weekly plan: up to three practices a day,
  from the whole catalogue, set in You. Every day starts empty and with no
  plan nothing changes anywhere. On a planned day the card shows the first
  one not yet done; low readiness offers a gentler alternative rather than
  swapping silently; "Remind me" is off by default.
- **Nova can see your data (#51).** Asked why last night's score was
  missing, Nova used to answer "let's focus on today" — she was sent the
  typed text and nothing else, for no privacy reason, since model and data
  are both on this phone. Every message now carries a compact data block
  (last night and why it is missing, yesterday, today against your
  baselines, sync, battery, today's plan, patterns, anything concerning),
  and a question about a past day or range adds a look-up for that message.
  Her instructions were rewritten to answer the question first and to say
  plainly when the data does not show something.
- **iOS background sync (#47).** `bluetooth-central` keeps the ring
  connection alive when Vyana is backgrounded, and the evening battery
  check is handed to the OS in advance like the stale-sync and
  out-of-reach alerts. *Core Bluetooth state restoration belongs in the
  ring SDK; `docs/ios-background.md` has what it needs. Until it lands,
  keep "syncs in the background" out of the iOS listing.*
- **Diagnostics (You → About).** Every background heartbeat with its gaps,
  the service and battery-exemption state, the last sync, when the battery
  was actually read, why last night is missing, and the raw SDK device
  type.

### Fixed

- **Home said "Depleted" before last night had arrived (#36).** At launch
  the app is still reconnecting, so for the first minutes of every morning
  readiness fell back to HRV alone and that number was given a quality
  word — a verdict about a night nobody had seen. A paired ring before
  noon now waits: grey arc, no number, no word, "READING LAST NIGHT…".
  The HRV-only score takes over only once the retries are spent, and is
  never a verdict. Why a night is missing is recorded too, for Nova.
- **"Did your period end on …?" never went away (#34).** The calendar only
  added and removed days, so correcting the dates was never recorded as an
  answer, and the proposed day could fall *inside* the run. Editing the
  dates is now the answer, and the question always names a day that can be
  confirmed.
- **A vital with no reading today went blank (#40).** The row showed "—"
  and "No reading yet" even with a reading from yesterday. It now shows
  the last value in grey with its day. Stress, blood oxygen, temperature,
  glucose, blood pressure and sleep also stopped passing an older reading
  off as today's.
- **Alerts only arrived when the app was opened (#44).** The watch was a
  `dataSync` service, which Android 15 stops after six hours — it could
  never last a night. It is a `connectedDevice` service now, the alerts
  run in the service isolate instead of waiting for the UI isolate to
  wake, a battery reading older than 30 minutes decides nothing, and an
  evening check catches a battery that will not last the night.
- **Changing gender to female never offered cycle tracking (#35).** The
  offer waited for an age it did not need, and opened above the editor
  that had just set the gender, which closed it again. It is offered by
  the editor itself, and asks one optional question so predictions work
  from day one.
- **The ring screen (#37, #49).** "Last synced 06:41" is true the moment
  it opens, "Unpair this PRANA ring…" no longer sits under the heading,
  the ring photo is the size the mock draws, and the title is no longer
  "Ring ring" — the SDK reports a device *category* there, not a model.
- **Practice "Recent" (#38)** is text again rather than three buttons, and
  **Cycle (#41)** sits under Movement instead of past everything.
- **Glucose (#39)** shows the typical range across a day rather than the
  clinical fasting range, and takes no verdict colour: it is a ring
  estimate, not a blood test.
- **The battery pill shows the ring on its charger (#43)**, and suppresses
  the low-battery and out-of-reach alerts while it is there.
- **The CONNECT pill answers the tap (#48).** It used to fire a reconnect
  and change nothing on screen. It now shows the attempt, waits for it,
  and says so when the ring is out of reach.
- **"This week" resets every Monday (#50).** The card and Your practice
  show the last seven days ending today, the same window as Metrics' 7D.

### Changed

- One assistant, one model: the unused Luna, Maya, Aran, Ravi and Tara
  persona definitions are gone.

## v1.1.4 — 2026-10-21 · The mark as drawn, the ring photo, a readable week

Brand and asset work from the Vyana 2.0 handover that the v1.1.3 pass
missed, plus a second look at the This week chart.

### Added

- **The ring photo on the ring screen (mock 16a).** The transparent
  cut-out `assets/ring_images/ring_inside.png` is in the repo at last, so
  the ring that floats between the status panel and the paired card
  renders instead of leaving the slot empty. The layout has been waiting
  for this file since v1.1.3.

### Fixed

- **The splash drew the icon's dark tile as a square.**
  `assets/splash_logo.png` was the opaque iOS export, so the pre-12 splash
  showed a `#0C211D` square against the `#071211` background rather than
  the mark alone. It is now the handover's transparent `vyana_logo.png`,
  which is what that file was exported for.
- **Brand sources come from the handover exports.** The Android 12 splash
  and the adaptive launcher foreground were derived from the opaque tile
  by `scripts/build-brand-assets.py`, which estimates the tile's
  background per row and feathers an alpha out of it. The handover ships
  both vector-derived at the sizes the tooling wants (1152px and 432px),
  so they are used directly. The launcher's opaque tile moves to its own
  `assets/app_icon.png`, leaving `assets/logo.png` as the transparent
  in-app mark the app actually draws.
- **This week's chart was too small to read (mock 6a).** The bars and the
  day letters shared one 40px box, which left about 19px of bar — a
  mid-week day came out a 9px nub — and the whole bar was clipped as a
  single shape, so a day holding two practices read as one block. The bar
  row now owns 30px, the letters sit under it at 9px, each practice is its
  own 2px-radius segment with a 1.5px gap and the largest at the bottom,
  and a day with nothing done is a 3px hairline.

## v1.1.3 — 2026-10-21 · Background alerts, honest ranges, targets

The 9 Oct handover reopened the backlog after v1.1.2: sixteen bugs found
on 6 Oct and six changes. This release works through all of them.

### Added

- **Optional target on count-up practices (§5).** A goal, not a length —
  the session still counts up and only you end it. 15 / 30 / 45 / 60 min,
  plus 1 / 3 / 5 / 10 km on GPS practices, Custom either way, remembered
  per practice and offered pre-set with a clear ×. Movement gets a spoken
  cue at halfway and on arrival; mindfulness and wellness get a soft bell
  only, since a voice is the thing they were avoiding. The summary reads
  "Target 30 min · reached", or "· 24 of 30 min" when it was not.
- **"On my own" (§5).** Guided / On my own above Start on the fifteen
  practices where the guidance is optional. No voice, pacer, orb or
  audio; the ring mode, its samples and the summary are unchanged, so
  the session still measures what the practice did. Remembered per
  practice. A suggestion from Home always opens Guided.
- **This week, and Your week / month (§5).** A card on Practice under
  Recent, and a screen behind it: Week · Month, period arrows that stop
  at the current period, SESSIONS · TIME · DAYS, stacked bars by day or
  calendar week with a segment per practice in its pin-slot hue, By
  practice rows opening that practice's history, Mindful and HRV cards,
  and a Patterns row. Replaces Weekly Insights (`29`).
- **The new Vyana mark** — a drop inside an open gold ring — on the
  launcher icon, the splash and the app icon, on both platforms.
- **End a session without saving (`28`).** A quiet Discard beside End &
  save, with a confirmation; anything under a minute asks before saving.
- **"Still asleep after 07:02?" (`14(d)`).** The one correction the app
  offers for a night the ring ended at a brief waking.

### Fixed

- **`21` Background alerts and reconnect still did not work** — bugs 6
  and 18 had regressed, for three separate reasons. The scheduled alerts
  use `zonedSchedule`, but the manifest declared neither receiver
  flutter_local_notifications needs, so they could never fire. The
  foreground service required a live connection, so the moment the ring
  dropped, the service whose job is to reconnect it was stopped. And the
  on-by-default from v1.1.2 could not reach anyone who already had a
  saved `false` — that is, every user who reported it.
- **`19` Overnight syncs cut the night short.** With the service on all
  night, a sleep-data request mid-night appears to make the ring close
  its open sleep record. Between your own bedtime and wake time the
  periodic sync no longer asks for sleep; the night is fetched on the
  first sync after you wake.
- **`22` Readiness and sleep reset at midnight.** Every daily value was
  keyed to the calendar date, so at 00:00 last night's sleep belonged to
  yesterday and the new day had no night: Sleep read "Not recorded" and
  readiness fell back to a handful of HRV samples on a fixed scale,
  where one high reading gave 100. The day now turns over at wake.
- **`23` Values that were "too good" were flagged red.** 9h 30m of
  sleep, an HRV above 90, SpO₂ 99% and an athlete's resting 48 all read
  rose with "OUTSIDE". Each range now carries the direction that is
  actually a problem, and the caption says ABOVE or BELOW. Resting HR
  under 40 bpm is amber and explained, never silently personalised.
- **`24` Stress had a "Take a new reading" button** that asked the ring
  for a measurement the page never showed. Removed, and replaced with
  one line saying where the number comes from.
- **`25` A spot reading still looked like a failure** on HRV and heart
  rate, whose hero is the day's value. The hero is now captioned
  "Overnight" or "Resting", with the reading just taken on its own line.
  A measurement that captured nothing says so instead of "Saved".
- **`26` There was no manual sync** outside the stale banner. Sync now
  sits on the ring screen and at the top of You → Ring. The ring screen
  also gains the 2 × 2 info grid, rename beside the name, and "PRANA
  rings near me"; Manage ring opens it directly.
- **`27` Gym's "How it works"** described only the sets mode, although
  Start and end is the default. The steps follow the switch.
- **`29` Weekly Insights was mostly fake data** — a fixed sentence about
  Zone-2 runs, an HRV trend that was always 48→58 ms, 40 calm minutes
  every week — shown to real users as their own. `WeeklySeed` and
  `HomeSeed` are deleted, so nothing can fall back to them again.
- **`30` Practice said "Suggested today"** even after the intent was
  confirmed, which read as "your status is only a suggestion".
- **`31` The ring screen showed "RSSI 0" while connected.** A connected
  ring advertises nothing, so 0 meant "no reading", not a full signal.
- **`32` A 40-second session showed as "0m"**, and one that crossed
  midnight landed on the previous day in Done today.
- **`33` Downhill Skiing and Snowboarding promised "runs"** nothing can
  count. Copy only; tracking is unchanged.
- **`5` The splash mark was cropped on Android 12+**, and would have
  been again with the new art: the mark fills 66% of its tile and the
  mask is a circle two-thirds of the canvas. `scripts/build-brand-assets.py`
  cuts the mark out and re-centres it inside the central 62%, for the
  splash and for the adaptive launcher foreground.

### Changed

- **Perform is orange** `#F5923A` (soft `#F9B97E`), was `#E3A448` /
  `#F2C676`. Gold is reserved for brand moments and ring sync states.

### Known limitations

- **`20` Sleep starts when the ring sees you settle, not when you fall
  asleep.** Checked against the 25 nights of real cached history: every
  one opens with a *light sleep* stage and not one opens awake, so this
  ring does not separate time in bed from time asleep, and inferring an
  onset from heart rate would be inventing a number. The Sleep detail
  says so. The code handles the other case if a future ring labels it.
- **Scanning while a ring is paired stays blocked** until someone
  confirms on hardware that it does not disturb the connection or a
  sync; the SDK may only handle one ring at a time.
  `kScanWhilePairedVerified` is the only switch.
- **The ring photo on the ring screen** needs
  `assets/ring_images/ring_inside.png` (a transparent cut-out). The
  layout is in place and renders nothing until that file is added.
- **Live RSSI** is still the scan-time value: the pinned SDK (v0.2.7)
  exposes no read on a connected device, so an unknown signal shows "—".

## v1.1.2 — 2026-10-03 · Honest numbers, personal normals, cycle tracking

The updated 2.0 handover (28 Sep) replaced its spec with a backlog of 14 open
bugs, 5 screen changes and 2 new features. This release works through all of
them.

### Added

- **Personal baselines (§14).** Every verdict used to be a fixed population
  rule, so a 5h 40m sleeper or a naturally low-HRV body read as permanently
  short-slept or stressed however they felt. For the first 14 days the base is
  a typical adult (`−17 vs typical 55`) behind a "Learning your normal ·
  DAY n OF 14" strip; after that it is the user's own 30-day average
  (`+2 vs base 36`). When a vital sits outside its typical range on ≥10 of the
  last 14 days *and* holds steady, Nova asks once — about the feeling, never
  the number — and only an answer that says "this is fine" adopts the personal
  range. "Mostly rested" also moves the sleep score's duration target to the
  user's own 14-night median (floored at 6 h). Answers are editable in
  You → Your normal. SpO₂ below 92%, an irregular rhythm and a heart rate more
  than 20 bpm over band are never personalised.
- **Cycle tracking (§14b).** Opt-in, on-device, offered once after the profile
  is saved with a female gender; the Cycle row and section exist only while
  that holds, and switching away keeps the logged days. One tap marks day 1;
  period length is recorded rather than assumed ("Period ended"), with a
  single "Did your period end on 12 Sep?" prompt two days after the expected
  end so it never interrupts a longer period. A swipeable month calendar makes
  correcting any day one tap, and states the count behind every average.
  Pregnancy mode shows week, trimester and a 40-week bar, and pauses the
  personal base. Once two cycles exist, resting HR, HRV, temperature and
  stress compare against the same *phase*. New cycle mauve `#C58BB0`, used
  only on cycle marks.
- **Named sports.** Downhill Skiing, Cross-country Skiing, Snowboarding, Ice
  Skating, Ice Hockey, Padel, Squash, Table Tennis, Volleyball, Hockey,
  Boxing / Martial Arts, Surfing and Kayaking / SUP, plus **Sauna & Cold
  Plunge** and **Sauna & Swim** as single sessions with no taps between
  rounds. Mapped to the SDK's real modes where they exist (table tennis,
  volleyball, kayak, skating) rather than defaulting everything to free mode.
- **Add your own sport**, with one question — "Where do you do it?" — a glyph
  picker, its own history and pinning. **Catalogue search** across all three
  categories, falling back to "Add '{query}' as your own sport".
- **Done today** on Home: today's finished sessions under the suggested card,
  each opening its saved summary. The suggestion's play button becomes a grey
  tick once it has been done.
- **Gym, two modes** (replacing "Strength Training", same id so history
  carries over): "Start and end" by default, or "Track sets & rest".
- **Past sessions are openable** — from the Practice header, the new Recent
  row, a pin's history, or any history row — rendered from stored data rather
  than memory, with **The morning after** (next-morning HRV and that night's
  sleep against base) and Delete session.

### Fixed

- **`11` Resting HR was the latest live heart rate** — 137 bpm after a run,
  judged against the resting band and feeding both readiness and the health
  alert. It is now one value per day: the lowest sustained five-minute average
  inside last night's sleep window, or the lowest daytime average excluding
  every session and the 30 minutes after it.
- **`16` Home's HRV was the latest spot reading** on fixed cut-offs, so the
  arrow and the verdict could disagree. Home and readiness now use overnight
  HRV, and the verdict comes from the same base as the arrow.
- **`7` Stress was judged on a fixed HRV scale** identical for everyone. It is
  now deviation from the user's own HRV range, falling back to the population
  scale until a baseline exists.
- **`14` Missing and partial nights were treated as real sleep.** Only a night
  whose sleep day is today counts; otherwise the Sleep card reads "Not
  recorded" and readiness falls back to HRV with the score line saying so. A
  night counts as incomplete only when both things are true — too little sleep
  was recorded *and* the ring reported nothing afterwards, which is what a
  flat battery or a removed ring looks like — and is then excluded from
  averages, bases and the §14 questions. (A first cut of this rule also
  demanded a trailing `awake` stage; the ring emits one on barely a fifth of
  nights, so 21 of 25 real nights were being written off. Caught on device.)
- **`17` Morning sync showed old values with no sign new data was coming.**
  Mid-sync the Sleep card says "Getting last night…", a sync that returns
  without today's night retries at 3, 10 and 30 minutes, and the event log
  records whether the ring produced one.
- **`12` The chosen length never reached the session**, so a suggested
  3-minute breathwork counted up forever. Timed practices now count down with
  a ring on the orb, end on a soft bell and haptic, and offer Finish or Keep
  going — with a notification scheduled at start, for a locked phone. Movement
  gets no preset length, and untimed rows stop advertising "35 min".
- **`13` Outdoor sessions stopped in a pocket and were then lost.** GPS runs
  under a location foreground service with background permission; fixes over
  20 m accuracy are dropped; elevation is a moving median counting only climbs
  over 3 m; session steps are recorded; the clock is wall-time so suspension
  costs nothing; and a session the system killed is offered back on Home as
  Resume / End it, closed at the last captured moment.
- **`18` The ring didn't reconnect in the background.** The foreground service
  is on by default whenever a ring is paired and restarts after a reboot;
  reconnect tries a direct connect by address before paying for a scan; and
  the backoff resets when Bluetooth returns or the app is opened. If Android's
  battery settings killed Vyana and cost data, Home says so once, with Allow
  or Not now.
- **`6` Alerts only fired while the app was open.** Alerts are evaluated on
  every background heartbeat, and the two elapsed-time alerts — 24-hour stale
  ring, two hours out of reach — are now handed to the OS so they arrive with
  the app dead, on both platforms.
- **`15` "Take a new reading" looked like it did nothing.** The screen updates
  live, and the result stays on the button: "New reading · 36.4 °C · 09:31",
  or "Couldn't get a clean reading" — which used to look identical to success.
- **`8` Journal entries couldn't be edited**, so a mistranscription was
  permanent unless deleted and re-dictated, losing the timestamp the pattern
  engine joins on. Entries and meals are now editable, patterns recompute, and
  Nova's reflection can be re-asked rather than silently left stale.
- **`10` Finished sessions couldn't be found again**, and "Readiness impact
  +3 expected" was a formula over duration and category presented as a
  finding. The invented number is gone; sessions are findable and openable.
- **`9` Chakra points were still shown** after rewards were removed — the
  session summary, the wallet row and the hard-coded balance.
- **`5` The splash mark was cropped on Android 12+**, where the icon is masked
  to a circle two-thirds of the canvas.
- **Forgotten sessions**: a session nobody ended now says so — after heart
  rate has been near resting for 20 minutes, or twice the expected length for
  a still practice — offering "End at 12:40", back-dated so the forgotten
  stretch isn't counted.
- **Pattern evidence** now shows the non-matching dreams of the window and a
  per-row delta against a stated baseline, instead of leaving the percentage
  to be derived.
- **Intent pre-set** no longer sticks on Recover when ring data arrives after
  the first build.

- **Readiness is computed in one place.** Home's score and the Metrics chart
  reached it differently — the chart averaged every HRV reading in the day,
  including daytime spot measurements, while Home used the overnight window —
  so the big number and today's point on the chart could disagree. The chart
  also counted truncated nights, which dragged down the very average Home
  compares against. Both now share one function and skip incomplete nights.
  Readiness remains deliberately about today: last night's sleep score at 65%
  and that night's HRV at 35%, not accumulated sleep debt.

### Changed

- Practice screens drop the meta chips, the "What Vyana tracks" chips and the
  coaching panel — they described the app, not the practice. "How it works"
  collapses once a practice has been done, and the icon takes its pin-slot hue
  rather than a per-activity accent, which broke the colour rule.
- Treadmill Run → **Treadmill Walk / Run** (id unchanged).
- Database schema 8 → 10: `CycleDays`, `UserActivities`, and pattern
  counter-evidence plus baseline.

### Known gaps

- Bug 6's fourth item — a WorkManager / BGAppRefreshTask periodic task — is
  **not** implemented. The two alerts it was meant to drive are now OS-
  scheduled instead, which delivers them with the app dead and needs no
  background isolate (one would have no Bluetooth connection to inspect in any
  case). Low battery still needs a live reading, so it fires only while the
  app or the service is running.
- §15's open questions are unchanged: typical-adult base values still use each
  range's midpoint for want of an age/sex norm source, and rounds inside the
  sauna combos are not inferred from the HR trace.

## v1.1.1 — 2026-09-20 · Ring state you can act on

### Fixed

- **Home ring pill on a phone the ring has never synced to** showed a cached
  battery % with no way to sync. A paired ring with no sync on this phone is
  now *stale*: the pill reads **SYNC** and the "Today is missing" banner
  offers Sync now. Once a reconnect attempt has actually failed since launch
  the ring is *disconnected*: the pill reads **CONNECT** and the banner offers
  Reconnect — no more battery number for a ring the phone hasn't spoken to.
- **SYNC with a dropped link** used to say "Updating your health data…" and
  then do nothing. It now reaches for the ring first, syncs on success, and
  says "Ring not in reach" with a Retry when it can't.
- **Ring alerts never fired across launches.** The two-hour offline clock and
  the low-battery episode lived in memory and reset every restart; both are
  now persisted (`vyana.ring.alert.*`), so "Nothing is reading you right now"
  fires after two hours out of reach regardless of relaunches and the
  ≤15 % battery alert repeats at most every 12 h. The "not synced since …"
  push no longer fires for a ring that has never synced here (the pill and
  banner cover that).
- **Intent pre-set stuck on Recover** even with a high readiness score. The
  first pre-set ran before the ring cache hydrated (no score → Recover) and the
  "recompute when data lands" hook compared the controller to itself. An
  unconfirmed pre-set is now re-derived whenever the readiness score changes;
  a confirmed choice is never overwritten.
- **Metric card verdicts** ("Recovered", "Balanced") wrapped to two lines on
  narrower phones; they now scale to a single line at normal text size and
  wrap only when the system text scale is above 1.25×.

### Docs

- README refreshed for the 2.0 layout (five tabs, Nova, Metrics, patterns).

## v1.1.0 — 2026-09-19 · Vyana 2.0 (Home · Metrics · Practice · Journal · You)

### Changed

- **Five tabs**: Home · Metrics · Practice · Journal · You. The Guides tab is
  gone; **Nova is a pill above the nav on every screen** (Ask Nova / Install
  private AI guide · 1.1 GB / Installing … %), opening her chat as a pushed
  screen.
- **Home** is one read: ring-status eyebrow + battery pill, a 104px readiness
  arc with the state word, one sentence that follows the chosen intent, three
  fixed metric cards (HRV · Sleep · Resting HR), the **intent row** (Recover /
  Perform / Settle, pre-set from your weekday history) and one suggested
  practice. Stale / offline rings get an inline Sync now / Reconnect banner.
- **Metrics** (new tab, replaces "Health metrics") owns the time axis: 7D /
  30D / 90D readiness chart with your average, Movement · TODAY with window
  averages, every vital against its reference window *and* your own baseline
  (`+11 vs base 54` · `TYPICAL 21–90 MS`), peak badges, an ECG section, and a
  quiet "Export reports → IN YOU" line.
- **Practice**: intent chip + readiness eyebrow, the same suggested practice,
  a horizontal rail of **pinned practices** (colour per pin slot, Edit mode,
  `SUN 32M · 129BPM` metadata), and the catalogue with Movement first.
- **Journal** is one day-grouped timeline of entries and meals; wake capture
  leads with a filled mic; tags are tappable filters; a search sheet combines
  text, tags and a date scope; Nova's reflections are stored and shown inset.
- **You**: ring group trimmed to device management (routine vs destructive),
  Sync row folds interval + Android background service, Notifications row
  (Ring & data / Health alerts on, Nudges off), Nova footprint row, "How often
  do you train?" → personal resting-HR band, and a Your data export group.

### Added

- `Patterns` table + engine: Nova joins journal tags to sleep nights and
  sessions to next-day HRV, persists findings with a holding → weakening →
  ended lifecycle, shows one card per surface, the evidence on tap, and the
  full history on Weekly Insights.
- Reference ranges for sleep (7–9 h) and resting HR (band by training
  frequency, clinical 60–100 when unanswered) in `vitals_quality.dart`.
- **Lucid Dreaming** (Mindfulness, 14 min) — finishing it arms the next
  morning's wake capture ("Did you catch it?").
- Push alerts for ring offline / stale 24h / low battery (once at 15%) and
  health alerts; retest control on vital reports gated on the ring's own
  start-measurement flag.
- Health report (CSV), journal (JSON) and full archive exports.

- **Nova is the only guide** — one model, one persona covering sleep, dreams,
  breath, movement and nutrition; the store installs Nova alone. Model size is
  stated once (`kGuideModelSizeLabel`, 3.1 GB) everywhere.
- **Practice pins** reorder by press-and-hold in Edit mode; suggested practices
  are always four minutes or less and open the activity screen at that length.
- **Exports** are grouped with sub-options: Health (summary per day, every
  vital reading, sleep nights, ECG) and Journal (all, dreams, reflections,
  ideas, meals), each for a 7D / 30D / 90D / ALL period; Metrics and Journal
  deep-link to their own section.
- **Type floors**: no caption below 12sp, mono eyebrows ≥ 11.5, list rows
  ≥ 48dp; at large text sizes the nav, Home metric cards, intent chips and
  Practice status wrap or stack instead of clipping.
- Splash shows the mark on the app background (no tile); the logo tile is a
  solid dark square. The ring store shows two square product shots.
- Readiness middle band is amber, not grey; state words are Ready · Balanced ·
  Depleted. The pre-set intent chip is dashed until confirmed.
- About and Privacy screens re-checked against the code: removed claims for
  features that do not exist (weather push, notification forwarding, OTA),
  listed the real outbound connections, and marked cloud sync as not yet live.

### Fixed

- The three Home signals no longer change identity day to day (fixed slots).
- Sleep no longer renders HRV's "Well recovered" string.
- Home's fixed-height hero replaced with gap-based flex so long strings wrap
  instead of overlapping.
- ECG Record is gated on `isSupportRealTimeECG` / `isSupportECGDiagnosis`.
- Ring onboarding no longer crashes when Home's "Pair now" panel is removed by
  the connection it started (navigator captured before the context dies).
- Journal tab rendered blank (unbounded `stretch` Row inside a ListView).
- Peak badges (`30-DAY HIGH`) require five prior days, not three readings.
- The Nova pill is opaque and clear of the nav; it no longer covers the last
  card at the end of a scroll.

## v1.0.5 — 2026-08-20

### Added

- **Ring onboarding** after first pair — a four-step wizard to name the ring,
  turn on vitals monitoring, optionally wipe previous on-ring health data
  (skippable for a new ring), and enable the always-on Android foreground
  service that keeps BLE alive in the background.
- **Ring sync interval** on the You tab — configurable app-side history fetch
  (5–60 minutes, default 20) independent of the ring's own monitoring cadence.
- **Explicit health monitoring** — ring-side periodic checks are no longer
  auto-applied; you set them during onboarding or later from You.
- **Background sync heartbeat** — Android foreground service isolate ticks the
  main isolate so history is pulled while the app is backgrounded.
- **Reconnect backoff** — passive BLE retries grow exponentially when the ring
  is out of range; user-driven reconnects still retry immediately.
- Home header shows live ring status: connected, syncing, or offline and
  reconnecting.
- **ECG results & local history** — every 60-second recording (the full
  ~15k-sample waveform + metrics) is now saved on-device and browsable from a new
  ECG screen, ready for future A-Fib/V-Fib analysis. Post-ECG detail is richer: a
  clear atrial-fibrillation banner, a plain-language QRS explanation, and extra
  HRV-derived indices (stress, body load, vitality, autonomic balance, breathing)
  shown in a tidy grid.

### Changed

- You-tab settings: health monitoring, sync interval, and foreground-service
  rows with current values; data wipe during onboarding is optional.
- UI polish — icon badges, card gradients, icon colors, onboarding, and
  settings consistency; refreshed homescreen type and ring status indicator.

### Fixed

- **ECG "Result" showed nothing** — undiagnosed or noisy readings (including a
  valid heart rate and the AF flag) were discarded; results now always surface
  and persist.
- **Stress history** — the Stress metric plotted only the latest value; it now
  shows a full trend derived from HRV history, like every other vital.

## v1.0.4 — 2026-07-06

### Added

- **Calm redesign** — every screen retuned for mindfulness. The palette softens
  to sage/twilight neutrals with de-saturated vital hues; Home is now number-free
  (a slow **breathing orb** and worded state replace the numeric readiness ring)
  and all scores, tiles, charts, and insights live one tap away on the new
  **"Your numbers"** screen (readiness with drivers, vitals grid, movement stats,
  AI insights, and doorways to sleep, weekly patterns, and the data log).
- **Live outdoor sessions with a real map** — GPS runs/walks/rides now show an
  OpenStreetMap route map (pure Dart, no Google services, dark-mode tinted) with
  a live position marker, follow/recenter, live + average **pace**, elevation
  gain, and heart rate with zone bar on one screen.
- **Spoken 10-minute splits** — during movement sessions Vyana speaks time,
  distance, pace, heart rate + zone, and elevation gain every 10 minutes (as the
  practice catalog promised), plus a callout at **every completed kilometre**
  with average pace. Trail runs get steep-climb and descent-care cues; indoor
  and strength sessions get zone-matched encouragement.
- **Meal logging polish** — a proper photo flow: large capture card with camera
  or library, change/remove overlay chips, meal-type pills with icons
  (breakfast/lunch/dinner/snack/hydration), photo-banner meal cards in the
  journal, a detail sheet with pinch-to-zoom **full-screen photo viewer**, and
  the ability to remove meals (photo file cleaned up) and journal entries.

### Fixed

- **GPS on Android 12+** — location permissions were declared with
  `maxSdkVersion="30"` (a BLE-scanning legacy), so modern devices — including
  every Solana Seeker — could never grant location and outdoor sessions recorded
  no route, pace, or elevation. Permissions are now declared for all versions.
- Live session screens show a clear "Location is off" panel with a settings
  shortcut when permission is declined; heart rate keeps recording regardless.

## v1.0.3 — 2026-06-30

### Added

- **Monitor all vitals** — a one-tap check-in on Home that reads every supported
  vital in turn (heart rate, SpO₂, temperature, HRV, blood pressure, and more —
  ECG excluded), auto-reconnecting to the ring first if needed, then syncs so the
  results land on the phone. Set the phone aside and get a **notification** when
  it's done. Also triggerable from the home-screen widget.
- **State-of-being homepage** — Home now leads with a single "How you're being"
  card that combines the readiness ring and worded state into one clear signal
  (no more duplicate "Steady"), felt signal chips, a horizontally-scrollable
  biomarker strip (tap any to open its chart), and both **Check vitals** and
  **Sync** actions. Live progress shows while a check-in runs.
- **Home-screen widgets** — Android App Widgets (and iOS WidgetKit source, see
  `ios/VyanaWidget/SETUP.md`): a live "state of being" tile showing your worded
  state plus a compact 2-column **biomarker grid** (Heart, Oxygen, HRV, Stress,
  Glucose, Steps), resizable from 2×2 up, and a one-tap "Monitor all vitals"
  action button that deep-links in to start a run. iOS medium/large render the
  same grid.
- **Stress rhythm** — the "Pressure" data point is now **Stress**, shown as a
  Calm / Activated / Stressed band chart derived from HRV so it populates and
  refreshes on every sync (the ring stores no stress series of its own).

### Changed

- After an automatic reconnect + sync, the latest state of being is pushed to the
  home-screen widgets.
- **Reading quality gates** — vitals are now validated against plausible ranges
  grounded in real ring data (HRV 10–150, SpO₂ 70–100, glucose 2–35, etc.).
  Loose-contact "all-zero" records are dropped whole, and single-field artefacts
  (e.g. a bogus HRV of 179) are filtered from the current value, charts, sleep
  averages, and history. A Monitor-all run now retries a metric on loose contact
  and flags anything that still won't read as a "retake".

### Fixed

- HRV no longer shows impossible spikes (e.g. 179 ms) on the graph or in sleep
  averages; the artefact cluster is filtered out.
- Glucose, SpO₂ and HRV no longer read **0** from a loose-contact sample — the
  newest *plausible* value is shown instead, both live and in history.
- The Measurements-screen charts (a second code path) now apply the same gates,
  so HRV/SpO₂/glucose artefacts are gone there too, not just on Home.
- Running a single test with poor contact now prompts a retake instead of
  recording a zero.

## v1.0.2 — 2026-06-23

### Added

- **iOS flavor schemes** (`googlePlay`, `dappStore`) so `flutter run` works on
  iPhone alongside Android product flavors (uses `default-flavor: googlePlay`)
- **Exit confirmation** on main tabs — Android hardware back shows a confirm
  dialog instead of closing the app (pushed screens such as scan and vitals
  still pop normally)
- **Reset PRANA ring** on the You tab — when connected, factory-resets the ring
  if `isSupportFactorySettings` is available; otherwise erases on-ring health
  history via SDK delete commands (sleep, steps, vitals, etc.), then unpairs,
  clears local vitals/cache, and returns to Home (strong confirmation with
  backup warning; unsupported optional deletes such as sport do not fail reset)

## v1.0.1 — 2026-06-19

First open-source release.

### Added

- Privacy & sovereignty screen with plain-language data policy
- Redesigned About screen with Vyana branding, mission copy, and link to seeknirvana.com

### Changed

- New Vyana logo on app icon, splash screen, and wallet connect metadata
- Home welcome copy: "Your wellness, on your terms."
- Updated PRANA ring product gallery images

### Fixed

- Release build launch crash on Solana Seeker (R8/JNI)
- Mobile Wallet Adapter icon display when connecting wallet

### Build

- Dual Android flavors: `googlePlay` and `dappStore`
- dApp Store release signing via `key.properties` (local only, not in repo)