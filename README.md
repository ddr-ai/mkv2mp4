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
| Video | H.264, HEVC, MPEG-4 Part 2 | VP8/VP9/AV1/Theora/MPEG-2/VC-1 → H.264 or HEVC using VideoToolbox (quality setting maps to bitrate) |
| Audio | AAC, MP3, ALAC | AC-3/E-AC-3/DTS/FLAC/Vorbis/Opus/TrueHD → AAC 256k, or **ALAC** for lossless audio (Settings) |
| Subtitles | SRT/ASS/SSA/VTT/text → `mov_text`, timing untouched | ASS styling is lost (MP4 limitation, warning shown) |
| Image subtitles | _Not possible as soft MP4 tracks_ | PGS/VobSub: burn in, skip, or ask per file (Settings) |
| Chapters / metadata | Preserved (`-map_chapters 0`, `-map_metadata 0`) | — |

## Features

- Batch queue with per-file progress, cancel, and per-file compatibility badges
  (LOSSLESS / SELECTIVE RE-ENCODE / DECISION NEEDED)
- Import from the Files app (multi-select) and from any app's share sheet
  (Share Extension → app-group inbox)
- Export to Files, or save to Photos with add-only permission and visible
  success/error feedback (Photos may strip soft subtitle tracks)
- Conversion history (SwiftData) with lossless/sync-verified status
- Settings: video encoder, quality/bitrate, audio mode (AAC/ALAC) and bitrate, image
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
      FFmpegExecuting.swift           FFmpeg abstraction + async FFmpegKitNext executor
      PhotoLibraryService.swift         add-only Photos authorization + video import
      QueueManager.swift              sequential batch queue
      SharedInbox.swift               share-extension inbox
    Views/                        SwiftUI: queue, settings, history, document picker
  ShareExtension/               share sheet target
  Tests/                        engine, argument, verification, FFprobe, and Photos tests
Scripts/
  resign-ipa.sh                 re-signs an unsigned IPA with your own certificate
  build-ffmpeg.sh               optional raw-FFmpeg source-build template
.github/workflows/
  build-test.yml                build + unit tests + SwiftLint on every push/PR
  build-unsigned-ipa.yml        unsigned IPA for sideloading (manual run or tag)
  sign-ipa.yml                  optional: sign the IPA in CI with your own certificate
```

## Building locally

Requires macOS with Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The pinned FFmpeg binary package requires **iOS 18 or later**.

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project mkv2mp4.xcodeproj -scheme mkv2mp4 -resolvePackageDependencies
open mkv2mp4.xcodeproj
```

The generated project is git-ignored; regenerate it any time with `xcodegen generate`. Xcode resolves the remote Swift package automatically during a build, and the explicit resolve command is useful from Terminal and CI.

## FFmpeg integration (FFmpegKitNext + FFmpeg 9.0.3)

AVFoundation cannot read MKV, so conversion uses FFmpeg through the `FFmpegExecuting` protocol. Normal app, test, and IPA builds link the remote package declared in `project.yml`; the stub executor is only a fallback for source configurations that deliberately omit the package.

- **Package:** [thalesfp/ffmpegkit-apple](https://github.com/thalesfp/ffmpegkit-apple), pinned to exact version `9.0.3`.
- **Upstream:** [FFmpegKitNext](https://github.com/arthenica/ffmpeg-kit-next) `v9.0.2` with [FFmpeg](https://www.ffmpeg.org/) `n9.0.3`. FFmpegKitNext publishes source only; this third-party package supplies prebuilt SPM binary targets.
- **Product and module:** add the `FFmpegKit` product and use `import ffmpegkit`.
- **Platforms:** iOS 18+, arm64 devices and Apple Silicon simulators, using dynamic XCFrameworks.
- **Enabled system frameworks:** AudioToolbox and VideoToolbox. The package does not include libx264 or libx265.

`FFmpegExecuting.swift` uses the asynchronous argument-array APIs for both FFprobe and FFmpeg. Passing an argument array avoids command-string quoting problems with spaces and apostrophes in file paths. `FFmpegIntegrationTests` verifies that FFprobe is linked and executes: probing a missing file must return `.probeFailed`, not `.unavailable`.

### VideoToolbox quality settings

The package uses `h264_videotoolbox` and `hevc_videotoolbox`, not libx264/libx265. VideoToolbox on iOS does not support the CRF/qscale controls used by those software encoders, so `ConversionArgumentBuilder` emits `-b:v` instead. The existing CRF-style setting is mapped approximately as follows:

- CRF 18 maps to 8000 kbps for H.264 or 4000 kbps for HEVC.
- Every six-point decrease doubles the bitrate; every six-point increase halves it.
- The result is clamped to 500–50000 kbps.
- HEVC output is tagged `hvc1` for Apple-platform compatibility.

Streams that are MP4-compatible are still stream-copied and do not use this bitrate setting.

### Network security caveat

**This prebuilt package lowers OpenSSL's TLS security level and disables TLS certificate verification by default.** The app currently imports local files only. Before adding HTTP(S) or other network inputs, re-enable certificate verification (for example, `-tls_verify 1` on HTTPS inputs) and review or rebuild the package without its TLS-weakening patches. See the package README and its `scripts/patch-tls-verify.sh` for the exact changes.

### License and source

FFmpegKitNext is licensed under LGPL 3.0 and FFmpeg under LGPL 2.1 or later. This bundle has no GPL components and uses dynamic frameworks, so the app can be relinked against a modified build. The upstream source and the package's build scripts are linked above. Retain the Settings attribution and comply with the applicable license and source-offer obligations when distributing the app.

`Scripts/build-ffmpeg.sh` remains only as an optional starting point for a custom raw-FFmpeg build. It is not needed for the normal remote-package build and is not used by CI.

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
- Device runs iOS 18 or later.
- If Photos saving was denied, enable Settings → mkv2mp4 → Photos → Add Photos Only.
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
  subtitles toggleable. Saving uses add-only permission; denials and importer
  errors are shown in the app instead of failing silently.
- **Background conversion** is not yet wired to BGTaskScheduler; keep the app
  in the foreground during long conversions.
- CI and on-device conversion still need validation with your provisioning
  profile and real MKV samples.
