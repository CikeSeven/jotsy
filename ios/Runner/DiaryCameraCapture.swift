import AVFoundation
@preconcurrency import Flutter
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// 系统相机一次只交回一张照片或一段视频。主线程管理授权、原生窗口与通道回复；
/// 后台只写私有缓存，不访问相册。成功后暂存文件由 Dart 媒体导入流程接管。
@MainActor
final class DiaryCameraCapture: NSObject, @preconcurrency FlutterPlugin,
  UIImagePickerControllerDelegate, UINavigationControllerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  private final class Request {
    let video: Bool
    let result: FlutterResult
    let scene: UIWindowScene
    var picker: UIImagePickerController?

    init(video: Bool, scene: UIWindowScene, result: @escaping FlutterResult) {
      self.video = video
      self.scene = scene
      self.result = result
    }
  }

  private var registrar: FlutterPluginRegistrar?
  private var active: Request?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/camera_capture", binaryMessenger: registrar.messenger()
    )
    let capture = DiaryCameraCapture()
    capture.registrar = registrar
    registrar.addMethodCallDelegate(capture, channel: channel)
    registrar.publish(capture)  // 引擎销毁时也要撤销尚未完成的请求。
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "capture" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let kind = (call.arguments as? [String: Any])?["kind"] as? String
    guard kind == "image" || kind == "video" else {
      result(FlutterError(code: "invalid_kind", message: nil, details: nil))
      return
    }
    guard active == nil else {
      result(FlutterError(code: "already_active", message: nil, details: nil))
      return
    }
    guard let scene = registrar?.viewController?.viewIfLoaded?.window?.windowScene,
      scene.activationState == .foregroundActive
    else {
      result(unavailable)
      return
    }
    let request = Request(video: kind == "video", scene: scene, result: result)
    active = request
    // 系统权限框只会短暂失活；真正退到后台则不能让相机覆盖 Flutter 应用锁。
    for name in [UIScene.didEnterBackgroundNotification, UIScene.didDisconnectNotification] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(cancel), name: name, object: scene)
    }
    Task { await authorize(request) }
  }

  private var unavailable: FlutterError {
    FlutterError(code: "camera_unavailable", message: nil, details: nil)
  }

  private func authorize(_ request: Request) async {
    let permissions: [AVMediaType] = request.video ? [.video, .audio] : [.video]
    for type in permissions {
      guard active === request else { return }
      let camera = type == .video
      let key = camera ? "NSCameraUsageDescription" : "NSMicrophoneUsageDescription"
      guard let usage = Bundle.main.object(forInfoDictionaryKey: key) as? String, !usage.isEmpty
      else {
        finish(
          request,
          error: FlutterError(code: "capture_failed", message: "Missing \(key)", details: nil))
        return
      }
      let status = AVCaptureDevice.authorizationStatus(for: type)
      // 已拒绝或受限时优先报告权限问题；无硬件时不要弹出无意义的授权框。
      if status == .notDetermined || status == .authorized {
        let available =
          camera
          ? UIImagePickerController.isSourceTypeAvailable(.camera)
          : AVCaptureDevice.default(for: .audio) != nil
        guard available else {
          finish(request, error: unavailable)
          return
        }
      }
      let granted =
        status == .notDetermined
        ? await AVCaptureDevice.requestAccess(for: type) : status == .authorized
      guard active === request else { return }
      guard granted else {
        // 现有各入口共用 camera_permission_denied；细分原因留给权限提示。
        finish(
          request,
          error: FlutterError(
            code: "camera_permission_denied", message: nil,
            details: ["permission": camera ? "camera" : "microphone"]
          ))
        return
      }
    }
    // 授权回调可能早于系统权限框退场，不能在此时争用窗口或误报无相机。
    if request.scene.activationState == .foregroundInactive {
      NotificationCenter.default.addObserver(
        self, selector: #selector(presentCamera), name: UIScene.didActivateNotification,
        object: request.scene
      )
    } else {
      presentCamera()
    }
  }

  @objc private func presentCamera() {
    guard let request = active, request.picker == nil else { return }
    let mediaType = request.video ? UTType.movie.identifier : UTType.image.identifier
    let mode: UIImagePickerController.CameraCaptureMode = request.video ? .video : .photo
    let devices: [UIImagePickerController.CameraDevice] = [.rear, .front]
    guard let host = registrar?.viewController, !host.isBeingDismissed, !host.isBeingPresented,
      host.viewIfLoaded?.window?.windowScene === request.scene,
      request.scene.activationState == .foregroundActive,
      host.presentedViewController == nil, UIImagePickerController.isSourceTypeAvailable(.camera),
      UIImagePickerController.availableMediaTypes(for: .camera)?.contains(mediaType) == true,
      let device = devices.first(where: {
        UIImagePickerController.isCameraDeviceAvailable($0)
          && UIImagePickerController.availableCaptureModes(for: $0)?.contains(
            NSNumber(value: mode.rawValue)) == true
      })
    else {
      finish(request, error: unavailable)
      return
    }
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.cameraDevice = device
    picker.mediaTypes = [mediaType]
    picker.cameraCaptureMode = mode
    if request.video { picker.videoQuality = .typeHigh }
    picker.modalPresentationStyle = .fullScreen
    picker.delegate = self
    request.picker = picker
    host.present(picker, animated: true)
    picker.presentationController?.delegate = self
    if picker.presentingViewController == nil { finish(request, error: unavailable) }
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    guard let request = active, request.picker === picker else { return }
    finish(request)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard let request = active, request.picker === presentationController.presentedViewController
    else { return }
    finish(request)
  }

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    guard let request = active, request.picker === picker else { return }
    picker.delegate = nil
    let media: CameraMedia
    if request.video, let url = info[.mediaURL] as? URL, url.isFileURL {
      media = .movie(url)
    } else if !request.video, let image = info[.originalImage] as? UIImage,
      let pixels = image.cgImage
    {
      media = .photo(pixels, image.imageOrientation.exif)
    } else {
      finish(request, error: FlutterError(code: "capture_failed", message: nil, details: nil))
      return
    }
    // 先接管相机临时视频再关闭 picker，避免退场时原 URL 失效。大文件不进内存。
    Task {
      let staged = await Task.detached(priority: .userInitiated) {
        try? media.stage()
      }.value
      if let staged {
        finish(request, file: staged)
      } else {
        finish(request, error: FlutterError(code: "capture_failed", message: nil, details: nil))
      }
    }
  }

  private func finish(_ request: Request, file: CameraFile? = nil, error: FlutterError? = nil) {
    let reply = {
      // 写盘或退场期间引擎/窗口可能已销毁。旧回调不能回复新请求或遗留未交付的批次。
      guard self.active === request else {
        if let file { DispatchQueue.global(qos: .utility).async { file.discard() } }
        return
      }
      self.active = nil
      NotificationCenter.default.removeObserver(self)
      if let file {
        request.result([
          ["name": file.url.lastPathComponent, "path": file.url.path, "size": file.size]
        ])
      } else {
        request.result(error)
      }
    }
    if let picker = request.picker, picker.presentingViewController != nil, !picker.isBeingDismissed
    {
      picker.delegate = nil
      picker.presentationController?.delegate = nil
      picker.dismiss(animated: true, completion: reply)
    } else {
      reply()
    }
  }

  @objc private func cancel() {
    guard let request = active else { return }
    active = nil
    NotificationCenter.default.removeObserver(self)
    if let picker = request.picker, !picker.isBeingDismissed {
      picker.delegate = nil
      picker.presentationController?.delegate = nil
      picker.dismiss(animated: false)
    }
    request.picker = nil
    request.result(nil)
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    self.registrar = nil
    cancel()
  }
}

