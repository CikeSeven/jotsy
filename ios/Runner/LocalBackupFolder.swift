import Flutter
import UIKit
import UniformTypeIdentifiers

/// iOS 本地备份目录通道：通过系统文件选择器选取文件夹并保存安全作用域书签，
/// 后续检查、列表、写入、读取与删除均在安全作用域内经 `NSFileCoordinator`
/// 协调执行（兼容 iCloud Drive 与第三方文件提供者的按需下载与同步锁）。
final class LocalBackupFolder: NSObject, FlutterPlugin, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate {
  private var pendingPickResult: FlutterResult?
  private let ioQueue = DispatchQueue(
    label: "com.jotsy.diary.localBackupFolder",
    qos: .userInitiated
  )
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
    case "getPathFreeSpace":
      handleGetPathFreeSpace(path: args?["path"] as? String, result: result)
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
    var root: UIViewController?
    if #available(iOS 13.0, *) {
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      let activeWindows = scenes
        .filter { $0.activationState == .foregroundActive }
        .flatMap { $0.windows }
      let allSceneWindows = scenes.flatMap { $0.windows }
      root = (activeWindows.first { $0.isKeyWindow }
        ?? activeWindows.first { !$0.isHidden }
        ?? allSceneWindows.first { $0.isKeyWindow }
        ?? allSceneWindows.first { !$0.isHidden })?.rootViewController
    }
    // 使用 UIMainStoryboardFile（无 UIApplicationSceneManifest）时 connectedScenes
    // 在 iOS 14+ 可能为空，回退到 AppDelegate 主窗口与 legacy windows 列表。
    if root == nil {
      root = UIApplication.shared.delegate?.window??.rootViewController
        ?? UIApplication.shared.keyWindow?.rootViewController
        ?? UIApplication.shared.windows.first { $0.isKeyWindow }?.rootViewController
        ?? UIApplication.shared.windows.first { !$0.isHidden }?.rootViewController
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
      let resolvedPath = url.resolvingSymlinksInPath().path
      finishPick([
        "uri": bookmark.base64EncodedString(),
        "displayPath": name,
        "resolvedPath": resolvedPath,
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

  private func coordinateRead<T>(
    at url: URL,
    options: NSFileCoordinator.ReadingOptions = [],
    block: (URL) throws -> T
  ) throws -> T {
    let coordinator = NSFileCoordinator(filePresenter: nil)
    var coordinatorError: NSError?
    var innerError: Error?
    var output: T?
    coordinator.coordinate(readingItemAt: url, options: options, error: &coordinatorError) {
      coordinatedUrl in
      do {
        output = try block(coordinatedUrl)
      } catch {
        innerError = error
      }
    }
    if let err = coordinatorError { throw err }
    if let err = innerError { throw err }
    return output!
  }

  private func coordinateWrite<T>(
    at url: URL,
    options: NSFileCoordinator.WritingOptions,
    block: (URL) throws -> T
  ) throws -> T {
    let coordinator = NSFileCoordinator(filePresenter: nil)
    var coordinatorError: NSError?
    var innerError: Error?
    var output: T?
    coordinator.coordinate(writingItemAt: url, options: options, error: &coordinatorError) {
      coordinatedUrl in
      do {
        output = try block(coordinatedUrl)
      } catch {
        innerError = error
      }
    }
    if let err = coordinatorError { throw err }
    if let err = innerError { throw err }
    return output!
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
      autoreleasepool {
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
        let payload: [String: Any] = try self.coordinateRead(at: url, options: .withoutChanges) {
          coordUrl in
          var isDir: ObjCBool = false
          let exists = FileManager.default.fileExists(atPath: coordUrl.path, isDirectory: &isDir)
          if !exists || !isDir.boolValue {
            return [
              "accessible": false,
              "writable": false,
              "errorCode": "folder_not_found",
            ]
          }
          let writable = FileManager.default.isWritableFile(atPath: coordUrl.path)
          let values = try? coordUrl.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
          )
          var map: [String: Any] = [
            "accessible": true,
            "writable": writable,
            "displayPath": coordUrl.lastPathComponent,
            "resolvedPath": coordUrl.resolvingSymlinksInPath().path,
          ]
          if !writable {
            map["errorCode"] = "permission_denied"
          }
          if let avail = values?.volumeAvailableCapacityForImportantUsage {
            map["availableBytes"] = avail
          }
          if isStale,
            let refreshed = try? coordUrl.bookmarkData(
              options: .minimalBookmark,
              includingResourceValuesForKeys: nil,
              relativeTo: nil
            )
          {
            map["refreshedUri"] = refreshed.base64EncodedString()
          }
          return map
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
      try self.coordinateRead(at: folderUrl, options: []) { coordFolder in
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let keySet = Set(keys)
        let urls = try FileManager.default.contentsOfDirectory(
          at: coordFolder,
          includingPropertiesForKeys: keys,
          options: [.skipsSubdirectoryDescendants]
        )
        var items: [[String: Any]] = []
        for fileUrl in urls {
          autoreleasepool {
            let values = try? fileUrl.resourceValues(forKeys: keySet)
            guard values?.isRegularFile == true else { return }
            let name = fileUrl.lastPathComponent
            if !includeTemp && name.hasPrefix(self.tempPrefix) && name.hasSuffix(self.tempSuffix) {
              return
            }
            if name == ".DS_Store" { return }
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
        }
        return items
      }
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
      let preserveExisting = self.isManagedFullZipName(name)
      var finalName = name
      if preserveExisting {
        finalName = try self.coordinateRead(at: folderUrl, options: .withoutChanges) { coordDir in
          self.pickNonCollidingZipName(in: coordDir, baseName: name)
        }
      }
      let destUrl = folderUrl.appendingPathComponent(finalName)
      return try self.coordinateWrite(at: destUrl, options: .forReplacing) { coordDest in
        var targetDest = coordDest
        if preserveExisting && FileManager.default.fileExists(atPath: targetDest.path) {
          finalName = self.pickNonCollidingZipName(
            in: coordDest.deletingLastPathComponent(),
            baseName: name
          )
          targetDest = coordDest.deletingLastPathComponent().appendingPathComponent(finalName)
        }
        let tempUrl = targetDest.deletingLastPathComponent().appendingPathComponent(
          "\(self.tempPrefix)\(UUID().uuidString)\(self.tempSuffix)"
        )
        do {
          try FileManager.default.copyItem(at: sourceUrl, to: tempUrl)
          if FileManager.default.fileExists(atPath: targetDest.path) {
            _ = try FileManager.default.replaceItemAt(targetDest, withItemAt: tempUrl)
          } else {
            try FileManager.default.moveItem(at: tempUrl, to: targetDest)
          }
        } catch {
          try? FileManager.default.removeItem(at: tempUrl)
          throw error
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: targetDest.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let mod = (attrs[.modificationDate] as? Date) ?? Date()
        return [
          "fileName": finalName,
          "remoteId": finalName,
          "size": size,
          "lastModifiedMs": Int64(mod.timeIntervalSince1970 * 1000.0),
        ]
      }
    }
  }

  private func handleReadFile(
    bookmarkBase64: String?,
    documentUri: String?,
    targetPath: String?,
    result: @escaping FlutterResult
  ) {
    guard let name = documentUri, isSafeFileName(name),
      let dstPath = targetPath, !dstPath.isEmpty
    else {
      result(FlutterError(code: "invalid_path", message: "Invalid document or target path.", details: nil))
      return
    }
    withResolvedFolder(bookmarkBase64: bookmarkBase64, result: result) { folderUrl in
      let srcUrl = folderUrl.appendingPathComponent(name)
      let dstUrl = URL(fileURLWithPath: dstPath)
      // options 为空数组允许文件提供者（如 iCloud Drive）在读取前按需下载物化文件。
      return try self.coordinateRead(at: srcUrl, options: []) { coordSrc in
        try FileManager.default.createDirectory(
          at: dstUrl.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: dstUrl.path) {
          try FileManager.default.removeItem(at: dstUrl)
        }
        try FileManager.default.copyItem(at: coordSrc, to: dstUrl)
        return nil as Any?
      }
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
      return try self.coordinateWrite(at: targetUrl, options: .forDeleting) { coordTarget in
        if FileManager.default.fileExists(atPath: coordTarget.path) {
          try FileManager.default.removeItem(at: coordTarget)
        }
        return nil as Any?
      }
    }
  }

  private func handleGetPathFreeSpace(path: String?, result: @escaping FlutterResult) {
    guard let raw = path, !raw.isEmpty else {
      result(nil)
      return
    }
    ioQueue.async {
      let url = URL(fileURLWithPath: raw)
      let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      let available = values?.volumeAvailableCapacityForImportantUsage
      DispatchQueue.main.async { result(available) }
    }
  }

  private func isManagedFullZipName(_ name: String) -> Bool {
    name.hasPrefix("jotsy_backup_") && name.lowercased().hasSuffix(".zip")
  }

  private func pickNonCollidingZipName(in directory: URL, baseName: String) -> String {
    if !FileManager.default.fileExists(atPath: directory.appendingPathComponent(baseName).path) {
      return baseName
    }
    let stem = String(baseName.dropLast(4))
    var suffix = 2
    while true {
      let candidate = "\(stem)_\(suffix).zip"
      if !FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
        return candidate
      }
      suffix += 1
    }
  }

  private func isSafeFileName(_ name: String) -> Bool {
    !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
  }
}
