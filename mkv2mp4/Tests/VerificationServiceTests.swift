@testable import mkv2mp4
import XCTest

final class VerificationServiceTests: XCTestCase {
    private func stream(
        _ id: Int,
        _ type: StreamType,
        _ codec: String,
        duration: TimeInterval
    ) -> StreamInfo {
        StreamInfo(
            id: id,
            type: type,
            codecName: codec,
            duration: duration,
            startTime: 0,
            language: nil,
            title: nil
        )
    }

    func testMatchingOutputPasses() {
        let source = MediaInfo(formatDuration: 100, streams: [
            stream(0, .video, "h264", duration: 100),
            stream(1, .audio, "aac", duration: 100),
            stream(2, .subtitle, "subrip", duration: 90)
        ])
        let output = MediaInfo(formatDuration: 100.05, streams: [
            stream(0, .video, "h264", duration: 100.02),
            stream(1, .audio, "aac", duration: 99.98),
            stream(2, .subtitle, "mov_text", duration: 90.01)
        ])
        let plan = CompatibilityEngine.plan(for: source, settings: ConversionSettings())

        let result = VerificationService.verify(source: source, output: output, plan: plan)

        XCTAssertTrue(result.passed, "Expected all checks to pass: \(result.checks)")
    }

    func testDurationDriftFails() {
        let source = MediaInfo(formatDuration: 100, streams: [
            stream(0, .video, "h264", duration: 100)
        ])
        let output = MediaInfo(formatDuration: 100, streams: [
            stream(0, .video, "h264", duration: 97)
        ])
        let plan = CompatibilityEngine.plan(for: source, settings: ConversionSettings())

        let result = VerificationService.verify(source: source, output: output, plan: plan)

        XCTAssertFalse(result.passed)
    }

    func testMissingSubtitleStreamFails() {
        let source = MediaInfo(formatDuration: 100, streams: [
            stream(0, .video, "h264", duration: 100),
            stream(2, .subtitle, "subrip", duration: 90)
        ])
        let output = MediaInfo(formatDuration: 100, streams: [
            stream(0, .video, "h264", duration: 100)
        ])
        let plan = CompatibilityEngine.plan(for: source, settings: ConversionSettings())

        let result = VerificationService.verify(source: source, output: output, plan: plan)

        XCTAssertFalse(result.passed)
        XCTAssertTrue(result.checks.contains {
            $0.name == "subtitle stream count" && !$0.passed
        })
    }

    func testExtraStreamFails() {
        let source = MediaInfo(formatDuration: 100, streams: [
            stream(0, .video, "h264", duration: 100)
        ])
        let output = MediaInfo(formatDuration: 100, streams: [
            stream(0, .video, "h264", duration: 100),
            stream(1, .audio, "aac", duration: 100)
        ])
        let plan = CompatibilityEngine.plan(for: source, settings: ConversionSettings())

        let result = VerificationService.verify(source: source, output: output, plan: plan)

        XCTAssertFalse(result.passed)
    }
}
