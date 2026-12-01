import Flutter
import UIKit
import UniformTypeIdentifiers

/// iOS 本地备份目录通道：通过系统文件选择器选取文件夹并保存安全作用域书签，
/// 后续列表、写入、读取与删除均在后台队列流式执行。
final class LocalBackupFolder: NSObject, FlutterPlugin, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate {
  private var pendingPickResult: FlutterResult?
  private let ioQueue = DispatchQueue(label: "com.jotsy.diary.localBackupFolder", qos: .userInitiated)
  private let tempPrefix = ".jotsy_tmp_"
  private let tempSuffix = ".part"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/local_backup_folder",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(LocalBackupFolder(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "pickDirectory":
      startPickDirectory(result: result)
    case "checkDirectory":
      handleCheckDirectory(bookmarkBase64: args?["uri"] as? String, result: result)
    case "releaseDirectory":
      result(nil)
    case "listFiles":
      handleListFiles(
        bookmarkBase64: args?["uri"] as? String,
        includeTemp: (args?["includeTemp"] as? Bool) ?? false,
        result: result
      )
    case "writeFile":
      handleWriteFile(
        bookmarkBase64: args?["uri"] as? String,
        sourcePath: args?["sourcePath"] as? String,
        fileName: args?["fileName"] as? String,
        result: result
      )
    case "readFile":
      handleReadFile(
        bookmarkBase64: args?["uri"] as? String,
        documentUri: args?["documentUri"] as? String,
        targetPath: args?["targetPath"] as? String,
        result: result
      )
    case "deleteFile":
      handleDeleteFile(
        bookmarkBase64: args?["uri"] as? String,
        documentUri: args?["documentUri"] as? String,
        result: result
      )
    case "openDirectory":
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startPickDirectory(result: @escaping FlutterResult) {
    guard pendingPickResult == nil else {
      result(FlutterError(code: "already_active", message: "Another folder picker is active.", details: nil))
      return
    }
    guard #available(iOS 14.0, *) else {
      result(FlutterError(code: "unavailable", message: "Folder selection requires iOS 14 or newer.", details: nil))
      return
    }
    guard let presenter = activePresenter() else {
      result(FlutterError(code: "picker_unavailable", message: "No active window for folder selection.", details: nil))
      return
    }
    pendingPickResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.allowsMultipleSelection = false
    picker.delegate = self
    presenter.present(picker, animated: true)
    picker.presentationController?.delegate = self
  }

  private func activePresenter() -> UIViewController? {
    let root: UIViewController?
    if #available(iOS 13.0, *) {
      root = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .filter { $0.activationState == .foregroundActive }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }?.rootViewController
    } else {
      root = UIApplication.shared.keyWindow?.rootViewController
    }
    guard var presenter = root else { return nil }
    while let presented = presenter.presentedViewController {
      presenter = presented
    }
    return presenter.isBeingDismissed ? nil : presenter
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else {
      finishPick(nil)
      return
    }
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed { url.stopAccessingSecurityScopedResource() }
    }
    do {
      let bookmark = try url.bookmarkData(
        options: .minimalBookmark,
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      )
      let name = url.lastPathComponent.isEmpty ? "Backup" : url.lastPathComponent
      finishPick([
        "uri": bookmark.base64EncodedString(),
        "displayPath": name,
        "name": name,
        "storageKind": "apple_bookmark",
      ])
    } catch {
      finishPick(FlutterError(code: "permission_denied", message: error.localizedDescription, details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishPick(nil)
  }

  @available(iOS 13.0, *)
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finishPick(nil)
  }

  private func finishPick(_ value: Any?) {
    guard let result = pendingPickResult else { return }
    pendingPickResult = nil
    result(value)
  }

  private func withResolvedFolder<T>(
    bookmarkBase64: String?,
    result: @escaping FlutterResult,
    block: @escaping (URL) throws -> T
  ) {
    guard let raw = bookmarkBase64, !raw.isEmpty, let data = Data(base64Encoded: raw) else {
      result(FlutterError(code: "invalid_uri", message: "Invalid folder bookmark.", details: nil))
      return
    }
    ioQueue.async {
      var isStale = false
      do {
        let url = try URL(
          resolvingBookmarkData: data,
          options: [],
          relativeTo: nil,
          bookmarkDataIsStale: &isStale
        )
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
          if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let value = try block(url)
        DispatchQueue.main.async { result(value) }
      } catch let error as NSError {
        let code: String
        if error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError {
          code = "storage_full"
        } else if error.domain == NSCocoaErrorDomain &&
          (error.code == NSFileReadNoPermissionError || error.code == NSFileWriteNoPermissionError) {
          code = "permission_denied"
        } else if error.domain == NSCocoaErrorDomain &&
          (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
          code = "folder_not_found"
        } else {
          code = "io_error"
        }
        DispatchQueue.main.async {
          result(FlutterError(code: code, message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func handleCheckDirectory(bookmarkBase64: String?, result: @escaping FlutterResult) {
    guard let raw = bookmarkBase64, !raw.isEmpty, let data = Data(base64Encoded: raw) else {
      result([
        "accessible": false,
        "writable": false,
        "errorCode": "invalid_uri",
      ])
      return
    }
    ioQueue.async {
      var isStale = false
      do {
        let url = try URL(
          resolvingBookmarkData: data,
          options: [],
          relativeTo: nil,
          bookmarkDataIsStale: &isStale
        )
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
          if accessed { url.stopAccessingSecurityScopedResource() }
        }
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        if !exists || !isDir.boolValue {
          DispatchQueue.main.async {
            result([
              "accessible": false,
              "writable": false,
              "errorCode": "folder_not_found",
            ])
          }
          return
        }
        let writable = FileManager.default.isWritableFile(atPath: url.path)
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        var payload: [String: Any] = [
          "accessible": true,
          "writable": writable,
          "displayPath": url.lastPathComponent,
        ]
        if !writable {
          payload["errorCode"] = "permission_denied"
        }
        if let avail = values?.volumeAvailableCapacityForImportantUsage {
          payload["availableBytes"] = avail
        }
        DispatchQueue.main.async { result(payload) }
      } catch {
        DispatchQueue.main.async {
          result([
            "accessible": false,
            "writable": false,
            "errorCode": "permission_revoked",
          ])
        }
      }
    }
  }

  private func handleListFiles(
    bookmarkBase64: String?,
    includeTemp: Bool,
    result: @escaping FlutterResult
  ) {
    withResolvedFolder(bookmarkBase64: bookmarkBase64, result: result) { folderUrl in
      let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
      let urls = try FileManager.default.contentsOfDirectory(
        at: folderUrl,
        includingPropertiesForKeys: keys,
        options: [.skipsSubdirectoryDescendants]
      )
      var items: [[String: Any]] = []
      for fileUrl in urls {
        let values = try? fileUrl.resourceValues(forKeys: Set(keys))
        guard values?.isRegularFile == true else { continue }
        let name = fileUrl.lastPathComponent
        if !includeTemp && name.hasPrefix(self.tempPrefix) && name.hasSuffix(self.tempSuffix) {
          continue
        }
        if name == ".DS_Store" { continue }
        var item: [String: Any] = [
          "fileName": name,
          "remoteId": name,
        ]
        if let size = values?.fileSize {
          item["size"] = size
        }
        if let mod = values?.contentModificationDate {
          item["lastModifiedMs"] = Int64(mod.timeIntervalSince1970 * 1000.0)
        }
        items.append(item)
      }
      return items
    }
  }

  private func handleWriteFile(
    bookmarkBase64: String?,
    sourcePath: String?,
    fileName: String?,
    result: @escaping FlutterResult
  ) {
    guard let srcPath = sourcePath, !srcPath.isEmpty else {
      result(FlutterError(code: "invalid_path", message: "Source path is empty.", details: nil))
      return
    }
    guard let name = fileName, isSafeFileName(name) else {
      result(FlutterError(code: "invalid_name", message: "Invalid file name.", details: nil))
      return
    }
    withResolvedFolder(bookmarkBase64: bookmarkBase64, result: result) { folderUrl in
      let sourceUrl = URL(fileURLWithPath: srcPath)
      let tempUrl = folderUrl.appendingPathComponent(
        "\(self.tempPrefix)\(UUID().uuidString)\(self.tempSuffix)"
      )
      let destUrl = folderUrl.appendingPathComponent(name)
      do {
        try FileManager.default.copyItem(at: sourceUrl, to: tempUrl)
        if FileManager.default.fileExists(atPath: destUrl.path) {
          _ = try FileManager.default.replaceItemAt(destUrl, withItemAt: tempUrl)
        } else {
          try FileManager.default.moveItem(at: tempUrl, to: destUrl)
        }
      } catch {
        try? FileManager.default.removeItem(at: tempUrl)
        throw error
      }
      let attrs = try FileManager.default.attributesOfItem(atPath: destUrl.path)
      let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
      let mod = (attrs[.modificationDate] as? Date) ?? Date()
      return [
        "fileName": name,
        "remoteId": name,
        "size": size,
        "lastModifiedMs": Int64(mod.timeIntervalSince1970 * 1000.0),
      ]
    }
  }

  private func handleReadFile(
    bookmarkBase64: String?,
    documentUri: String?,
    targetPath: String?,
    result: @escaping FlutterResult
  ) {
    guard let name = documentUri, isSafeFileName(name), let dstPath = targetPath, !dstPath.isEmpty else {
      result(FlutterError(code: "invalid_path", message: "Invalid document or target path.", details: nil))
      return
    }
    withResolvedFolder(bookmarkBase64: bookmarkBase64, result: result) { folderUrl in
      let srcUrl = folderUrl.appendingPathComponent(name)
      let dstUrl = URL(fileURLWithPath: dstPath)
      try FileManager.default.createDirectory(
        at: dstUrl.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      if FileManager.default.fileExists(atPath: dstUrl.path) {
        try FileManager.default.removeItem(at: dstUrl)
      }
      try FileManager.default.copyItem(at: srcUrl, to: dstUrl)
      return nil as Any?
    }
  }

  private func handleDeleteFile(
    bookmarkBase64: String?,
    documentUri: String?,
    result: @escaping FlutterResult
  ) {
    guard let name = documentUri, isSafeFileName(name) else {
      result(FlutterError(code: "invalid_name", message: "Invalid file name.", details: nil))
      return
    }
    withResolvedFolder(bookmarkBase64: bookmarkBase64, result: result) { folderUrl in
      let targetUrl = folderUrl.appendingPathComponent(name)
      if FileManager.default.fileExists(atPath: targetUrl.path) {
        try FileManager.default.removeItem(at: targetUrl)
      }
      return nil as Any?
    }
  }

  private func isSafeFileName(_ name: String) -> Bool {
    !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
  }
}
