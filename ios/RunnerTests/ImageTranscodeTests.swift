#if DEBUG
  import CoreGraphics
  import Flutter
  import Foundation
  import ImageIO
  import UniformTypeIdentifiers
  import XCTest

  @testable import Runner

  /// 不依赖相册权限或外部样本；走实际通道处理器，检查磁盘输出而不只检查返回值。
  final class ImageTranscodeTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString)

    override func setUpWithError() throws {
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
      try FileManager.default.removeItem(at: root)
    }

    private func invoke(
      _ method: String, _ source: URL, _ target: URL, options: [String: Int] = [:]
    ) -> Any? {
      let done = expectation(description: method)
      done.assertForOverFulfill = true
      var response: Any?
      var args: [String: Any] = options
      args["source"] = source.path
      args["target"] = target.path
      ImageTranscode().handle(FlutterMethodCall(methodName: method, arguments: args)) { value in
        XCTAssertTrue(Thread.isMainThread)
        response = value
        done.fulfill()
      }
      wait(for: [done], timeout: 10)
      return response
    }

    private func sample(_ type: UTType, orientation: Int = 6, alpha: Bool = false) throws -> URL {
      let context = try XCTUnwrap(
        CGContext(
          data: nil, width: 256, height: 128, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
        ))
      context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
      context.setFillColor(red: 0, green: 0, blue: 1, alpha: alpha ? 0.5 : 1)
      context.fill(CGRect(x: 128, y: 0, width: 128, height: 128))
      // 刻意让后缀和 HEIC 内容不符。
      let url = root.appendingPathComponent("相片 \(UUID().uuidString).jpg")
      let destination = try XCTUnwrap(
        CGImageDestinationCreateWithURL(
          url as CFURL, type.identifier as CFString, 1, nil
        ))
      let metadata: [CFString: Any] = [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Test camera"],
        kCGImagePropertyExifDictionary: [
          kCGImagePropertyExifDateTimeOriginal: "2024:05:06 07:08:09",
          kCGImagePropertyExifOffsetTimeOriginal: "+08:00",
        ],
        kCGImagePropertyGPSDictionary: [
          kCGImagePropertyGPSLatitude: 30.25, kCGImagePropertyGPSLatitudeRef: "N",
          kCGImagePropertyGPSLongitude: 120.5, kCGImagePropertyGPSLongitudeRef: "E",
        ],
      ]
      CGImageDestinationAddImage(
        destination, try XCTUnwrap(context.makeImage()), metadata as CFDictionary)
      XCTAssertTrue(CGImageDestinationFinalize(destination))
      return url
    }

    func testToJpegRotatesHeicPreservesCaptureTagsAndLeavesVideoForDart() throws {
      let source = try sample(.heic)
      var original = try Data(contentsOf: source)
      original.append(contentsOf: [0, 0, 0, 24] + Array("mpvd".utf8))
      original.append(contentsOf: [0, 0, 0, 16] + Array("ftypmp42".utf8) + [0, 0, 0, 0])
      try original.write(to: source)
      let target = root.appendingPathComponent("still.jpg")
      let size = invoke("toJpeg", source, target, options: ["maxSide": 32])
      XCTAssertEqual(size as? [String: Int], ["width": 128, "height": 256])
      XCTAssertEqual(try Data(contentsOf: source), original)
      XCTAssertEqual(try Data(contentsOf: target).suffix(2), Data([0xFF, 0xD9]))

      let jpeg = try XCTUnwrap(CGImageSourceCreateWithURL(target as CFURL, nil))
      XCTAssertEqual(CGImageSourceGetType(jpeg) as String?, UTType.jpeg.identifier)
      let tags = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(jpeg, 0, nil) as? [CFString: Any])
      XCTAssertEqual(tags[kCGImagePropertyOrientation] as? Int, 1)
      let exif = try XCTUnwrap(tags[kCGImagePropertyExifDictionary] as? [CFString: Any])
      XCTAssertEqual(exif[kCGImagePropertyExifPixelXDimension] as? Int, 128)
      XCTAssertEqual(exif[kCGImagePropertyExifPixelYDimension] as? Int, 256)
      XCTAssertEqual(exif[kCGImagePropertyExifDateTimeOriginal] as? String, "2024:05:06 07:08:09")
      XCTAssertEqual(exif[kCGImagePropertyExifOffsetTimeOriginal] as? String, "+08:00")
      let tiff = try XCTUnwrap(tags[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
      XCTAssertEqual(tiff[kCGImagePropertyTIFFModel] as? String, "Test camera")
      XCTAssertEqual(tiff[kCGImagePropertyTIFFOrientation] as? Int, 1)
      let gps = try XCTUnwrap(tags[kCGImagePropertyGPSDictionary] as? [CFString: Any])
      XCTAssertEqual(gps[kCGImagePropertyGPSLatitude] as? Double, 30.25)
      XCTAssertEqual(gps[kCGImagePropertyGPSLongitude] as? Double, 120.5)
    }

    func testCompressMirrorsJpegCapsSideAndClampsQualityWithoutUpscaling() throws {
      let source = try sample(.jpeg, orientation: 2)
      func compressed(_ quality: Int) throws -> Data {
        let target = root.appendingPathComponent("q\(quality).jpg")
        let size = invoke(
          "compress", source, target, options: ["maxSide": 128, "quality": quality])
        XCTAssertEqual(size as? [String: Int], ["width": 128, "height": 64])
        return try Data(contentsOf: target)
      }
      let low = try compressed(30)
      XCTAssertEqual(try compressed(0), low)
      let high = try compressed(100)
      XCTAssertEqual(try compressed(120), high)
      XCTAssertNotEqual(low, high)
      let jpeg = try XCTUnwrap(CGImageSourceCreateWithData(high as CFData, nil))
      let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(jpeg, 0, nil))
      XCTAssertEqual(image.width, 128)
      XCTAssertEqual(image.height, 64)
      // 左半边原来是红色，镜像后采样应为蓝色，不能只改 EXIF 标签。
      let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: 32, y: 32, width: 1, height: 1)))
      let probe = try XCTUnwrap(
        CGContext(
          data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
      probe.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      let rgb = try XCTUnwrap(probe.data).assumingMemoryBound(to: UInt8.self)
      XCTAssertGreaterThan(rgb[2], rgb[0])
      let target = root.appendingPathComponent("large.jpg")
      let size = invoke("compress", source, target, options: ["maxSide": 1920])
      XCTAssertEqual(size as? [String: Int], ["width": 256, "height": 128])
    }

    func testCompressDecodesHeicAndRejectsTransparentPng() throws {
      let target = root.appendingPathComponent("new.jpg")
      let alpha = try sample(.png, alpha: true)
      XCTAssertEqual((invoke("compress", alpha, target) as? FlutterError)?.code, "transcode_failed")
      XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
      let size = invoke(
        "compress", try sample(.heic), target, options: ["maxSide": 128, "quality": 80])
      XCTAssertEqual(size as? [String: Int], ["width": 64, "height": 128])
    }

    func testTruncatedInputAndOccupiedTargetsNeverClobberFiles() throws {
      let target = root.appendingPathComponent("new.jpg")
      for type: UTType in [.heic, .jpeg] {
        let source = try sample(type)
        let bytes = try Data(contentsOf: source)
        let cut = bytes.prefix(bytes.count * 9 / 10)
        try cut.write(to: source)
        XCTAssertEqual(
          (invoke("toJpeg", source, target) as? FlutterError)?.code, "transcode_failed")
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertEqual(try Data(contentsOf: source), cut)
      }
      let source = try sample(.heic)
      let before = try Data(contentsOf: source)
      try Data([42]).write(to: target)
      for occupied in [source, target] {
        XCTAssertEqual(
          (invoke("toJpeg", source, occupied) as? FlutterError)?.code, "transcode_failed")
      }
      XCTAssertEqual(try Data(contentsOf: source), before)
      XCTAssertEqual(try Data(contentsOf: target), Data([42]))
    }

    func testChannelDistinguishesMissingArgumentsFromUnknownMethods() {
      let plugin = ImageTranscode()
      let missing = FlutterMethodCall(methodName: "compress", arguments: ["source": "image.heic"])
      var reply: Any?
      plugin.handle(missing) { reply = $0 }
      XCTAssertEqual((reply as? FlutterError)?.code, "invalid_arguments")
      plugin.handle(FlutterMethodCall(methodName: "unknown", arguments: nil)) { reply = $0 }
      XCTAssertTrue(reply as AnyObject === FlutterMethodNotImplemented)
    }
  }
#endif
