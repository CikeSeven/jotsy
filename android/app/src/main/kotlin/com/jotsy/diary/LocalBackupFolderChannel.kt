package com.jotsy.diary

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.os.StatFs
import android.provider.DocumentsContract
import android.system.ErrnoException
import android.system.OsConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/**
 * Android 存储访问框架（SAF）持久化本地备份目录通道。
 *
 * 职责边界：
 * - 调起 `ACTION_OPEN_DOCUMENT_TREE` 并持久化读写权限（`takePersistableUriPermission`），
 *   不申请广义外部存储权限，完整兼容 Android 11+ 分区存储、SD 卡与外接存储；
 * - 所有目录扫描与大文件读写在后台单线程执行器运行，流式 64 KiB 分块复制，绝不把完整备份
 *   加载到 JVM 堆或跨 MethodChannel 传字节；
 * - 列表使用单次 `buildChildDocumentsUriUsingTree` 游标查询，避免 `DocumentFile.listFiles()`
 *   的 N+1 跨进程 IPC 开销；
 * - 写入遇到任意错误时立即删除未完成目标文档，避免残留半成品文件。
 */
internal class LocalBackupFolderChannel(
  private val activity: Activity,
  messenger: BinaryMessenger,
  private val executor: ExecutorService = ThreadPoolExecutor(
    1,
    1,
    30L,
    TimeUnit.SECONDS,
    LinkedBlockingQueue(),
  ).apply { allowCoreThreadTimeOut(true) },
) : MethodChannel.MethodCallHandler {
  companion object {
    const val CHANNEL_NAME = "com.jotsy.diary/local_backup_folder"
    const val PICK_DIRECTORY_REQUEST_CODE = 7625
    private const val STREAM_BUFFER_BYTES = 64 * 1024
    private const val TEMP_PREFIX = ".jotsy_tmp_"
    private const val TEMP_SUFFIX = ".part"
    private const val TEMP_MIME = "application/vnd.jotsy.backup"
    private const val RECOVERY_PREFIX = ".jotsy_prev_"
    private const val RECOVERY_SEPARATOR = "__"
    private const val EXTERNAL_STORAGE_AUTHORITY = "com.android.externalstorage.documents"
    private val MANAGED_FULL_ZIP_REGEX = Regex("^jotsy_backup_\\d{8}_\\d{6}\\.zip$")

    internal fun buildRecoveryBackupName(originalName: String): String =
      "$RECOVERY_PREFIX${UUID.randomUUID()}$RECOVERY_SEPARATOR$originalName"

    internal fun parseRecoveryOriginalName(fileName: String): String? {
      if (!fileName.startsWith(RECOVERY_PREFIX)) return null
      val sep = fileName.indexOf(RECOVERY_SEPARATOR, startIndex = RECOVERY_PREFIX.length)
      if (sep < 0) return null
      val original = fileName.substring(sep + RECOVERY_SEPARATOR.length)
      return if (isSafeFileName(original)) original else null
    }

    internal fun isTempPartFileName(fileName: String): Boolean =
      fileName.startsWith(TEMP_PREFIX) && fileName.endsWith(TEMP_SUFFIX)

    internal fun isManagedFullZipName(fileName: String): Boolean =
      MANAGED_FULL_ZIP_REGEX.matches(fileName)

    internal data class ListedSafEntry(
      val fileName: String,
      val uri: Uri,
      val size: Long?,
      val lastModified: Long?,
    )

    internal interface SafWriteOps {
      fun findChildByName(treeUri: Uri, treeDocId: String, targetName: String): Uri?
      fun createDocument(parentDocUri: Uri, mimeType: String, displayName: String): Uri?
      fun openOutputStream(docUri: Uri): OutputStream?
      fun renameDocument(docUri: Uri, newDisplayName: String): Uri?
      fun deleteDocument(docUri: Uri)
    }

    /**
     * 列出目录时自动处理上次异常中断遗留的 `.jotsy_prev_<uuid>__<原名>` 暂避旧备份：
     * - 原名已缺失（旧文件改名后、新文件就位前崩溃且回滚未完成）：自动改回原名恢复旧备份；
     * - 原名已存在（新文件已完整就位、仅清理旧文件前崩溃）：安全删除多余的旧暂避文件；
     * - 任何时候绝不将尚未恢复的 `.jotsy_prev_*` 当作 `.jotsy_tmp_*.part` 交给清理流程删除。
     */
    internal fun recoverAndFilterListedEntries(
      rawEntries: List<ListedSafEntry>,
      includeTemp: Boolean,
      renameDocument: (Uri, String) -> Uri?,
      deleteDocument: (Uri) -> Unit,
    ): List<ListedSafEntry> {
      val presentNames = rawEntries.mapTo(mutableSetOf()) { it.fileName }
      val result = mutableListOf<ListedSafEntry>()
      for (entry in rawEntries) {
        val recoveredOriginal = parseRecoveryOriginalName(entry.fileName)
        if (recoveredOriginal != null) {
          if (!presentNames.contains(recoveredOriginal)) {
            val restoredUri = try {
              renameDocument(entry.uri, recoveredOriginal)
            } catch (_: Exception) {
              null
            }
            if (restoredUri != null) {
              presentNames.add(recoveredOriginal)
              result.add(entry.copy(fileName = recoveredOriginal, uri = restoredUri))
            }
          } else {
            // 对应目标名已安全就位，可安全回收旧暂避副本。
            try {
              deleteDocument(entry.uri)
            } catch (_: Exception) {
              // 忽略回收失败，且绝不暴露给临时分片清理。
            }
          }
          continue
        }
        if (!includeTemp && isTempPartFileName(entry.fileName)) {
          continue
        }
        result.add(entry)
      }
      return result
    }

    /**
     * 安全写入 SAF 文档：绝不在新备份完整写入前删除同名旧备份。
     *
     * - 完整 ZIP（`jotsy_backup_YYYYMMDD_HHMMSS.zip`）同名冲突时分配不冲突的
     *   `_2.zip` / `_3.zip` 名称，同时保留两个恢复点；
     * - 其他同名文件先流式写满临时 `.jotsy_tmp_*.part` 文档，再经两阶段重命名替换
     *   （旧文件暂避为独立的 `.jotsy_prev_<uuid>__<原名>`，新文件就位后再删旧文件，
     *   失败立刻把旧文件改回原名）；暂避名不匹配 `.part`，绝不会被清理器误删。
     */
    internal fun writeFileSafely(
      treeUri: Uri,
      treeDocId: String,
      parentDocUri: Uri,
      sourceFile: File,
      safeName: String,
      effectiveMime: String,
      ops: SafWriteOps,
    ): Pair<Uri, Long> {
      // 完整 ZIP 同名时不覆盖既有备份，改用 `_2.zip`、`_3.zip` 保留两个恢复点。
      var targetName = safeName
      if (isManagedFullZipName(safeName) &&
        ops.findChildByName(treeUri, treeDocId, safeName) != null
      ) {
        val stem = safeName.substring(0, safeName.length - 4)
        var suffix = 2
        while (true) {
          val candidate = "${stem}_$suffix.zip"
          if (ops.findChildByName(treeUri, treeDocId, candidate) == null) {
            targetName = candidate
            break
          }
          suffix++
        }
      }

      val existingUri = ops.findChildByName(treeUri, treeDocId, targetName)
      if (existingUri == null) {
        val createdUri = ops.createDocument(parentDocUri, effectiveMime, targetName)
          ?: throw IOException("Failed to create SAF document for $targetName")
        val bytesWritten = streamSourceToDocument(sourceFile, createdUri, targetName, ops)
        return createdUri to bytesWritten
      }

      // 同名文件已存在：先将新内容完整写入临时文档，任意写入失败旧文件毫发无损。
      val tempName = "$TEMP_PREFIX${UUID.randomUUID()}$TEMP_SUFFIX"
      val tempUri = ops.createDocument(parentDocUri, TEMP_MIME, tempName)
        ?: throw IOException("Failed to create temporary SAF document for $targetName")
      val bytesWritten = streamSourceToDocument(sourceFile, tempUri, targetName, ops)

      // 两阶段安全替换：旧文件暂避为独立恢复名（不匹配 `.jotsy_tmp_*.part`），
      // 即使进程中断或回滚失败也不会被清理流程删掉，且下次列目录会自动恢复。
      val backupOldName = buildRecoveryBackupName(targetName)
      val renamedOldUri = try {
        ops.renameDocument(existingUri, backupOldName)
      } catch (_: Exception) {
        null
      }
      if (renamedOldUri != null) {
        val finalUri = try {
          ops.renameDocument(tempUri, targetName)
        } catch (_: Exception) {
          null
        }
        if (finalUri != null) {
          try {
            ops.deleteDocument(renamedOldUri)
          } catch (_: Exception) {
            // 新文件已安全就位，旧暂避副本会在下次列目录确认原名存在后再回收。
          }
          return finalUri to bytesWritten
        }
        // 新文件重命名失败：立即把旧文件改回原名并删除临时文件，保证旧备份不丢。
        try {
          ops.renameDocument(renamedOldUri, targetName)
        } catch (_: Exception) {
          // 即使此处因存储断开未能回滚，旧文件保留为 `.jotsy_prev_*` 并在重连后自动恢复。
        }
        try {
          ops.deleteDocument(tempUri)
        } catch (_: Exception) {
          // 忽略临时文件清理失败。
        }
        throw IOException("Failed to atomically replace SAF document $targetName")
      }

      // 文档提供者不支持 renameDocument：绝不删除既有备份。
      if (targetName.lowercase().endsWith(".zip")) {
        try {
          val nonConflictingUri = ops.createDocument(parentDocUri, effectiveMime, targetName)
            ?: throw IOException("Failed to create SAF document for $targetName")
          val copiedBytes = streamSourceToDocument(sourceFile, nonConflictingUri, targetName, ops)
          return nonConflictingUri to copiedBytes
        } finally {
          try {
            ops.deleteDocument(tempUri)
          } catch (_: Exception) {
            // 忽略临时文件清理失败。
          }
        }
      }

      try {
        ops.deleteDocument(tempUri)
      } catch (_: Exception) {
        // 忽略临时文件清理失败。
      }
      throw IOException(
        "Refused to overwrite existing SAF document $targetName without atomic rename support",
      )
    }

    private fun streamSourceToDocument(
      sourceFile: File,
      targetUri: Uri,
      safeName: String,
      ops: SafWriteOps,
    ): Long {
      val expectedBytes = sourceFile.length()
      var bytesWritten = 0L
      try {
        val output = ops.openOutputStream(targetUri)
          ?: throw IOException("Cannot open output stream for $safeName")
        FileInputStream(sourceFile).use { input ->
          output.use { out ->
            val buffer = ByteArray(STREAM_BUFFER_BYTES)
            while (true) {
              val read = input.read(buffer)
              if (read < 0) break
              out.write(buffer, 0, read)
              bytesWritten += read
            }
            out.flush()
          }
        }
        if (bytesWritten != expectedBytes) {
          throw IOException(
            "Incomplete write for $safeName: wrote $bytesWritten of $expectedBytes bytes",
          )
        }
        return bytesWritten
      } catch (error: Exception) {
        try {
          ops.deleteDocument(targetUri)
        } catch (_: Exception) {
          // 忽略清理失败，保留原始写入错误。
        }
        throw error
      }
    }

    /**
     * 将 SAF 目录树 URI 转为面向用户的简洁可读路径与默认文件夹名。
     */
    internal fun formatTreeDisplayInfo(
      treeUri: Uri,
      queriedDisplayName: String?,
    ): Pair<String, String> {
      val docId = try {
        DocumentsContract.getTreeDocumentId(treeUri)
      } catch (_: IllegalArgumentException) {
        null
      }
      if (treeUri.authority == EXTERNAL_STORAGE_AUTHORITY && !docId.isNullOrBlank()) {
        val colon = docId.indexOf(':')
        if (colon >= 0) {
          val volume = docId.substring(0, colon)
          val relative = docId.substring(colon + 1).trim('/')
          val displayPath = when {
            volume == "primary" && relative.isNotEmpty() -> relative
            volume == "primary" -> "/"
            relative.isNotEmpty() -> "$volume/$relative"
            else -> volume
          }
          val folderName = relative.substringAfterLast('/', missingDelimiterValue = relative)
            .takeIf { it.isNotBlank() }
            ?: queriedDisplayName?.takeIf { it.isNotBlank() }
            ?: volume
          return displayPath to folderName
        }
      }
      val fallbackName = queriedDisplayName?.takeIf { it.isNotBlank() }
        ?: treeUri.lastPathSegment?.substringAfterLast(':')?.substringAfterLast('/')
          ?.takeIf { it.isNotBlank() }
        ?: "Backup"
      return fallbackName to fallbackName
    }

    internal fun isNoSpaceError(error: Throwable): Boolean {
      var current: Throwable? = error
      while (current != null) {
        if (current is ErrnoException && current.errno == OsConstants.ENOSPC) {
          return true
        }
        val msg = current.message?.lowercase() ?: ""
        if (msg.contains("enospc") || msg.contains("no space left")) {
          return true
        }
        current = current.cause
      }
      return false
    }

    internal fun isSafeFileName(fileName: String?): Boolean {
      if (fileName.isNullOrBlank()) return false
      if (fileName == "." || fileName == "..") return false
      return !fileName.contains('/') &&
        !fileName.contains('\\') &&
        !fileName.contains('\u0000')
    }
  }

  private val channel = MethodChannel(messenger, CHANNEL_NAME)
  private var pendingPickResult: MethodChannel.Result? = null
  private var disposed = false

  init {
    channel.setMethodCallHandler(this)
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "pickDirectory" -> startPickDirectory(result)
      "checkDirectory" -> handleCheckDirectory(call.argument<String>("uri"), result)
      "releaseDirectory" -> handleReleaseDirectory(call.argument<String>("uri"), result)
      "listFiles" -> handleListFiles(
        uriRaw = call.argument<String>("uri"),
        includeTemp = call.argument<Boolean>("includeTemp") ?: false,
        result = result,
      )
      "writeFile" -> handleWriteFile(
        uriRaw = call.argument<String>("uri"),
        sourcePath = call.argument<String>("sourcePath"),
        fileName = call.argument<String>("fileName"),
        mimeType = call.argument<String>("mimeType"),
        result = result,
      )
      "readFile" -> handleReadFile(
        documentUriRaw = call.argument<String>("documentUri"),
        targetPath = call.argument<String>("targetPath"),
        result = result,
      )
      "deleteFile" -> handleDeleteFile(
        documentUriRaw = call.argument<String>("documentUri"),
        result = result,
      )
      "openDirectory" -> handleOpenDirectory(call.argument<String>("uri"), result)
      "getPathFreeSpace" -> handleGetPathFreeSpace(call.argument<String>("path"), result)
      else -> result.notImplemented()
    }
  }

  private fun startPickDirectory(result: MethodChannel.Result) {
    if (pendingPickResult != null) {
      result.error("already_active", "Another folder pick request is already active.", null)
      return
    }
    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
      addFlags(
        Intent.FLAG_GRANT_READ_URI_PERMISSION or
          Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
          Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
          Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
      )
    }
    pendingPickResult = result
    try {
      @Suppress("DEPRECATION")
      activity.startActivityForResult(intent, PICK_DIRECTORY_REQUEST_CODE)
    } catch (error: Exception) {
      pendingPickResult = null
      result.error("picker_unavailable", error.message, null)
    }
  }

  fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
    if (requestCode != PICK_DIRECTORY_REQUEST_CODE) return false
    val result = pendingPickResult
    pendingPickResult = null
    if (result == null) return true
    if (resultCode != Activity.RESULT_OK) {
      result.success(null)
      return true
    }
    val treeUri = data?.data
    if (treeUri == null) {
      result.success(null)
      return true
    }
    val grantedFlags = data.flags and (
      Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
      )
    val takeFlags = if (grantedFlags != 0) {
      grantedFlags
    } else {
      Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
    try {
      activity.contentResolver.takePersistableUriPermission(treeUri, takeFlags)
    } catch (error: SecurityException) {
      result.error("permission_denied", error.message, null)
      return true
    }
    runAsync(result) {
      val rootName = queryRootDisplayName(treeUri)
      val (displayPath, folderName) = formatTreeDisplayInfo(treeUri, rootName)
      mapOf(
        "uri" to treeUri.toString(),
        "displayPath" to displayPath,
        "name" to folderName,
        "storageKind" to "android_saf_tree",
      )
    }
    return true
  }

  private fun handleCheckDirectory(uriRaw: String?, result: MethodChannel.Result) {
    val treeUri = parseTreeUri(uriRaw)
    if (treeUri == null) {
      result.success(
        mapOf(
          "accessible" to false,
          "writable" to false,
          "errorCode" to "invalid_uri",
        ),
      )
      return
    }
    runAsync(result) {
      val persisted = activity.contentResolver.persistedUriPermissions.firstOrNull {
        it.uri == treeUri
      }
      if (persisted == null || !persisted.isReadPermission) {
        return@runAsync mapOf(
          "accessible" to false,
          "writable" to false,
          "errorCode" to "permission_revoked",
        )
      }
      val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
      val rootDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
      val rootInfo = queryDocumentInfo(rootDocUri)
        ?: return@runAsync mapOf(
          "accessible" to false,
          "writable" to false,
          "errorCode" to "folder_not_found",
        )
      if (rootInfo.mimeType != DocumentsContract.Document.MIME_TYPE_DIR) {
        return@runAsync mapOf(
          "accessible" to false,
          "writable" to false,
          "errorCode" to "folder_not_found",
        )
      }
      val supportsCreate =
        (rootInfo.flags and DocumentsContract.Document.FLAG_DIR_SUPPORTS_CREATE) != 0
      val writable = persisted.isWritePermission && supportsCreate
      val (displayPath, _) = formatTreeDisplayInfo(treeUri, rootInfo.displayName)
      val availableBytes = resolveAvailableBytes(treeUri, treeDocId)
      val payload = mutableMapOf<String, Any?>(
        "accessible" to true,
        "writable" to writable,
        "displayPath" to displayPath,
      )
      if (!writable) {
        payload["errorCode"] = "permission_denied"
      }
      if (availableBytes != null) {
        payload["availableBytes"] = availableBytes
      }
      payload
    }
  }

  private fun handleReleaseDirectory(uriRaw: String?, result: MethodChannel.Result) {
    val treeUri = parseTreeUri(uriRaw)
    if (treeUri != null) {
      try {
        activity.contentResolver.releasePersistableUriPermission(
          treeUri,
          Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
        )
      } catch (_: SecurityException) {
        // 已被系统回收或不再持有该权限时静默忽略。
      }
    }
    result.success(null)
  }

  private fun handleListFiles(
    uriRaw: String?,
    includeTemp: Boolean,
    result: MethodChannel.Result,
  ) {
    val treeUri = parseTreeUri(uriRaw)
    if (treeUri == null) {
      result.error("invalid_uri", "Invalid SAF tree URI.", null)
      return
    }
    runAsync(result) {
      val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
      val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, treeDocId)
      val projection = arrayOf(
        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
        DocumentsContract.Document.COLUMN_MIME_TYPE,
        DocumentsContract.Document.COLUMN_SIZE,
        DocumentsContract.Document.COLUMN_LAST_MODIFIED,
      )
      val rawEntries = mutableListOf<ListedSafEntry>()
      val resolver = activity.contentResolver
      val cursor = resolver.query(childrenUri, projection, null, null, null)
        ?: throw FileNotFoundException("Unable to list backup folder.")
      cursor.use { c ->
        val idCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
        val nameCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        val mimeCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
        val sizeCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
        val modCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
        while (c.moveToNext()) {
          if (idCol < 0 || nameCol < 0) continue
          val docId = c.getString(idCol) ?: continue
          val name = c.getString(nameCol) ?: continue
          val mime = if (mimeCol >= 0) c.getString(mimeCol) else null
          if (mime == DocumentsContract.Document.MIME_TYPE_DIR) continue
          val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
          val size = if (sizeCol >= 0 && !c.isNull(sizeCol)) c.getLong(sizeCol) else null
          val lastModified = if (modCol >= 0 && !c.isNull(modCol)) c.getLong(modCol) else null
          rawEntries.add(
            ListedSafEntry(
              fileName = name,
              uri = docUri,
              size = size,
              lastModified = lastModified,
            ),
          )
        }
      }
      val filtered = recoverAndFilterListedEntries(
        rawEntries = rawEntries,
        includeTemp = includeTemp,
        renameDocument = { uri, target -> DocumentsContract.renameDocument(resolver, uri, target) },
        deleteDocument = { uri -> DocumentsContract.deleteDocument(resolver, uri) },
      )
      filtered.map { entry ->
        mapOf(
          "fileName" to entry.fileName,
          "remoteId" to entry.uri.toString(),
          "size" to entry.size,
          "lastModifiedMs" to entry.lastModified,
        )
      }
    }
  }

  private fun handleGetPathFreeSpace(pathRaw: String?, result: MethodChannel.Result) {
    if (pathRaw.isNullOrBlank()) {
      result.success(null)
      return
    }
    runAsync(result) {
      try {
        StatFs(pathRaw).availableBytes
      } catch (_: Exception) {
        null
      }
    }
  }

  private fun handleWriteFile(
    uriRaw: String?,
    sourcePath: String?,
    fileName: String?,
    mimeType: String?,
    result: MethodChannel.Result,
  ) {
    val treeUri = parseTreeUri(uriRaw)
    if (treeUri == null) {
      result.error("invalid_uri", "Invalid SAF tree URI.", null)
      return
    }
    if (sourcePath.isNullOrBlank()) {
      result.error("invalid_path", "Source file path is empty.", null)
      return
    }
    if (!isSafeFileName(fileName)) {
      result.error("invalid_name", "Invalid backup file name.", null)
      return
    }
    val safeName = fileName!!
    val sourceFile = File(sourcePath)
    if (!sourceFile.exists() || !sourceFile.isFile) {
      result.error("file_not_found", "Source file does not exist.", null)
      return
    }
    runAsync(result) {
      val resolver = activity.contentResolver
      val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
      val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
      val effectiveMime = mimeType?.takeIf { it.isNotBlank() }
        ?: if (safeName.lowercase().endsWith(".zip")) {
          "application/zip"
        } else {
          TEMP_MIME
        }
      val ops = object : SafWriteOps {
        override fun findChildByName(treeUri: Uri, treeDocId: String, targetName: String): Uri? =
          this@LocalBackupFolderChannel.findChildByName(treeUri, treeDocId, targetName)

        override fun createDocument(parentDocUri: Uri, mimeType: String, displayName: String): Uri? =
          DocumentsContract.createDocument(resolver, parentDocUri, mimeType, displayName)

        override fun openOutputStream(docUri: Uri): OutputStream? =
          resolver.openOutputStream(docUri, "w")

        override fun renameDocument(docUri: Uri, newDisplayName: String): Uri? =
          DocumentsContract.renameDocument(resolver, docUri, newDisplayName)

        override fun deleteDocument(docUri: Uri) {
          DocumentsContract.deleteDocument(resolver, docUri)
        }
      }

      val (finalUri, bytesWritten) = writeFileSafely(
        treeUri = treeUri,
        treeDocId = treeDocId,
        parentDocUri = parentDocUri,
        sourceFile = sourceFile,
        safeName = safeName,
        effectiveMime = effectiveMime,
        ops = ops,
      )

      val info = queryDocumentInfo(finalUri)
      mapOf(
        "fileName" to (info?.displayName ?: safeName),
        "remoteId" to finalUri.toString(),
        "size" to (info?.size ?: bytesWritten),
        "lastModifiedMs" to (info?.lastModified ?: System.currentTimeMillis()),
      )
    }
  }

  private fun handleReadFile(
    documentUriRaw: String?,
    targetPath: String?,
    result: MethodChannel.Result,
  ) {
    if (documentUriRaw.isNullOrBlank() || targetPath.isNullOrBlank()) {
      result.error("invalid_path", "Missing documentUri or targetPath.", null)
      return
    }
    val docUri = Uri.parse(documentUriRaw)
    val targetFile = File(targetPath)
    runAsync(result) {
      targetFile.parentFile?.mkdirs()
      try {
        val input = activity.contentResolver.openInputStream(docUri)
          ?: throw FileNotFoundException("Cannot open document $documentUriRaw")
        input.use { src ->
          FileOutputStream(targetFile).use { out ->
            val buffer = ByteArray(STREAM_BUFFER_BYTES)
            while (true) {
              val read = src.read(buffer)
              if (read < 0) break
              out.write(buffer, 0, read)
            }
            out.flush()
          }
        }
      } catch (error: Exception) {
        if (targetFile.exists()) {
          targetFile.delete()
        }
        throw error
      }
      null
    }
  }

  private fun handleDeleteFile(documentUriRaw: String?, result: MethodChannel.Result) {
    if (documentUriRaw.isNullOrBlank()) {
      result.error("invalid_uri", "Document URI is empty.", null)
      return
    }
    val docUri = Uri.parse(documentUriRaw)
    runAsync(result) {
      DocumentsContract.deleteDocument(activity.contentResolver, docUri)
      null
    }
  }

  private fun handleOpenDirectory(uriRaw: String?, result: MethodChannel.Result) {
    val treeUri = parseTreeUri(uriRaw)
    if (treeUri == null) {
      result.success(false)
      return
    }
    try {
      val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
      val rootDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
      val intent = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(rootDocUri, DocumentsContract.Document.MIME_TYPE_DIR)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
      }
      activity.startActivity(intent)
      result.success(true)
    } catch (_: ActivityNotFoundException) {
      result.success(false)
    } catch (_: Exception) {
      result.success(false)
    }
  }

  private fun parseTreeUri(raw: String?): Uri? {
    if (raw.isNullOrBlank()) return null
    val uri = Uri.parse(raw)
    return try {
      DocumentsContract.getTreeDocumentId(uri)
      uri
    } catch (_: IllegalArgumentException) {
      null
    }
  }

  private fun findChildByName(treeUri: Uri, treeDocId: String, targetName: String): Uri? {
    val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, treeDocId)
    val projection = arrayOf(
      DocumentsContract.Document.COLUMN_DOCUMENT_ID,
      DocumentsContract.Document.COLUMN_DISPLAY_NAME,
    )
    activity.contentResolver.query(childrenUri, projection, null, null, null)?.use { c ->
      val idCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
      val nameCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
      while (c.moveToNext()) {
        if (idCol < 0 || nameCol < 0) continue
        if (c.getString(nameCol) == targetName) {
          val docId = c.getString(idCol) ?: return null
          return DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
        }
      }
    }
    return null
  }

  private fun queryRootDisplayName(treeUri: Uri): String? {
    val treeDocId = try {
      DocumentsContract.getTreeDocumentId(treeUri)
    } catch (_: IllegalArgumentException) {
      return null
    }
    val rootDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
    return queryDocumentInfo(rootDocUri)?.displayName
  }

  private data class DocInfo(
    val displayName: String?,
    val mimeType: String?,
    val flags: Int,
    val size: Long?,
    val lastModified: Long?,
  )

  private fun queryDocumentInfo(docUri: Uri): DocInfo? {
    val projection = arrayOf(
      DocumentsContract.Document.COLUMN_DISPLAY_NAME,
      DocumentsContract.Document.COLUMN_MIME_TYPE,
      DocumentsContract.Document.COLUMN_FLAGS,
      DocumentsContract.Document.COLUMN_SIZE,
      DocumentsContract.Document.COLUMN_LAST_MODIFIED,
    )
    return try {
      activity.contentResolver.query(docUri, projection, null, null, null)?.use { c ->
        if (!c.moveToFirst()) return null
        val nameCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        val mimeCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
        val flagsCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_FLAGS)
        val sizeCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
        val modCol = c.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
        DocInfo(
          displayName = if (nameCol >= 0) c.getString(nameCol) else null,
          mimeType = if (mimeCol >= 0) c.getString(mimeCol) else null,
          flags = if (flagsCol >= 0 && !c.isNull(flagsCol)) c.getInt(flagsCol) else 0,
          size = if (sizeCol >= 0 && !c.isNull(sizeCol)) c.getLong(sizeCol) else null,
          lastModified = if (modCol >= 0 && !c.isNull(modCol)) c.getLong(modCol) else null,
        )
      }
    } catch (_: Exception) {
      null
    }
  }

  private fun resolveAvailableBytes(treeUri: Uri, treeDocId: String): Long? {
    if (treeUri.authority != EXTERNAL_STORAGE_AUTHORITY) return null
    val colon = treeDocId.indexOf(':')
    if (colon < 0) return null
    val volume = treeDocId.substring(0, colon)
    val path = if (volume == "primary") {
      Environment.getExternalStorageDirectory().path
    } else {
      val candidate = File("/storage/$volume")
      if (candidate.exists()) candidate.path else return null
    }
    return try {
      StatFs(path).availableBytes
    } catch (_: Exception) {
      null
    }
  }

  private fun runAsync(result: MethodChannel.Result, block: () -> Any?) {
    if (disposed) {
      result.error("unavailable", "Channel disposed.", null)
      return
    }
    executor.execute {
      try {
        val value = block()
        activity.runOnUiThread {
          if (!disposed) result.success(value)
        }
      } catch (error: Exception) {
        val code = when {
          isNoSpaceError(error) -> "storage_full"
          error is SecurityException -> "permission_denied"
          error is FileNotFoundException -> "file_not_found"
          error is IllegalArgumentException -> "invalid_uri"
          else -> "io_error"
        }
        activity.runOnUiThread {
          if (!disposed) result.error(code, error.message, null)
        }
      }
    }
  }

  fun dispose() {
    disposed = true
    channel.setMethodCallHandler(null)
    pendingPickResult?.success(null)
    pendingPickResult = null
    executor.shutdownNow()
  }
}
