import SwiftUI

struct JobRowView: View {
    @ObservedObject var job: ConversionJob
    @EnvironmentObject private var queue: QueueManager

    let onExport: (URL) -> Void
    let onSaveToPhotos: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(job.fileName)
                .font(.headline)
                .lineLimit(1)

            statusView

            if let plan = job.plan {
                badges(for: plan)
                ForEach(plan.warnings, id: \.description) { warning in
                    Text(warning.description)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            decisionView
            actionsView
        }
        .padding(.vertical, 4)
    }

    // MARK: - Status

    @ViewBuilder private var statusView: some View {
        switch job.status {
        case .pending:
            Label("Waiting", systemImage: "pause.circle")
        case .analyzing:
            Label("Analyzing streams…", systemImage: "magnifyingglass")
        case .awaitingSubtitleDecision:
            Label("Needs your subtitle choice", systemImage: "exclamationmark.bubble")
                .foregroundStyle(.orange)
        case .converting(let progress):
            VStack(alignment: .leading, spacing: 4) {
                Label("Converting…", systemImage: "arrow.triangle.2.circlepath")
                ProgressView(value: progress)
            }
        case .verifying:
            Label("Verifying sync…", systemImage: "checkmark.seal")
        case .finished(_, let verification, let wasLossless):
            VStack(alignment: .leading, spacing: 4) {
                Label(
                    verification.passed ? "Done · sync verified" : "Done · check the warnings",
                    systemImage: verification.passed ? "checkmark.circle.fill" : "checkmark.circle"
                )
                .foregroundStyle(verification.passed ? .green : .orange)
                if wasLossless {
                    Text("Video and audio copied bit-for-bit, no re-encode.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(verification.checks.filter { !$0.passed }) { check in
                    Text("\(check.name): \(check.detail)")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
        case .cancelled:
            Label("Cancelled", systemImage: "xmark.circle")
        }
    }

    // MARK: - Badges

    @ViewBuilder private func badges(for plan: ConversionPlan) -> some View {
        HStack(spacing: 6) {
            if plan.isLossless {
                Text("LOSSLESS").badgeStyle(color: .green)
            } else {
                Text("SELECTIVE RE-ENCODE").badgeStyle(color: .orange)
            }
            if plan.needsUserDecision {
                Text("DECISION NEEDED").badgeStyle(color: .red)
            }
        }
    }

    // MARK: - Subtitle decision

    @ViewBuilder private var decisionView: some View {
        if case .awaitingSubtitleDecision = job.status, let plan = job.plan {
            let imageSubs = plan.streamPlans.filter { $0.subtitleAction == .requiresDecision }
            if !imageSubs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Image subtitles (PGS/VobSub) can't be a soft MP4 track. Burn them into the video, or skip them?")
                        .font(.caption)
                    HStack {
                        Button("Burn in") { resolveAll(.burnIn, streams: imageSubs) }
                        Button("Skip") { resolveAll(.skip, streams: imageSubs) }
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)
                }
            }
        }
    }

    private func resolveAll(_ action: SubtitleAction, streams: [StreamPlan]) {
        var actions: [Int: SubtitleAction] = [:]
        for stream in streams {
            actions[stream.streamId] = action
        }
        queue.resolveSubtitleDecision(for: job, actions: actions)
    }

    // MARK: - Actions

    @ViewBuilder private var actionsView: some View {
        switch job.status {
        case .finished(let url, _, _):
            HStack {
                Button("Export to Files") { onExport(url) }
                Button("Save to Photos") { onSaveToPhotos(url) }
            }
            .buttonStyle(.bordered)
            .font(.caption)
        case .converting:
            Button("Cancel") { queue.cancel(job: job) }
                .buttonStyle(.bordered)
                .font(.caption)
        default:
            EmptyView()
        }
    }
}

private extension Text {
    func badgeStyle(color: Color) -> some View {
        self
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}
