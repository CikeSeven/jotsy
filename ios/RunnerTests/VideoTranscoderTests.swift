#if DEBUG
  import AVFoundation
  import XCTest
  @testable import Runner

  /// 测试只写入私有临时目录。使用系统编码器合成短片，不访问相机或系统相册。
  final class VideoTranscoderTests: XCTestCase {
    private let preset = VideoTranscodePreset(
      shortSide: 64, videoBitrate: 160_000, audioBitrate: 96_000)

    private func workspace() throws -> URL {
      let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
      addTeardownBlock { try FileManager.default.removeItem(at: root) }
      return root
    }

    func testRotatedClipKeepsDisplayOrientationAndSilentTrackLayout() throws {
      let root = try workspace()
      let source = root.appendingPathComponent("Test #1.mov")
      let target = root.appendingPathComponent("out.mp4")
      try makeSilentMovie(source)
      let before = try Data(contentsOf: source)
      let done = expectation(description: "published")
      var progress: [Double] = []
      let task = VideoTranscoder(progress: { progress.append($0) }) { result in
        XCTAssertEqual(try? result.get(), true)
        done.fulfill()
      }
      task.start(source: source, target: target, preset: preset)
      withExtendedLifetime(task) { wait(for: [done], timeout: 30) }
      XCTAssertEqual(progress.last, 1)
      let probe = try XCTUnwrap(VideoProbe(target))
      XCTAssertEqual(probe.displaySize, CGSize(width: 64, height: 96))
      XCTAssertTrue(probe.asset.tracks(withMediaType: .audio).isEmpty)
      XCTAssertTrue(probe.thumbnail(to: root.appendingPathComponent("thumb.jpg"), maxSide: 64))
      XCTAssertEqual(try Data(contentsOf: source), before)
    }

    func testCancellationDuringEncodingLeavesOnlyTheOriginal() throws {
      let root = try workspace()
      let source = root.appendingPathComponent("in.mov")
      try makeSilentMovie(source, frameCount: 120)
      let original = try Data(contentsOf: source)
      let done = expectation(description: "cancelled during encoding")
      done.assertForOverFulfill = true
      weak var active: VideoTranscoder?
      let task = VideoTranscoder(progress: { value in
        XCTAssertLessThan(value, 1)
        active?.cancel()
      }) { result in
        XCTAssertEqual(try? result.get(), false)
        done.fulfill()
      }
      active = task
      task.start(source: source, target: root.appendingPathComponent("out.mp4"), preset: preset)
      withExtendedLifetime(task) { wait(for: [done], timeout: 20) }
      XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["in.mov"])
      XCTAssertEqual(try Data(contentsOf: source), original)
    }

    func testFailedPublishDoesNotOverwriteACompetingFile() throws {
      let root = try workspace()
      let url = root.appendingPathComponent("out.mp4")
      let output = try XCTUnwrap(VideoOutput(target: url, extension: "mp4"))
      try Data([1]).write(to: output.staging)
      try Data([2]).write(to: url)
      XCTAssertFalse(output.publish())
      output.discard()
      XCTAssertFalse(FileManager.default.fileExists(atPath: output.staging.path))
      XCTAssertEqual(try Data(contentsOf: url), Data([2]))
    }

    func testEarlyCancellationOnlyAnswersOnceAndLeavesNoFile() throws {
      let root = try workspace()
      let done = expectation(description: "cancelled")
      done.assertForOverFulfill = true
      let task = VideoTranscoder(progress: { _ in XCTFail("cancelled") }) { result in
        XCTAssertEqual(try? result.get(), false)
        done.fulfill()
      }
      task.cancel()
      task.start(
        source: root.appendingPathComponent("in.mov"),
        target: root.appendingPathComponent("out.mp4"), preset: preset)
      task.cancel()
      withExtendedLifetime(task) { wait(for: [done], timeout: 5) }
      XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
    }

    private func makeSilentMovie(_ url: URL, frameCount: Int = 8) throws {
      let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
      let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
          AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 192, AVVideoHeightKey: 128,
        ])
      input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 128, ty: 0)
      let frames = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [
          kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
          kCVPixelBufferWidthKey as String: 192, kCVPixelBufferHeightKey as String: 128,
        ])
      writer.add(input)
      XCTAssertTrue(writer.startWriting())
      writer.startSession(atSourceTime: .zero)
      let pool = try XCTUnwrap(frames.pixelBufferPool)
      for index in 0..<frameCount {
        var pixel: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel), kCVReturnSuccess)
        let frame = try XCTUnwrap(pixel)
        CVPixelBufferLockBaseAddress(frame, [])
        memset(
          CVPixelBufferGetBaseAddress(frame)!, Int32(index * 24), CVPixelBufferGetDataSize(frame))
        CVPixelBufferUnlockBaseAddress(frame, [])
        let deadline = Date().addingTimeInterval(5)
        while !input.isReadyForMoreMediaData && writer.status == .writing && Date() < deadline {
          Thread.sleep(forTimeInterval: 0.01)
        }
        guard input.isReadyForMoreMediaData,
          frames.append(frame, withPresentationTime: CMTime(value: Int64(index), timescale: 8))
        else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
      }
      input.markAsFinished()
      let written = expectation(description: "source")
      writer.finishWriting { written.fulfill() }
      wait(for: [written], timeout: 15)
      XCTAssertEqual(writer.status, .completed)
    }
  }
#endif
