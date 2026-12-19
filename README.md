# mkv2mp4

A native iOS app that converts MKV video files to MP4 **on device**, with a
lossless-first policy: video and audio are remuxed (stream-copied) bit-for-bit
whenever the codecs are MP4-compatible, and only incompatible streams are
re-encoded. Text subtitles are preserved as a toggleable `mov_text` track with
their original timestamps, so they stay aligned with the dialogue.

## How the lossless policy works

1. `ffprobe` inspects every stream in the source file.
2. A pure, unit-tested decision engine (`CompatibilityEngine`) produces a
   per-stream plan and a compatibility report with warnings.
3. `ConversionArgumentBuilder` turns the plan into ffmpeg arguments. It never
   uses `-ss`, `-itsoffset` or any timestamp offset, so A/V and subtitle sync
   are preserved by construction.
4. After conversion, `VerificationService` re-probes the output and compares
   stream counts and durations against the source (0.1 s tolerance). Mismatches
   are shown as warnings, never silently ignored.

### Codec matrix

| Stream | Copy (lossless) | Re-encode only when required |
| --- | --- | --- |
| Video | H.264, HEVC, MPEG-4 Part 2 | VP8/VP9/AV1/Theora/MPEG-2/VC-1 → H.264 or HEVC (your choice, CRF 18 default) |
| Audio | AAC, MP3, ALAC | AC-3/E-AC-3/DTS/FLAC/Vorbis/Opus/TrueHD → AAC 256k, or **ALAC** for lossless audio (Settings) |
| Subtitles | SRT/ASS/SSA/VTT/text → `mov_text`, timing untouched | ASS styling is lost (MP4 limitation, warning shown) |
| Image subtitles | _Not possible as soft MP4 tracks_ | PGS/VobSub: burn in, skip, or ask per file (Settings) |
| Chapters / metadata | Preserved (`-map_chapters 0`, `-map_metadata 0`) | — |

## Features

- Batch queue with per-file progress, cancel, and per-file compatibility badges
  (LOSSLESS / SELECTIVE RE-ENCODE / DECISION NEEDED)
- Import from the Files app (multi-select) and from any app's share sheet
  (Share Extension → app-group inbox)
- Export to Files, or save to Photos (with a warning that Photos may strip
  soft subtitle tracks)
- Conversion history (SwiftData) with lossless/sync-verified status
- Settings: video encoder, CRF, audio mode (AAC/ALAC) and bitrate, image
  subtitle policy

## Project layout

```
project.yml                     XcodeGen project definition (XcodeGen generates the .xcodeproj)
mkv2mp4/
  App/
    Models/                     MediaInfo, ConversionPlan, ConversionJob, ConversionRecord
    Services/
      CompatibilityEngine.swift       pure lossless decision engine
      ConversionArgumentBuilder.swift ffmpeg argument construction (no timestamp offsets)
      VerificationService.swift       post-conversion sync verification
      FFmpegExecuting.swift           FFmpeg abstraction + ffmpeg-kit executor + stub
      QueueManager.swift              sequential batch queue
      SharedInbox.swift               share-extension inbox
    Views/                        SwiftUI: queue, settings, history, document picker
  ShareExtension/               share sheet target
  Tests/                        unit tests for the engine, argument builder, verification
Scripts/
  resign-ipa.sh                 re-signs an unsigned IPA with your own certificate
  build-ffmpeg.sh               template for building FFmpeg from source for iOS
.github/workflows/
  build-test.yml                build + unit tests + SwiftLint on every push/PR
  build-unsigned-ipa.yml        unsigned IPA for sideloading (manual run or tag)
  sign-ipa.yml                  optional: sign the IPA in CI with your own certificate
```

## Building locally

