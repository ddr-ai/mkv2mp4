@testable import mkv2mp4
import XCTest

final class CompatibilityEngineTests: XCTestCase {
    private func stream(
        _ id: Int,
        _ type: StreamType,
        _ codec: String,
        duration: TimeInterval? = 100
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

    private func makeInfo(_ streams: [StreamInfo]) -> MediaInfo {
        MediaInfo(formatDuration: 100, streams: streams)
    }

    func testCompatibleFileIsFullyLossless() {
        let info = makeInfo([
            stream(0, .video, "h264"),
            stream(1, .audio, "aac"),
            stream(2, .subtitle, "subrip")
        ])

        let plan = CompatibilityEngine.plan(for: info, settings: ConversionSettings())

        XCTAssertTrue(plan.isLossless)
        XCTAssertFalse(plan.needsUserDecision)
        XCTAssertEqual(plan.mappedStreamCount, 3)
        XCTAssertEqual(plan.streamPlans[0].videoAction, .copy)
        XCTAssertEqual(plan.streamPlans[1].audioAction, .copy)
        XCTAssertEqual(plan.streamPlans[2].subtitleAction, .movText)
        XCTAssertTrue(plan.warnings.isEmpty)
    }

    func testIncompatibleCodecsAreSelectivelyReencoded() {
        let info = makeInfo([
            stream(0, .video, "vp9"),
            stream(1, .audio, "opus")
        ])

        let plan = CompatibilityEngine.plan(for: info, settings: ConversionSettings())

        XCTAssertFalse(plan.isLossless)
        XCTAssertEqual(plan.streamPlans[0].videoAction, .reencode(encoder: "h264_videotoolbox", crf: 18))
        XCTAssertEqual(plan.streamPlans[1].audioAction, .reencodeAAC(bitrate: 256))
        let reencodeWarnings = plan.warnings.filter {
            if case .reencodeRequired = $0 { return true }
            return false
        }
        XCTAssertEqual(reencodeWarnings.count, 2)
    }

    func testALACModeKeepsAudioLossless() {
        var settings = ConversionSettings()
        settings.audioMode = .alac
        let info = makeInfo([
            stream(0, .video, "h264"),
            stream(1, .audio, "flac")
        ])

        let plan = CompatibilityEngine.plan(for: info, settings: settings)

        XCTAssertEqual(plan.streamPlans[1].audioAction, .reencodeALAC)
    }

    func testImageSubtitlesRequireDecisionByDefault() {
        let info = makeInfo([
            stream(0, .video, "h264"),
            stream(1, .audio, "aac"),
            stream(2, .subtitle, "hdmv_pgs_subtitle")
        ])

        let plan = CompatibilityEngine.plan(for: info, settings: ConversionSettings())

        XCTAssertTrue(plan.needsUserDecision)
        XCTAssertEqual(plan.streamPlans[2].subtitleAction, .requiresDecision)
        XCTAssertTrue(plan.warnings.contains(.imageSubtitles(stream: "subtitle hdmv_pgs_subtitle")))
    }

    func testImageSubtitleSkipPolicy() {
        var settings = ConversionSettings()
        settings.imageSubtitlePolicy = .skip
        let info = makeInfo([
            stream(0, .video, "h264"),
            stream(2, .subtitle, "dvd_subtitle")
        ])

        let plan = CompatibilityEngine.plan(for: info, settings: settings)

        XCTAssertFalse(plan.needsUserDecision)
        XCTAssertEqual(plan.streamPlans[1].subtitleAction, .skip)
        XCTAssertEqual(plan.mappedStreamCount, 1)
    }

    func testASSSubtitleWarnsAboutStylingButStaysLossless() {
        let info = makeInfo([
            stream(0, .video, "hevc"),
            stream(1, .subtitle, "ass")
        ])

        let plan = CompatibilityEngine.plan(for: info, settings: ConversionSettings())

        XCTAssertEqual(plan.streamPlans[1].subtitleAction, .movText)
        XCTAssertTrue(plan.warnings.contains(.assStylingLost(stream: "subtitle ass")))
        XCTAssertTrue(plan.isLossless)
    }

    func testResolvingDecisions() {
        let info = makeInfo([
            stream(0, .video, "h264"),
            stream(2, .subtitle, "hdmv_pgs_subtitle")
        ])
        let plan = CompatibilityEngine.plan(for: info, settings: ConversionSettings())

        let resolved = CompatibilityEngine.resolving(plan: plan, with: [2: .burnIn])

        XCTAssertEqual(resolved.streamPlans[1].subtitleAction, .burnIn)
        XCTAssertFalse(resolved.needsUserDecision)
        XCTAssertFalse(resolved.isLossless)
    }

    func testHEVCSettingsEncoderIsUsedForReencode() {
        var settings = ConversionSettings()
        settings.videoEncoder = .hevc
        let info = makeInfo([stream(0, .video, "av1")])

        let plan = CompatibilityEngine.plan(for: info, settings: settings)

        XCTAssertEqual(plan.streamPlans[0].videoAction, .reencode(encoder: "hevc_videotoolbox", crf: 18))
    }

    func testDataStreamsAreDroppedWithWarning() {
        let info = makeInfo([
            stream(0, .video, "h264"),
            stream(1, .other, "bin_data")
        ])

        let plan = CompatibilityEngine.plan(for: info, settings: ConversionSettings())

        XCTAssertEqual(plan.mappedStreamCount, 1)
        XCTAssertTrue(plan.warnings.contains(.droppedStream(stream: "other bin_data")))
    }
}
