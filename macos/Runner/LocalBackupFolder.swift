import Cocoa
import FlutterMacOS

/// macOS 本地备份目录通道：通过 `NSOpenPanel` 选取沙盒外文件夹并持久化
/// App-Scope 安全作用域书签（`com.apple.security.files.bookmarks.app-scope`），
/// 每次访问自动恢复安全作用域授权并通过 `NSFileCoordinator` 协调文件提供者读写。
final class LocalBackupFolder: NSObject, FlutterPlugin {
  private var pendingPickResult: FlutterResult?
  private let ioQueue = DispatchQueue(
    label: "com.jotsy.diary.macos.localBackupFolder",
    qos: .userInitiated
  )
  private let tempPrefix = ".jotsy_tmp_"
  private let tempSuffix = ".part"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.jotsy.diary/local_backup_folder",
      binaryMessenger: registrar.messenger
    )
    registrar.addMethodCallDelegate(LocalBackupFolder(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "pickDirectory":
      startPickDirectory(dialogTitle: args?["dialogTitle"] as? String, result: result)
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
      handleOpenDirectory(bookmarkBase64: args?["uri"] as? String, result: result)
    case "getPathFreeSpace":
      handleGetPathFreeSpace(path: args?["path"] as? String, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startPickDirectory(dialogTitle: String?, result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      guard self.pendingPickResult == nil else {
        result(
          FlutterError(
            code: "already_active",
            message: "Another folder picker is already active.",
            details: nil
          )
        )
        return
      }
      self.pendingPickResult = result
      let panel = NSOpenPanel()
      panel.canChooseFiles = false
      panel.canChooseDirectories = true
      panel.canCreateDirectories = true
      panel.allowsMultipleSelection = false
      if let title = dialogTitle, !title.isEmpty {
        panel.title = title
        panel.prompt = title
      }

      let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
        guard let self = self else { return }
        guard response == .OK, let url = panel.url else {
          self.finishPick(nil)
          return
        }
        do {
          let bookmark = try url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
          )
          let resolvedPath = url.resolvingSymlinksInPath().path
          let name = url.lastPathComponent.isEmpty ? "Backup" : url.lastPathComponent
          self.finishPick([
            "uri": bookmark.base64EncodedString(),
            "displayPath": url.path,
            "resolvedPath": resolvedPath,
            "name": name,
            "storageKind": "apple_bookmark",
          ])
        } catch {
          self.finishPick(
            FlutterError(
              code: "permission_denied",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }

      if let window = NSApp.keyWindow ?? NSApp.mainWindow {
        panel.beginSheetModal(for: window, completionHandler: completion)
      } else {
        panel.begin(completionHandler: completion)
      }
    }
  }

  private func finishPick(_ value: Any?) {
    guard let result = pendingPickResult else { return }
    pendingPickResult = nil
    result(value)
  }

  private func resolveBookmark(_ bookmarkBase64: String) throws -> (URL, Bool) {
    guard let data = Data(base64Encoded: bookmarkBase64) else {
      throw NSError(
        domain: NSCocoaErrorDomain,
        code: NSFileReadCorruptFileError,
        userInfo: [NSLocalizedDescriptionKey: "Invalid bookmark encoding."]
      )
    }
    var isStale = false
    let url = try URL(
      resolvingBookmarkData: data,
      options: .withSecurityScope,
      relativeTo: nil,
      bookmarkDataIsStale: &isStale
    )
    return (url, isStale)
  }

  private func withResolvedFolder<T>(
    bookmarkBase64: String?,
    result: @escaping FlutterResult,
    block: @escaping (URL) throws -> T
  ) {
    guard let raw = bookmarkBase64, !raw.isEmpty else {
      result(FlutterError(code: "invalid_uri", message: "Invalid folder bookmark.", details: nil))
      return
    }
    ioQueue.async {
      autoreleasepool {
        do {
          let (url, _) = try self.resolveBookmark(raw)
          let accessed = url.startAccessingSecurityScopedResource()
          guard accessed else {
            DispatchQueue.main.async {
              result(
                FlutterError(
                  code: "permission_revoked",
                  message: "Security-scoped access could not be started.",
                  details: nil
                )
              )
            }
            return
          }
          defer { url.stopAccessingSecurityScopedResource() }
          let value = try block(url)
          DispatchQueue.main.async { result(value) }
        } catch let error as NSError {
          let code = self.mapErrorCode(error)
          DispatchQueue.main.async {
            result(FlutterError(code: code, message: error.localizedDescription, details: nil))
          }
        }
      }
    }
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

  private func handleCheckDirectory(bookmarkBase64: String?, result: @escaping FlutterResult) {
    guard let raw = bookmarkBase64, !raw.isEmpty else {
      result([
        "accessible": false,
        "writable": false,
        "errorCode": "invalid_uri",
      ])
      return
    }
    ioQueue.async {
      do {
        let (url, isStale) = try self.resolveBookmark(raw)
        let accessed = url.startAccessingSecurityScopedResource()
        guard accessed else {
          DispatchQueue.main.async {
            result([
              "accessible": false,
              "writable": false,
              "errorCode": "permission_revoked",
            ])
          }
          return
        }
        defer { url.stopAccessingSecurityScopedResource() }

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
            "displayPath": coordUrl.path,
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
              options: .withSecurityScope,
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
      result(
        FlutterError(code: "invalid_path", message: "Invalid document or target path.", details: nil)
      )
      return
    }
    withResolvedFolder(bookmarkBase64: bookmarkBase64, result: result) { folderUrl in
      let srcUrl = folderUrl.appendingPathComponent(name)
      let dstUrl = URL(fileURLWithPath: dstPath)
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

  private func handleOpenDirectory(bookmarkBase64: String?, result: @escaping FlutterResult) {
    guard let raw = bookmarkBase64, !raw.isEmpty else {
      result(false)
      return
    }
    ioQueue.async {
      do {
        let (url, _) = try self.resolveBookmark(raw)
        let accessed = url.startAccessingSecurityScopedResource()
        guard accessed else {
          DispatchQueue.main.async { result(false) }
          return
        }
        DispatchQueue.main.async {
          let opened = NSWorkspace.shared.open(url)
          url.stopAccessingSecurityScopedResource()
          result(opened)
        }
      } catch {
        DispatchQueue.main.async { result(false) }
      }
    }
  }

  private func mapErrorCode(_ error: NSError) -> String {
    if error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError {
      return "storage_full"
    }
    if error.domain == NSCocoaErrorDomain &&
      (error.code == NSFileReadNoPermissionError || error.code == NSFileWriteNoPermissionError)
    {
      return "permission_denied"
    }
    if error.domain == NSCocoaErrorDomain &&
      (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError)
    {
      return "folder_not_found"
    }
    return "io_error"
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
