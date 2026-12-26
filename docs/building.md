# Building Vyana App

## Prerequisites

- Flutter SDK (see `pubspec.yaml` for Dart SDK constraint)
- Android Studio / Xcode for platform toolchains
- For release APKs: your own signing keystore (never commit it)

## Environment

```bash
cp .env.example .env
```

Edit `.env` for wallet/RPC features you need. Ring-only development works without
a real Reown project ID on Solana Mobile devices (native MWA).

## Debug

```bash
flutter pub get
flutter run
```

### Android emulator / device

```bash
flutter run --flavor googlePlay
```

`googlePlay` is also the default flavor (`pubspec.yaml` → `default-flavor`), so
plain `flutter run` works too — including the IDE Run button.

For Seeker/Saga builds:

```bash
flutter run --flavor dappStore
```

### iOS

Requires Xcode 16+ and iOS 16 deployment target (set in `ios/Podfile`).

Vyana mirrors the Android flavors as Xcode schemes (`googlePlay`, `dappStore`).
`googlePlay` is the default (`pubspec.yaml` → `default-flavor`), so plain
`flutter run` works on a connected iPhone:

```bash
cd ios && pod install && cd ..
flutter run
```

For the dApp Store scheme:

```bash
flutter run --flavor dappStore
```

## Release (iOS / TestFlight)

| | |
|---|---|
| Team | Seek Nirvana Ltd (`VJ9JM65S89`) |
| App ID | `com.seeknirvana.vyana` |
| Widget App ID | `com.seeknirvana.vyana.VyanaWidget` |
| Scheme | `googlePlay` (builds `Release-googlePlay`) |

1. Write the version from `pubspec.yaml` into the Xcode project. Archiving
   without this step reuses whatever version was built last:

   ```bash
   flutter build ios --release --flavor googlePlay --config-only
   ```

2. Open `ios/Runner.xcworkspace`, choose the `googlePlay` scheme and
   **Any iOS Device**, then **Product → Archive**.
3. In the Organizer, choose **Distribute App → App Store Connect**.

Until the team has a registered iPhone and the app group (see *Before
archiving*), steps 1 and 2 cannot sign. Use this instead; it leaves out the
widget and puts a signed archive in the Organizer, ready for step 3:

```bash
./scripts/archive-ios.sh
```

App Store Connect refuses a build number it already has for the same version, so
raise the number after `+` in `pubspec.yaml` before another upload.

### The team has to be in the archive

"No team found" in the Organizer means `ApplicationProperties:Team` in the
archive's `Info.plist` is empty, which happens when the archive was made without
signing. Archive with the Seek Nirvana team selected, or set that key.

### Bitcode

The ring SDK's `RTKLEFoundation` and `RTKOTASDK` contain bitcode, which Apple
rejects. The Runner target's **Strip Bitcode** phase removes it; keep that phase
after **[CP] Embed Pods Frameworks**.

### Music library string

`NSAppleMusicUsageDescription` is there because the ring SDK's precompiled
`DFUnits` references the music library. Vyana never uses it. Apple refused
1.1.7 (15) without the string (ITMS-90683), by email after the upload:
validation in Xcode does not catch this.

### Before archiving

- **Register an iPhone.** The team has no devices yet, and Xcode cannot sign an
  archive for development without one. Connecting an iPhone to Xcode registers it.
- **The widget's app group is not available yet.** A signed build that includes
  the widget cannot be exported until it is. See
  [`ios/VyanaWidget/SETUP.md`](../ios/VyanaWidget/SETUP.md).
- **Decline Xcode's "Update to recommended settings".** It raises the minimum
  from iOS 16 to iOS 17.

### Capabilities

