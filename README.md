# Vyana App

Vyana is a sovereign wellness companion for Seek Nirvana's smart rings, PRANA
and SVARA — practice tracking, vitals, a private AI guide, and optional Solana
wallet integration. There is no account and no Vyana server: your readings and
journal are kept on your phone, and leave it only through the things you turn
on yourself (see [Privacy](#privacy)). Built by
[Seek Nirvana](https://seeknirvana.com).

## The rings

| | PRANA | SVARA |
|---|---|---|
| Heart rate, blood oxygen, temperature | Yes | Only what the ring supports |
| HRV | On demand and in history | In history, only if the ring reports it |
| Stress | Worked out from HRV | The ring's own figure, only if it stores one |
| Sleep, steps, calories, distance | Yes | Only what the ring supports |
| ECG | Yes | No |
| Hold the ring to talk | No | Yes, with the ring's mic, or the phone's if the ring has none to use |
| Recordings on the ring | No | Yes, if the ring makes them |
| Heart rate during a practice | Continuous | Repeated readings, shown with their age when older than 10 seconds, if the ring reports heart rate |
| Find my ring | Yes | No |
| Ring name | Saved on the ring | Saved in the app |

**Holding a SVARA ring** starts a recording, while the ring is connected and
Vyana is running. If the ring sends no sound, the phone's mic listens instead:
keep Vyana open on the screen and the phone near you. If Nova and the speech model are set up, what you say is put
into words on the phone and Nova answers. If not, or if she cannot finish, it
is kept as a voice note in the Journal, to play, share or transcribe.
Vyana downloads the speech model (about 75 MB) by itself; if it is not there
yet, Transcribe offers it, for notes of up to five minutes.

**Some SVARA rings also record by themselves**, up to 30 minutes at a time, with
the phone away. Tap the ring four times to start and four times to end. Voice
notes then shows how many it holds, and copies or moves them to the phone when
you ask.

**A SVARA says what it can do, and Vyana shows only that.** Rings differ. One
that measures heart rate and blood oxygen, but not sleep or HRV, gets those two
and no readiness, sleep or stress on any screen. Practices, the journal and
Nova work with every ring.

**Some SVARA rings give no history.** They send each reading as it is taken, so
Vyana keeps those that arrive while the ring is connected. Keep the phone near
the ring for automatic readings.

**SVARA's history starts when you pair it.** The ring cannot erase what it
recorded before, so Vyana leaves that out. A ring that stores its readings
holds seven days, so sync at least once a week.

**One ring at a time.** Vyana pairs with one ring and keeps one ring's
readings. Pairing a different ring clears everything the last one recorded,
ECGs and voice notes included, after a warning that offers to export them
first. Your journal,
meals, cycle, plans, chats, profile and wallet stay, and so do your practices
with their time and route. Pairing the same ring again clears nothing.

## Features

- **Five tabs** — Home · Metrics · Practice · Journal · You (Vyana 2.0)
- **Your ring** — BLE scan, pair, background auto-reconnect, sleep analytics, on-demand vitals, and ECG or voice depending on the ring; Home shows one honest ring state (synced · syncing · SYNC · CONNECT)
- **Home** — today's readiness read from overnight HRV and last night's sleep, three metric cards, a Recover / Perform / Settle intent pre-set from your own history, one suggested practice of four minutes or less, and what you have already done today
- **Personal baselines** — judged against a typical adult for two weeks, then against your own normal; Nova asks about the feeling, never the number, and clinical floors are never personalised
- **Metrics** — 7D / 30D / 90D readiness chart, every vital against a reference window *and* your own baseline, ECG, and opt-in cycle tracking with a calendar and pregnancy mode
- **Practice** — breath, movement, heat and rest practices with pinned favourites, search, your own sports, timed practices that actually end, and a findable history
- **Journal** — local vault for entries, wake capture, meals and voice notes from a SVARA, plus the patterns Nova finds across them with the evidence shown
- **Nova** — one AI guide that runs on the phone (Gemma-based), or on an AI server you set up yourself
- **Solana wallet** — Mobile Wallet Adapter on Seeker/Saga; Reown on other Android/iOS
- **Yours to keep** — no account required; ring data, journal, cycle and practice history are stored on the phone, exportable from You, with encrypted backups

## Privacy

Vyana has no account, no analytics and no server that receives your readings.
These are the ways data leaves the phone, and each one is your choice:

- **Your own AI server.** If you point Nova at an endpoint, your messages and a
  summary of your ring data are sent to it. By default Nova runs on the phone
  and sends nothing. What you say into a ring is turned into words on the
  phone; only those words go to the endpoint, never the sound.
- **Backups and exports** go where you save them. Backups are encrypted with
  your passphrase; exports are not encrypted.
- **The session map** loads tiles from OpenStreetMap when you tap "Show map",
  which tells it roughly where you are.
- **The wallet** connects only when you open Wallet.
- **Downloads** fetch Nova's model, her voice and the speech model. Nothing
  about you is sent.

## Requirements

| Platform | Minimum |
|----------|---------|
| Android | API 26 (8.0). Nova on the phone needs Android 11 and **arm64** |
| iOS | 16.0 |
| Flutter | SDK ^3.12 (see `pubspec.yaml`) |

Nova downloads a ~2.6 GB model at runtime. Ring, vitals, journal, and wallet
features work without it.

## Quick start

```bash
git clone https://github.com/SeekNirvana/vyana_app.git
cd vyana_app
cp .env.example .env    # add your Reown project ID (optional for ring-only use)
flutter pub get
flutter run
```

`.env` is gitignored. Never commit it. See [`.env.example`](.env.example) for
wallet and RPC variables.

## Build

Debug and release instructions (flavors, signing, dApp Store APK) are in
[`docs/building.md`](docs/building.md).

## SDK

Ring hardware integration uses [vyana_sdk](https://github.com/SeekNirvana/vyana_sdk)
(LGPL-3.0), pinned in `pubspec.yaml`.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Run `flutter analyze` and `flutter test`
before opening a PR.

## Security

Report vulnerabilities per [SECURITY.md](SECURITY.md). Do not open public issues
for secret leaks.

## License

Copyright (C) 2026 Seek Nirvana. Licensed under [GPL-3.0](LICENSE). See [COPYRIGHT](COPYRIGHT).