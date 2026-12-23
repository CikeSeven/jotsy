import Flutter
import Foundation

/// NativeMediaCompressor 的 iOS 入口。主线程只分发请求、管理任务身份和回复
/// Flutter；批量探测不占用取帧队列，转码另有独立的串行读写队列。
final class VideoTools: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private let scan = DispatchQueue(label: "com.jotsy.diary.video.scan", qos: .utility)
  private let posters = DispatchQueue(label: "com.jotsy.diary.video.posters", qos: .userInitiated)
  private var active: (id: Int, job: VideoTranscoder)?
  private var detached = false

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/video_tools", binaryMessenger: registrar.messenger()
    )
    let instance = VideoTools(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.publish(instance)
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    detached = true
    active?.job.cancel()
    active = nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "deviceSpace":
      background(on: scan, result: result) { DeviceSpace.read() }
    case "probe":
      background(on: scan, result: result) {
        var infos: [String: [String: Int]] = [:]
        for case let path as String in args["paths"] as? [Any] ?? [] {
          autoreleasepool {
            if let url = VideoProbe.localURL(path), let probe = VideoProbe(url) {
              infos[path] = probe.info
            }
          }
        }
        return infos
      }
    case "thumbnail", "transcode":
      guard let rawSource = args["source"] as? String, let source = VideoProbe.localURL(rawSource),
            let rawTarget = args["target"] as? String, let target = VideoProbe.localURL(rawTarget)
      else {
        result(FlutterError(code: "invalid_arguments", message: "Expected local file paths.", details: nil))
        return
      }
      if call.method == "thumbnail" {
        let maxSide = args["maxSide"] as? Int ?? 320
        background(on: posters, result: result) {
          VideoProbe(source)?.thumbnail(to: target, maxSide: maxSide) ?? false
        }
      } else {
        transcode(source: source, target: target, args: args, result: result)
      }
    case "cancel":
      if let id = Self.jobID(args), id == active?.id { active?.job.cancel() }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func background(
    on queue: DispatchQueue, result: @escaping FlutterResult, work: @escaping () -> Any?
  ) {
    queue.async { [weak self] in
      let value = autoreleasepool(invoking: work)
      DispatchQueue.main.async { [weak self] in
        if self?.detached == false { result(value) }
      }
    }
  }

  // Flutter 的布尔值也桥接为 NSNumber；不能把 true 当成 id 1 来取消另一项任务。
  private static func jobID(_ args: [String: Any]) -> Int? {
    guard let value = args["id"] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
          !CFNumberIsFloatType(value), let id = value as? Int, id >= 0 else { return nil }
    return id
  }

  private func transcode(
    source: URL, target: URL, args: [String: Any], result: @escaping FlutterResult
  ) {
    guard let id = Self.jobID(args),
          let shortSide = (args["shortSide"] ?? 720) as? Int, (2...4320).contains(shortSide),
          let videoBitrate = (args["videoBitrate"] ?? 2_500_000) as? Int,
          (1...100_000_000).contains(videoBitrate),
          let audioBitrate = (args["audioBitrate"] ?? 128_000) as? Int,
          (8_000...320_000).contains(audioBitrate) else {
      result(FlutterError(code: "invalid_arguments", message: "Invalid job or preset.", details: nil))
      return
    }
    // Dart 逐个文件调用。包括取消清理在内一次只接受一个任务，不覆盖重复 id 的回调。
    guard active == nil else {
      result(FlutterError(code: "transcode_busy", message: "Already transcoding.", details: nil))
      return
    }
    let preset = VideoTranscodePreset(
      shortSide: shortSide, videoBitrate: videoBitrate, audioBitrate: audioBitrate
    )
    let job = VideoTranscoder(
      progress: { [weak self] value in
        guard let self, self.active?.id == id else { return }
        self.channel.invokeMethod("progress", arguments: ["id": id, "value": value])
      },
      completion: { [weak self] answer in
        guard let self, self.active?.id == id else { return }
        self.active = nil
        switch answer {
        case .success(let ok): result(ok)
        case .failure(let error):
          result(FlutterError(code: "transcode_failed", message: error.rawValue, details: nil))
        }
      }
    )
    active = (id, job)
    job.start(source: source, target: target, preset: preset)
  }
}
