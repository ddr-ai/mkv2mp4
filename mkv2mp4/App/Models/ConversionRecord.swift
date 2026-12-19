import Foundation
import SwiftData

@Model
final class ConversionRecord {
    var date: Date
    var fileName: String
    var outputFileName: String
    var wasLossless: Bool
    var verificationPassed: Bool
    var warningCount: Int

    init(
        fileName: String,
        outputFileName: String,
        wasLossless: Bool,
        verificationPassed: Bool,
        warningCount: Int
    ) {
        self.date = Date()
        self.fileName = fileName
        self.outputFileName = outputFileName
        self.wasLossless = wasLossless
        self.verificationPassed = verificationPassed
        self.warningCount = warningCount
    }
}