The entitlements list only what the code uses: App Groups (widget data) and
Increased Memory Limit (Nova's model). HealthKit, push notifications, iCloud and
CloudKit are enabled on the App ID but left out on purpose, because nothing calls
them. Vyana's notifications are local and need no push entitlement. Add an
entitlement in the same change as the code that needs it.

Encryption: App Store Connect asks about it for every build. Backups use AES-256
and WalletConnect encrypts its messages to wallet apps, so answer from that. The
app itself signs no transactions;
`ITSAppUsesNonExemptEncryption` is deliberately not set.

### Privacy manifests

`ios/Runner/PrivacyInfo.xcprivacy` also covers pods that are linked into the app
and ship no manifest of their own. When a plugin is added, check whether it uses
one of Apple's required-reason APIs and list it there. The `Podfile` compiles out
"always" location and saving to the photo library, which Vyana never uses and
Apple would otherwise want purpose strings for.

## Release (Android)

Vyana ships two product flavors:

| Flavor | Use |
|--------|-----|
| `googlePlay` | Google Play distribution |
| `dappStore` | Solana dApp Store (Seeker/Saga) |

### Signing setup (local only)

```bash
# Generate your own keystore — do not use production keys from others
keytool -genkey -v -keystore android/keystores/vyana-dappstore.keystore \
  -alias vyana-dappstore -keyalg RSA -keysize 2048 -validity 10000

cp android/key.properties.example android/key.properties
# Edit key.properties with your passwords
```

### dApp Store APK (arm64)

**Always use the script** — never `flutter build apk` alone for store uploads.

```bash
./scripts/pre-store-upload.sh
```

That runs `flutter analyze`, `flutter test`, a **clean** release build, signing, and
**mandatory APK verification** (`scripts/verify-release-apk.sh`). The build **fails**
if the APK is missing compiled features (catches stale incremental builds that bump
the version but drop new Dart code).

Build only (after tests already passed):

```bash
./scripts/build-dapp-store-apk.sh
```

Output:

```
build/app/outputs/flutter-apk/app-dappstore-release.apk
```

### Before every store upload

1. Run `./scripts/pre-store-upload.sh` (or at minimum `./scripts/build-dapp-store-apk.sh`)
2. Confirm the script prints `Release APK verified` — if it fails, **do not upload**
3. Install the APK on a Seeker and spot-check new features in **release** mode (not debug)
4. When adding features, append fingerprints to `scripts/release-manifest.txt`

### Clean rebuild

If a release APK shows stale UI after code changes:

```bash
flutter clean
flutter pub get
./scripts/build-dapp-store-apk.sh
```

### R8 / ProGuard

Release builds set `shrink=false` in `android/gradle.properties` because heavy
JNI plugins (MediaPipe, whisper, ring SDK) crash when minified. Do not enable
R8 shrinking without extensive native testing.

## Analyze & test

```bash
flutter analyze
flutter test
```

## Releases from CI

`.github/workflows/release.yml` publishes a GitHub Release when a `v*` tag is
pushed:

```bash
# pubspec.yaml must already say 1.1.5, and CHANGELOG.md must have a
# "## v1.1.5" section — the workflow fails on either mismatch.
git tag v1.1.5 && git push origin v1.1.5
```

It attaches two APKs, the Google Play bundle, their `SHA256SUMS.txt` and the R8 mapping files:

| Artifact | Flavor | Signing |
|---|---|---|
| `vyana-<version>-generic.apk` | `googlePlay` | the Google Play upload key |
| `vyana-<version>-googleplay.aab` | `googlePlay` | the Google Play upload key; upload this one in Play Console |
| `vyana-<version>-solana-dappstore.apk` | `dappStore` | the dApp Store key, when the secrets below are set |

Running the workflow by hand (**Actions → Release → Run workflow**) publishes a
**prerelease** instead, so a dry run is never served as the current version.

### Repository secrets for signing

Eight, under **Settings → Secrets and variables → Actions → New repository
secret**. Without the `GOOGLEPLAY_*` ones the workflow stops before building.
Without the `DAPPSTORE_*` ones it still publishes, but the dApp Store APK comes
out unsigned and says so in the release body.

| Secret | Value |
|---|---|
| `GOOGLEPLAY_KEYSTORE_BASE64` | The Google Play keystore file, base64-encoded (see below) |
| `GOOGLEPLAY_STORE_PASSWORD` | `googlePlayStorePassword` from `android/key.properties` |
| `GOOGLEPLAY_KEY_PASSWORD` | `googlePlayKeyPassword` (the same password, for a PKCS12 keystore) |
| `GOOGLEPLAY_KEY_ALIAS` | `googlePlayKeyAlias` (e.g. `vyana-googleplay`) |
| `DAPPSTORE_KEYSTORE_BASE64` | The keystore file, base64-encoded (see below) |
| `DAPPSTORE_STORE_PASSWORD` | `dappStoreStorePassword` from `android/key.properties` |
| `DAPPSTORE_KEY_PASSWORD` | `dappStoreKeyPassword` |
| `DAPPSTORE_KEY_ALIAS` | `dappStoreKeyAlias` (e.g. `vyana-dappstore`) |

Encode each keystore as one line, with no trailing newline:

```bash
base64 -i android/keystores/vyana-googleplay.keystore | tr -d '\n' | pbcopy
base64 -i android/keystores/vyana-dappstore.keystore | tr -d '\n' | pbcopy
```

CI writes these into `android/key.properties` and deletes it afterwards.
`app/build.gradle.kts` creates a signing config only for a flavor whose entries
are filled in.

Play re-signs what it delivers with its own app signing key, so a phone that
installed the GitHub APK cannot update to the Play version without uninstalling
first, and the other way round.

> Keep this key. The dApp Store, like Play, identifies the app by its signing
> certificate — losing it means publishing a new listing rather than an update.
> It must stay separate from the Play upload key.

## Submit to Solana dApp Store

Signed APK → [publish.solanamobile.com](https://publish.solanamobile.com)

Docs: [Build and sign an APK](https://docs.solanamobile.com/dapp-store/build-and-sign-an-apk)
## Packaging Nova's voice

Nova speaks with [Kokoro](https://github.com/hexgrad/kokoro) (Apache 2.0),
run on the phone through [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)
(Apache 2.0). The app never fetches the model from a third-party mirror at
runtime, so the release has to be mirrored on our own host first.

### Which build, and why

`kokoro-en-v0_19` from sherpa-onnx's pretrained TTS models — English, 11
voices, full fp32 weights.

| File | Bytes | Source |
|---|---|---|
| `model.onnx` | 345,555,491 | `kokoro-en-v0_19.tar.bz2` |
| `voices.bin` | 5,755,904 | `kokoro-en-v0_19.tar.bz2` |
| `tokens.txt` | 1,078 | `kokoro-en-v0_19.tar.bz2` |
| `lexicon-en-us.txt` | 6,306,807 | published beside the pack, plus ours |
| **Total** | **357,619,280 (341 MB)** | |

**The lexicon is required; `espeak-ng-data` is not used.** The pack ships an
18 MB `espeak-ng-data/` directory and this file used to say we host it.
sherpa-onnx 2.0.1 tokenises Kokoro through a lexicon and nothing else: a
config carrying `dataDir` and no `lexicon` fails every sentence with "No
lexicon available" and returns an empty waveform. Measured against this exact
model, lexicon alone and lexicon-plus-espeak give byte-identical sample
counts, and espeak alone gives none.

A word outside the lexicon is skipped rather than guessed at — not
mispronounced, *silent*, with the sentence around it carrying on. That took
`Vyana` and `PRANA` with it, along with `pranayama`, `savasana`, `nidra`,
`breathwork`, `HRV` and the rest of our own catalogue.

So the hosted lexicon is upstream's plus
`scripts/nova-voice-lexicon-additions.txt`, which is why its digest is not the
one GitHub serves. Build it at packaging time:

```sh
cat lexicon-en-us.txt scripts/nova-voice-lexicon-additions.txt > hosted.txt
```

Every phone in those entries is one upstream already uses — a symbol outside
that set renders as nothing — and each word was checked against a word of the
same shape already in the lexicon (`vyana` against `piano`, `savasana` against
`alabama`, `hrv` against `hiv`). Adding more is the same exercise: copy the
stress convention from a neighbouring entry, then confirm the word takes about
as long to say as its reference.

Deliberately **not quantised**. int8 roughly thirds the model, but its
spectral correlation against fp32 is about 0.92 — audible, in a voice whose
whole job is to sound calm during a practice. int8 also saves download size
and memory rather than inference time, so the usual reason to accept that
loss does not apply. The multi-lang packs carry a Chinese lexicon and a 26 MB
voice bank we never call; this pack's `voices.bin` is 5.5 MB, which is where
the real saving is.

There is no `kokoro-v0.19-int8` upstream, whatever an earlier pin said: v0.19
ships fp32 only, and the int8 builds are the multi-lang packs.

### Hosting it

For each of the four files above:

1. Download it from the official sherpa-onnx `tts-models` release and check
   the tarball against the SHA-256 GitHub publishes for the asset
   (`912804855a04745fa77a30be545b3f9a5d15c4d66db00b88cbcd4921df605ac7` for
   `kokoro-en-v0_19.tar.bz2`). Do this once, at packaging time.
2. Upload that exact file to
   `https://seeknirvana.com/resources/voices/kokoro/kokoro-en-v0_19/<file>`
   over HTTPS, serving it with no redirect — the site normalises
   `/resources/` to `/resources`, and the download follows at most one hop,
   to the same host.
3. Record its URL, `sha256sum` output and byte size as a `PinnedAsset` in
   `kNovaVoiceFiles` in `lib/src/services/nova_voice_assets.dart`. For the
   lexicon, hash the concatenated file, not upstream's.

The app then verifies every file against its pinned digest after download and
again before first load, deleting and retrying once on a mismatch. A second
mismatch raises `NovaVoiceIntegrityException` and nothing is loaded.

### Until the files are up

If `kNovaVoiceFiles` is empty, `novaVoiceConfigured` is false, nothing is
downloaded, and **reading aloud is simply unavailable**. It does not fall
back to the phone's own text-to-speech: `flutter_tts` is only ever as good as
the engine the phone happens to have, and on a phone without Google services
— which the dApp Store build cannot assume — that is a flat screen-reader
voice, which is worse than silence for guidance. Guides › Vani Voice says so,
and the "Speak replies aloud" switch stays off and disabled.

Audio routing is `AudioRouteService` (`audio_session`), not a speech engine.
It sets the playback category process-wide, which governs Kokoro's playback
through `audioplayers` and mic capture through `record`.

Confirm `kGuideModelSizeLabel` against the real combined download on a device
— it is the Gemma bundle plus 341 MB of voice.
