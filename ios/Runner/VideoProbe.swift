import AVFoundation
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 本地文件的只读探测和有界取帧。AVFoundation 的同步读取只在后台队列执行；
/// 扫描和转码校验共用同一套可读性及显示尺寸判断，不创建播放器。
struct VideoProbe {
  let asset: AVURLAsset
  let video: AVAssetTrack
  let duration: Double
  let displaySize: CGSize
  let bitrate: Int

  static func localURL(_ path: String) -> URL? {
    guard !path.utf8.contains(0) else { return nil }
    // 普通路径里的 #、% 不是 URL 转义；只有 file:// 输入才做 URL 解码。
    if path.hasPrefix("/") { return URL(fileURLWithPath: path, isDirectory: false) }
    guard path.hasPrefix("file://"), let url = URL(string: path),
          [nil, "", "localhost"].contains(url.host), url.path.hasPrefix("/"),
          !url.path.utf8.contains(0) else { return nil }
    return url
  }

  init?(_ url: URL) {
    guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
          values.isRegularFile == true, let bytes = values.fileSize, bytes > 0 else { return nil }
    let asset = AVURLAsset(url: url, options: [
      AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
    ])
    guard asset.isReadable, !asset.hasProtectedContent,
          let video = asset.tracks(withMediaType: .video).first, video.isDecodable else { return nil }
    let duration = asset.duration.seconds
    let bounds = CGRect(origin: .zero, size: video.naturalSize).applying(video.preferredTransform)
    // 不信任容器中的非数/极端值，避免坏文件在浮点转 Int 时触发 trap。
    guard duration > 0, duration.isFinite, duration * 1000 < Double(Int.max),
          video.timeRange.duration.seconds > 0,
          (1...65535).contains(bounds.width), (1...65535).contains(bounds.height) else { return nil }
    self.asset = asset
    self.video = video
    self.duration = duration
    displaySize = bounds.size
    // StorageVideoInfo 的口径是整个文件，不是视频轨自己的 estimatedDataRate。
    bitrate = Int(exactly: (Double(bytes) * 8 / duration).rounded()) ?? 0
  }

  var info: [String: Int] {
    [
      "width": Int(displaySize.width.rounded()), "height": Int(displaySize.height.rounded()),
      "durationMs": max(1, Int((duration * 1000).rounded())), "bitrate": bitrate,
    ]
  }

  func thumbnail(to target: URL, maxSide: Int) -> Bool {
    guard let output = VideoOutput(target: target, extension: "jpg") else { return false }
    defer { output.discard() }
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    let limit = min(2048, max(1, maxSide))
    generator.maximumSize = CGSize(width: limit, height: limit)
    // 短视频避免越过片尾；长视频避开开头黑帧。失败再试一次，不回退到原尺寸。
    let times = duration <= 1.2 ? [0, duration / 2] : [1.0, 0]
    for seconds in times {
      let time = CMTime(seconds: seconds, preferredTimescale: 600)
      guard let image = try? generator.copyCGImage(at: time, actualTime: nil),
            max(image.width, image.height) <= limit else { continue }
      guard let jpeg = CGImageDestinationCreateWithURL(
        output.staging as CFURL, UTType.jpeg.identifier as CFString, 1, nil
      ) else { return false }
      CGImageDestinationAddImage(
        jpeg, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
      )
      return CGImageDestinationFinalize(jpeg) && output.publish()
    }
    return false
  }
}

/// 只拥有随机的同目录暂存文件。即使两个请求同时通过存在性检查，或目标与
/// 原件经路径别名指向同一文件，发布也绝不能替换已有目录项。
struct VideoOutput {
  let staging: URL
  private let target: URL

  init?(target: URL, extension suffix: String) {
    let files = FileManager.default
    let directory = target.deletingLastPathComponent()
    guard !files.fileExists(atPath: target.path),
          (try? files.createDirectory(at: directory, withIntermediateDirectories: true)) != nil
    else { return nil }
    self.target = target
    staging = directory.appendingPathComponent(".\(UUID().uuidString).\(suffix)", isDirectory: false)
  }

  func publish() -> Bool {
    guard let size = try? staging.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0
    else { return false }
    return renamex_np(staging.path, target.path, UInt32(RENAME_EXCL)) == 0
  }

  func discard() { unlink(staging.path) }
}