Requires macOS with Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
brew install xcodegen
xcodegen generate
open mkv2mp4.xcodeproj
```

The generated project is git-ignored; regenerate it any time with
`xcodegen generate`. Minimum deployment target is iOS 17 (SwiftData).

## Enabling real conversions (FFmpeg)

AVFoundation cannot read MKV, so conversion needs FFmpeg. The app links it
through the `FFmpegExecuting` protocol; without a vendored framework it builds
and runs with a stub that explains what to do, and all engine tests still pass.

**ffmpeg-kit was retired in 2025 and its repository is now archived; prebuilt
binaries are gone.** Two routes:

1. **Recommended: FFmpegKitNext** (the official continuation of ffmpeg-kit,
   same `FFmpegKit` module/API). Build it from source following its README,
   then:
   ```sh
   cp -R path/to/FFmpegKit.xcframework Vendor/
   # uncomment the `framework: Vendor/FFmpegKit.xcframework` line under the
   # app target in project.yml
   xcodegen generate
   ```
   No Swift changes needed; `FFmpegKitExecutor` activates automatically via
   `canImport(FFmpegKit)`.
2. **Raw FFmpeg**: use `Scripts/build-ffmpeg.sh` as a starting point, package
   the libraries as an xcframework, and write your own `FFmpegExecuting`
   conformer.

To make CI builds include FFmpeg, force-add the vendored framework (it is
git-ignored by default): `git add -f Vendor/FFmpegKit.xcframework`.

FFmpeg is LGPL v3.0 (GPL if built with `--enable-gpl`). This app uses the LGPL
route; keep the attribution in Settings → About and honor the LGPL source-offer
obligations when distributing.

## CI workflows

| Workflow | Trigger | Output |
| --- | --- | --- |
| Build & Test | every push / PR | simulator build, unit tests, SwiftLint (non-blocking) |
| Build Unsigned IPA | manual, or tag `v*` | `mkv2mp4-unsigned.ipa` artifact; attached to the GitHub Release for tags |
| Sign IPA With Own Certificate | manual | `mkv2mp4-signed.ipa` artifact, signed with your secrets |

## Sideloading with your own certificate

### Option A: unsigned IPA + ESign on your iPhone (recommended)

1. In your provisioning profile (Apple Developer portal), note the App ID and
   make sure it includes the app group `group.io.github.ddr_ai.mkv2mp4`
   (needed by the share extension). Use a **Development** or **Ad Hoc**
   profile; App Store profiles cannot be sideloaded.
2. Run the **Build Unsigned IPA** workflow (Actions tab → Run workflow). Set
   the `bundle_id` input to match your profile's App ID (wildcard profiles can
   use the default `io.github.ddr_ai.mkv2mp4`). The workflow rewrites the
   bundle ID, app group, and extension ID to match.
3. Download the `mkv2mp4-unsigned-ipa` artifact and send the IPA to your iPhone
   (AirDrop, Files, iCloud Drive).
4. In **ESign**: import your `.p12` certificate and `.mobileprovision` profile
   (Settings → Certificate management), make the certificate active, then
   Apps → Import → select the IPA → sign and install.

Alternatives that accept the same unsigned IPA: Sideloadly (Mac/PC), AltStore,
SideStore, Feather.

### Option B: sign in CI with your own certificate

1. Add repository secrets (Settings → Secrets and variables → Actions):
   - `SIGNING_CERT_P12_BASE64`: `base64 -i Certificate.p12 | tr -d '\n'`
   - `SIGNING_CERT_PASSWORD`: the .p12 password
   - `SIGNING_PROVISIONING_PROFILE_BASE64`: `base64 -i Profile.mobileprovision | tr -d '\n'`
   - `KEYCHAIN_PASSWORD` (optional): password for the temporary CI keychain
2. Run **Build Unsigned IPA**, then **Sign IPA With Own Certificate**
   (source_ref `latest`, or a specific release tag). Optionally set `bundle_id`
   to rewrite the bundle ID while signing.
3. Download the `mkv2mp4-signed-ipa` artifact and install it with ESign,
   Sideloadly, or your tool of choice.

The signing logic lives in `Scripts/resign-ipa.sh`, which also works locally.

### First-run checklist (avoids the usual sideloading failures)

- Bundle ID matches the profile's App ID (explicit or wildcard).
- Profile entitlements include the app group; the share extension is signed
  with the same profile.
- Development/Ad Hoc profile, not App Store.
- Device runs iOS 17 or later.
- Free Apple ID certificates expire after 7 days (paid development
  certificates last 1 year); re-sign and reinstall when they expire.

## Known limitations

- **True lossless is only possible for MP4-compatible codecs.** Anything else
  is re-encoded selectively, with your approval, and always labeled in the UI.
- **ASS/SSA styling** cannot be represented in MP4 soft subtitles; timing and
  text are preserved, styling is not.
- **PGS/VobSub image subtitles** cannot be soft MP4 tracks; burn-in re-encodes
  the video stream (audio still copies).
- **Photos may strip soft subtitle tracks.** Use Files export to keep
  subtitles toggleable.
- **Background conversion** is not yet wired to BGTaskScheduler; keep the app
  in the foreground during long conversions.
- CI workflows and the signing script are untested until the first run; expect
  to iterate on runner/Xcode versions.