private struct CameraFile {
  let url: URL
  let size: Int

  func discard() {
    try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
  }
}

private enum CameraMedia {
  case photo(CGImage, CGImagePropertyOrientation)
  case movie(URL)

  func stage() throws -> CameraFile {
    let fm = FileManager.default
    // 仅接管本应用 tmp 下的相机文件，其他位置的系统文件只读。建目录或移动
    // 失败时仍要清掉已确认归本次拍摄的临时视频，不能递归移动或删除目录。
    var temporaryMovie: URL?
    if case .movie(let source) = self {
      guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let temporary = fm.temporaryDirectory.resolvingSymlinksInPath()
      if source.resolvingSymlinksInPath().path.hasPrefix(temporary.path + "/") {
        temporaryMovie = source
      }
    }
    defer { if let temporaryMovie { try? fm.removeItem(at: temporaryMovie) } }
    // 与 path_provider_foundation 的 getTemporaryDirectory() 精确对齐（不是 tmp）。
    // 只清自己的批次；已交付的文件可能还在导入，进程中断的残留由 Dart 回收。
    guard
      let caches = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true)
        .first
    else { throw CocoaError(.fileNoSuchFile) }
    let batch = URL(fileURLWithPath: caches, isDirectory: true)
      .appendingPathComponent("diary_camera", isDirectory: true)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let stamp = Int(Date().timeIntervalSince1970 * 1000)
    do {
      try fm.createDirectory(at: batch, withIntermediateDirectories: true)
      let url: URL
      switch self {
      case .photo(let pixels, let orientation):
        url = batch.appendingPathComponent("IMG_\(stamp).jpg")
        guard
          let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(
          destination, pixels,
          [
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImagePropertyOrientation: orientation.rawValue,
          ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
      case .movie(let source):
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        url = batch.appendingPathComponent("VID_\(stamp).\(ext)")
        if temporaryMovie != nil {
          try fm.moveItem(at: source, to: url)
          temporaryMovie = nil
        } else {
          try fm.copyItem(at: source, to: url)
        }
      }
      if case .movie = self {
        // 非空的 MOV 也可能只写完容器头。入库前确认视频能播放，且没有
        // 损坏的音轨；系统交回的合法无声片段仍可用，不因缺少音轨丢弃画面。
        guard let probe = VideoProbe(url), probe.asset.isPlayable,
          probe.asset.tracks(withMediaType: .audio).allSatisfy({
            $0.isDecodable && $0.timeRange.duration.seconds > 0
          })
        else { throw CocoaError(.fileReadCorruptFile) }
      }
      let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
      guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
        throw CocoaError(.fileReadCorruptFile)
      }
      return CameraFile(url: url, size: size)
    } catch {
      try? fm.removeItem(at: batch)
      throw error
    }
  }
}

extension UIImage.Orientation {
  // UIImage 与 EXIF 的枚举值不对应，尤其要保留前置摄像头的镜像方向。
  fileprivate var exif: CGImagePropertyOrientation {
    switch self {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }
}
