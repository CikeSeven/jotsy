import CoreGraphics
import Darwin
import Flutter
import Foundation
import ImageIO
import UniformTypeIdentifiers
import os

/// `image_transcode` 只读源文件，只向新路径发布完整的静态 JPEG，返回归正后的像素尺寸。
/// 实况视频的识别、重封装及失败回退由 Dart 负责；不能把单张图的失败报成平台不支持。
final class ImageTranscode: NSObject, FlutterPlugin {
  // 各个 engine 和两种入口共用串行队列，每张图完成即释放 ImageIO 的临时对象。
  private static let queue = DispatchQueue(
    label: "com.jotsy.diary.image_transcode", qos: .userInitiated, autoreleaseFrequency: .workItem
  )

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/image_transcode", binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(ImageTranscode(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let compress = call.method == "compress"
    guard compress || call.method == "toJpeg" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
      let source = args["source"] as? String, let target = args["target"] as? String,
      !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !source.contains("\0"),
      !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !target.contains("\0")
    else {
      result(
        FlutterError(
          code: "invalid_arguments", message: "source and target are required.", details: nil))
      return
    }
    let maxSide = compress ? args["maxSide"] as? Int : nil
    let quality = compress ? min(100, max(30, args["quality"] as? Int ?? 92)) : 92
    Self.queue.async {
      let size = Self.encode(
        source: URL(fileURLWithPath: source, isDirectory: false),
        target: URL(fileURLWithPath: target, isDirectory: false),
        compress: compress, maxSide: maxSide, quality: quality
      )
      DispatchQueue.main.async {
        if let size {
          result(size)
        } else {
          result(
            FlutterError(code: "transcode_failed", message: "Cannot transcode image.", details: nil)
          )
        }
      }
    }
  }

  private static func encode(
    source: URL, target: URL, compress: Bool, maxSide: Int?, quality: Int
  ) -> [String: Int]? {
    let noCache = [kCGImageSourceShouldCache: false] as CFDictionary
    guard !FileManager.default.fileExists(atPath: target.path),
      (try? source.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
      let input = CGImageSourceCreateWithURL(source as CFURL, noCache),
      let type = CGImageSourceGetType(input) as String?, type != UTType.gif.identifier,
      CGImageSourceGetStatus(input) == .statusComplete
    else { return nil }
    let count = CGImageSourceGetCount(input)
    let index = CGImageSourceGetPrimaryImageIndex(input)
    // HEIF 集合的主图不一定是第 0 张；存储管理则只允许单帧、不带透明通道的图。
    let heif = type == UTType.heic.identifier || type == UTType.heif.identifier
    guard index < count, count == 1 || (!compress && heif),
      let properties = CGImageSourceCopyPropertiesAtIndex(input, index, noCache)
        as? [CFString: Any],
      properties[kCGImagePropertyHasAlpha] as? Bool != true,
      let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
      let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0,
      (try? isIntact(source, type: type)) == true,
      let limit = decodeLimit(width: width, height: height, maxSide: maxSide)
    else { return nil }

    // 从主图按目标尺寸解码并一次应用旋转和镜像，避免取到内嵌的小预览图，或另开全尺寸画布。
    var options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: limit,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceShouldAllowFloat: false,
    ]
    if #available(iOS 17.0, *) {
      options[kCGImageSourceDecodeRequest] = kCGImageSourceDecodeToSDR
    }
    guard let image = CGImageSourceCreateThumbnailAtIndex(input, index, options as CFDictionary),
      CGImageSourceGetStatusAtIndex(input, index) == .statusComplete,
      max(image.width, image.height) <= limit
    else { return nil }

    let staging = target.deletingLastPathComponent().appendingPathComponent(
      ".\(UUID().uuidString).jpg")
    defer { try? FileManager.default.removeItem(at: staging) }
    guard
      let output = CGImageDestinationCreateWithURL(
        staging as CFURL, UTType.jpeg.identifier as CFString, 1, nil
      )
    else { return nil }
    var tags = captureMetadata(properties, image: image)
    tags[kCGImageDestinationLossyCompressionQuality] = Double(quality) / 100
    CGImageDestinationAddImage(output, image, tags as CFDictionary)
    // 检查目标与发布之间可能有别的导入抢占同名路径；绝不先删目标，也不覆盖硬链接或原图。
    guard CGImageDestinationFinalize(output),
      (try? isIntact(staging, type: UTType.jpeg.identifier)) == true,
      renamex_np(staging.path, target.path, UInt32(RENAME_EXCL)) == 0
    else { return nil }
    return ["width": image.width, "height": image.height]
  }

  private static func decodeLimit(width: Int, height: Int, maxSide: Int?) -> Int? {
    // 与 Android 的 24 / 50 MP 上限一致；另按当下可用内存为解码、变换和编码留出余量。
    let lowMemory = ProcessInfo.processInfo.physicalMemory <= 3 * 1024 * 1024 * 1024
    var budget = lowMemory ? 24_000_000 : 50_000_000
    let available = os_proc_available_memory()
    if available > 0 {
      // 进程已逼近上限时保留原件，不能把一张大图永久替换成极小的缩略图。
      guard available >= 64 * 1024 * 1024 else { return nil }
      budget = min(budget, available / 16)
    }
    let scale = min(1, sqrt(Double(budget) / (Double(width) * Double(height))))
    var side = min(65_500, max(1, Int(Double(max(width, height)) * scale)))
    if let maxSide, maxSide > 0 { side = min(side, maxSide) }
    return side
  }

  // ImageIO 有时会为截断的图补灰块，仍返回 statusComplete。只读 JPEG 结束标记或
  // HEIF 顶层盒的声明长度，不读入像素数据，也不在原生端解析或复制 Motion Photo 视频。
  private static func isIntact(_ url: URL, type: String) throws -> Bool {
    let jpeg = type == UTType.jpeg.identifier
    guard
      jpeg || type == UTType.heic.identifier || type == UTType.heif.identifier
        || type == "public.avif"
    else { return true }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let length = try file.seekToEnd()
    guard length >= 8 else { return false }
    if jpeg {
      try file.seek(toOffset: length - 2)
      return try file.read(upToCount: 2) == Data([0xFF, 0xD9])
    }
    var offset: UInt64 = 0
    for _ in 0..<128 {
      try file.seek(toOffset: offset)
      guard let header = try file.read(upToCount: 16), header.count >= 8 else { return false }
      var size = header.prefix(4).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
      if size == 0 { return true }  // 该盒延伸到文件末尾。
      if size == 1 {
        guard header.count == 16 else { return false }
        size = header.suffix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        guard size >= 16 else { return false }
      }
      guard size >= 8, size <= length - offset else { return false }
      offset += size
      if offset == length { return true }
    }
    return false
  }

  private static func captureMetadata(_ source: [CFString: Any], image: CGImage) -> [CFString: Any]
  {
    // 与 Android 一样只携带拍摄信息；旧方向、缩略图、厂商私有数据和实况 XMP 不可照搬。
    func select(_ group: CFString, _ keys: [CFString]) -> [CFString: Any] {
      guard let values = source[group] as? [CFString: Any] else { return [:] }
      return values.filter { keys.contains($0.key) }
    }
    var tiff = select(
      kCGImagePropertyTIFFDictionary,
      [
        kCGImagePropertyTIFFDateTime, kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel,
      ])
    tiff[kCGImagePropertyTIFFOrientation] = 1
    var exif = select(
      kCGImagePropertyExifDictionary,
      [
        kCGImagePropertyExifDateTimeOriginal, kCGImagePropertyExifDateTimeDigitized,
        kCGImagePropertyExifOffsetTime, kCGImagePropertyExifOffsetTimeOriginal,
        kCGImagePropertyExifOffsetTimeDigitized, kCGImagePropertyExifSubsecTime,
        kCGImagePropertyExifSubsecTimeOriginal, kCGImagePropertyExifSubsecTimeDigitized,
        kCGImagePropertyExifLensMake, kCGImagePropertyExifLensModel,
        kCGImagePropertyExifExposureTime,
        kCGImagePropertyExifFNumber, kCGImagePropertyExifISOSpeedRatings,
        kCGImagePropertyExifISOSpeed,
        kCGImagePropertyExifFocalLength, kCGImagePropertyExifFocalLenIn35mmFilm,
        kCGImagePropertyExifFlash, kCGImagePropertyExifWhiteBalance,
      ])
    exif[kCGImagePropertyExifPixelXDimension] = image.width
    exif[kCGImagePropertyExifPixelYDimension] = image.height
    let gps = select(
      kCGImagePropertyGPSDictionary,
      [
        kCGImagePropertyGPSLatitude, kCGImagePropertyGPSLatitudeRef,
        kCGImagePropertyGPSLongitude, kCGImagePropertyGPSLongitudeRef,
        kCGImagePropertyGPSAltitude, kCGImagePropertyGPSAltitudeRef,
        kCGImagePropertyGPSTimeStamp, kCGImagePropertyGPSDateStamp,
        kCGImagePropertyGPSProcessingMethod,
        kCGImagePropertyGPSImgDirection, kCGImagePropertyGPSImgDirectionRef,
      ])
    var tags: [CFString: Any] = [
      kCGImagePropertyOrientation: 1, kCGImagePropertyTIFFDictionary: tiff,
      kCGImagePropertyExifDictionary: exif,
    ]
    if !gps.isEmpty { tags[kCGImagePropertyGPSDictionary] = gps }
    return tags
  }
}
