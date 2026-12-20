import Foundation
import Combine
import SwiftData

/// Sequential batch queue. One file converts at a time to keep memory and
/// battery use predictable on device.
@MainActor
final class QueueManager: ObservableObject {
    @Published private(set) var jobs: [ConversionJob] = []
    @Published private(set) var isProcessing = false

    private let settings: SettingsStore
    private let executor: FFmpegExecuting
    private var decisionContinuations: [UUID: CheckedContinuation<[Int: SubtitleAction], Never>] = [:]

    /// Injected from the view layer so finished jobs can be written to history.
    var modelContext: ModelContext?

    init(settings: SettingsStore, executor: FFmpegExecuting) {
        self.settings = settings
        self.executor = executor
    }

    // MARK: - Public API

    func enqueue(urls: [URL], deleteSourceOnCompletion: Bool = false) {
        for url in urls {
            jobs.append(ConversionJob(
                sourceURL: url,
                deleteSourceOnCompletion: deleteSourceOnCompletion
            ))
        }
        processQueue()
    }

    func importInboxFiles() {
        let urls = SharedInbox.pendingFiles()
        guard !urls.isEmpty else { return }
        enqueue(urls: urls, deleteSourceOnCompletion: true)
    }

    func remove(job: ConversionJob) {
        if let continuation = decisionContinuations[job.id] {
            continuation.resume(returning: [:])
            decisionContinuations[job.id] = nil
        }
        jobs.removeAll { $0.id == job.id }
    }

    func cancel(job: ConversionJob) {
        guard case .converting = job.status else { return }
        executor.cancelAll()
        job.status = .cancelled
    }

    /// Called from the UI when the user picks burn-in or skip for image subs.
    func resolveSubtitleDecision(for job: ConversionJob, actions: [Int: SubtitleAction]) {
        guard let continuation = decisionContinuations[job.id] else { return }
        decisionContinuations[job.id] = nil
        continuation.resume(returning: actions)
    }

    // MARK: - Queue loop

    private func processQueue() {
        guard !isProcessing else { return }
        isProcessing = true
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            while let job = self.jobs.first(where: { candidate in
                if case .pending = candidate.status { return true }
                return false
            }) {
                await self.process(job: job)
            }
            self.isProcessing = false
            // Close the small window where a job was enqueued while the loop
            // was finishing.
            let hasPending = self.jobs.contains { candidate in
                if case .pending = candidate.status { return true }
                return false
            }
            if hasPending {
                self.processQueue()
            }
        }
    }

    private func process(job: ConversionJob) async {
        do {
            job.status = .analyzing
            let info = try await executor.probe(file: job.sourceURL)
            job.mediaInfo = info

            var plan = CompatibilityEngine.plan(for: info, settings: settings.settings)
            job.plan = plan

            if plan.needsUserDecision {
                job.status = .awaitingSubtitleDecision
                let actions = await withCheckedContinuation {
                    (continuation: CheckedContinuation<[Int: SubtitleAction], Never>) in
                    decisionContinuations[job.id] = continuation
                }
                guard jobs.contains(where: { $0.id == job.id }) else { return }
                plan = CompatibilityEngine.resolving(plan: plan, with: actions)
                job.plan = plan
            }

            let outputURL = try Self.outputURL(for: job)
            let arguments = try ConversionArgumentBuilder.arguments(
                input: job.sourceURL,
                output: outputURL,
                plan: plan,
                burnInEncoder: settings.settings.videoEncoder.ffmpegEncoder,
                burnInCRF: settings.settings.crf
            )

            job.status = .converting(progress: 0)
            try await executor.run(arguments: arguments, duration: info.formatDuration) { [weak job] progress in
                Task { @MainActor in
                    job?.status = .converting(progress: progress)
                }
            }

            job.status = .verifying
            let outputInfo = try await executor.probe(file: outputURL)
            let verification = VerificationService.verify(source: info, output: outputInfo, plan: plan)
            job.status = .finished(
                outputURL: outputURL,
                verification: verification,
                wasLossless: plan.isLossless
            )
            recordHistory(for: job, outputURL: outputURL, plan: plan, verification: verification)

            if job.deleteSourceOnCompletion {
                try? FileManager.default.removeItem(at: job.sourceURL)
            }
        } catch {
            if let ffmpegError = error as? FFmpegError, ffmpegError == .cancelled {
                job.status = .cancelled
            } else if job.status != .cancelled {
                job.status = .failed(message: error.localizedDescription)
            }
        }
    }

    // MARK: - Helpers

    private static func outputURL(for job: ConversionJob) throws -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("Converted", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let base = job.sourceURL.deletingPathExtension().lastPathComponent
        return directory.appendingPathComponent(base + ".mp4")
    }

    private func recordHistory(
        for job: ConversionJob,
        outputURL: URL,
        plan: ConversionPlan,
        verification: VerificationResult
    ) {
        guard let modelContext = modelContext else { return }
        let record = ConversionRecord(
            fileName: job.fileName,
            outputFileName: outputURL.lastPathComponent,
            wasLossless: plan.isLossless,
            verificationPassed: verification.passed,
            warningCount: plan.warnings.count
        )
        modelContext.insert(record)
        try? modelContext.save()
    }
}
