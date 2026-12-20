import Foundation
import Combine

enum ConversionStatus: Equatable {
    case pending
    case analyzing
    case awaitingSubtitleDecision
    case converting(progress: Double)
    case verifying
    case finished(outputURL: URL, verification: VerificationResult, wasLossless: Bool)
    case failed(message: String)
    case cancelled
}

final class ConversionJob: ObservableObject, Identifiable {
    let id = UUID()
    let sourceURL: URL
    let fileName: String

    @Published var status: ConversionStatus = .pending
    @Published var plan: ConversionPlan?
    @Published var mediaInfo: MediaInfo?

    /// Files arriving via the share extension live in the app-group inbox and
    /// should be removed once converted.
    var deleteSourceOnCompletion = false

    init(sourceURL: URL, deleteSourceOnCompletion: Bool = false) {
        self.sourceURL = sourceURL
        self.fileName = sourceURL.lastPathComponent
        self.deleteSourceOnCompletion = deleteSourceOnCompletion
    }
}
