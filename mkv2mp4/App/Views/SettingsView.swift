import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Video") {
                    Picker("Encoder for incompatible video", selection: binding(\.videoEncoder)) {
                        ForEach(VideoEncoder.allCases) { encoder in
                            Text(encoder.displayName).tag(encoder)
                        }
                    }
                    Stepper("Quality CRF: \(settings.settings.crf)", value: binding(\.crf), in: 0...51)
                    Text("VideoToolbox on iOS uses bitrate instead of CRF. The current setting maps to about \(estimatedBitrate) kbps; lower CRF values increase quality and file size. Streams that can be copied always keep their original bits.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Audio") {
                    Picker("When audio must be re-encoded", selection: binding(\.audioMode)) {
                        ForEach(AudioMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    Stepper(
                        "AAC bitrate: \(settings.settings.audioBitrate) kbps",
                        value: binding(\.audioBitrate),
                        in: 64...512,
                        step: 32
                    )
                }

                Section("Subtitles") {
                    Picker("Image-based subtitles (PGS/VobSub)", selection: binding(\.imageSubtitlePolicy)) {
                        ForEach(ImageSubtitlePolicy.allCases) { policy in
                            Text(policy.displayName).tag(policy)
                        }
                    }
                    Text("Text subtitles (SRT/ASS) always become a toggleable mov_text track with their original timing, so they stay aligned with the dialogue. MP4 cannot store ASS styling or image-based subtitles as soft tracks.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("About") {
                    Text("mkv2mp4 uses FFmpegKitNext with FFmpeg 9.0.3. The bundle is LGPL v3.0 with no GPL components; see the repository README for integration and license notes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var estimatedBitrate: Int {
        VideoEncoder.bitrateKbps(
            encoder: settings.settings.videoEncoder.ffmpegEncoder,
            crf: settings.settings.crf
        )
    }

    private func binding<Value>(
        _ keyPath: WritableKeyPath<ConversionSettings, Value>
    ) -> Binding<Value> {
        Binding(
            get: { settings.settings[keyPath: keyPath] },
            set: { settings.settings[keyPath: keyPath] = $0 }
        )
    }
}
