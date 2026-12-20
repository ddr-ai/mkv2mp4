@testable import mkv2mp4
import XCTest

final class ConversionArgumentBuilderTests: XCTestCase {
    private func stream(_ id: Int, _ type: StreamType, _ codec: String) -> StreamInfo {
        StreamInfo(
            id: id,
            type: type,
            codecName: codec,
            duration: 100,
            startTime: 0,
            language: "eng",
            title: nil
        )
    }

    private func makePlan(
        _ streams: [StreamInfo],
        settings: ConversionSettings = ConversionSettings()
    ) -> ConversionPlan {
        let info = MediaInfo(formatDuration: 100, streams: streams)
        return CompatibilityEngine.plan(for: info, settings: settings)
    }

    private func build(_ plan: ConversionPlan) throws -> [String] {
        try ConversionArgumentBuilder.arguments(
            input: URL(fileURLWithPath: "/tmp/in file.mkv"),
            output: URL(fileURLWithPath: "/tmp/out.mp4"),
            plan: plan
        )
    }

    func testRemuxArguments() throws {
        let plan = makePlan([
            stream(0, .video, "h264"),
            stream(1, .audio, "aac"),
            stream(2, .subtitle, "subrip")
        ])

        let args = try build(plan)
        let joined = args.joined(separator: " ")

        XCTAssertTrue(joined.contains("-c:v:0 copy"))
        XCTAssertTrue(joined.contains("-c:a:0 copy"))
        XCTAssertTrue(joined.contains("-c:s:0 mov_text"))
        XCTAssertTrue(joined.contains("-map_chapters 0"))
        XCTAssertTrue(joined.contains("-movflags +faststart"))
        XCTAssertTrue(joined.contains("language=eng"))
        XCTAssertEqual(args.last, "/tmp/out.mp4")
    }

    func testNoTimestampOffsetsAreEverUsed() throws {
        let plan = makePlan([
            stream(0, .video, "vp9"),
            stream(1, .audio, "dts"),
            stream(2, .subtitle, "ass")
        ])

        let args = try build(plan)

        XCTAssertFalse(args.contains("-ss"))
        XCTAssertFalse(args.contains("-itsoffset"))
        XCTAssertFalse(args.contains("-output_ts_offset"))
        XCTAssertFalse(args.contains("-avoid_negative_ts"))
    }

    func testPerStreamAudioIndices() throws {
        let plan = makePlan([
            stream(0, .video, "h264"),
            stream(1, .audio, "aac"),
            stream(2, .audio, "dts")
        ])

        let args = try build(plan)
        let joined = args.joined(separator: " ")

        XCTAssertTrue(joined.contains("-c:a:0 copy"))
        XCTAssertTrue(joined.contains("-c:a:1 aac"))
        XCTAssertTrue(joined.contains("-b:a:1 256k"))
        XCTAssertTrue(joined.contains("-map 0:1"))
        XCTAssertTrue(joined.contains("-map 0:2"))
    }

    func testUnresolvedDecisionThrows() {
        let plan = makePlan([
            stream(0, .video, "h264"),
            stream(1, .subtitle, "hdmv_pgs_subtitle")
        ])

        XCTAssertThrowsError(try build(plan))
    }

    func testBurnInForcesVideoReencodeAndOverlay() throws {
        var settings = ConversionSettings()
        settings.imageSubtitlePolicy = .burn
        let plan = makePlan([
            stream(0, .video, "h264"),
            stream(1, .audio, "aac"),
            stream(2, .subtitle, "hdmv_pgs_subtitle")
        ], settings: settings)

        let args = try build(plan)
        let joined = args.joined(separator: " ")

        XCTAssertTrue(joined.contains("-filter_complex"))
        XCTAssertTrue(joined.contains("overlay"))
        XCTAssertTrue(joined.contains("-c:v:0 h264_videotoolbox"))
        XCTAssertTrue(joined.contains("-b:v:0 8000k"))
        XCTAssertFalse(joined.contains("-crf:v:0"))
        XCTAssertFalse(joined.contains("-preset:v:0"))
        XCTAssertFalse(joined.contains("-c:s:0"))
        XCTAssertFalse(plan.isLossless)
        // Audio still copies untouched during a subtitle burn-in.
        XCTAssertTrue(joined.contains("-c:a:0 copy"))
    }

    func testSkippedSubtitlesAreNotMapped() throws {
        var settings = ConversionSettings()
        settings.imageSubtitlePolicy = .skip
        let plan = makePlan([
            stream(0, .video, "h264"),
            stream(1, .subtitle, "dvd_subtitle")
        ], settings: settings)

        let args = try build(plan)
        let joined = args.joined(separator: " ")

        XCTAssertFalse(joined.contains("-map 0:1"))
        XCTAssertFalse(joined.contains("mov_text"))
    }

    func testVideoToolboxUsesBitrateInsteadOfCRF() throws {
        let plan = makePlan([stream(0, .video, "vp9")])

        let args = try build(plan)
        let joined = args.joined(separator: " ")

        XCTAssertTrue(joined.contains("-c:v:0 h264_videotoolbox"))
        XCTAssertTrue(joined.contains("-b:v:0 8000k"))
        XCTAssertFalse(joined.contains("-crf"))
        XCTAssertFalse(joined.contains("-preset"))
    }

    func testHEVCVideoToolboxUsesBitrateAndHVC1Tag() throws {
        var settings = ConversionSettings()
        settings.videoEncoder = .hevc
        let plan = makePlan([stream(0, .video, "av1")], settings: settings)

        let args = try build(plan)
        let joined = args.joined(separator: " ")

        XCTAssertTrue(joined.contains("-c:v:0 hevc_videotoolbox"))
        XCTAssertTrue(joined.contains("-b:v:0 4000k"))
        XCTAssertTrue(joined.contains("-tag:v:0 hvc1"))
        XCTAssertFalse(joined.contains("-crf"))
    }

    func testLowerCRFIncreasesVideoToolboxBitrate() {
        let lower = VideoEncoder.bitrateKbps(encoder: "h264_videotoolbox", crf: 12)
        let higher = VideoEncoder.bitrateKbps(encoder: "h264_videotoolbox", crf: 18)

        XCTAssertEqual(lower, higher * 2)
    }
}
