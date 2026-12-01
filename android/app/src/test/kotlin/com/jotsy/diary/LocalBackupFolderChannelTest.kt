package com.jotsy.diary

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.system.ErrnoException
import android.system.OsConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.AbstractExecutorService
import java.util.concurrent.TimeUnit

private class DirectExecutorService : AbstractExecutorService() {
  private var shutdown = false
  override fun shutdown() { shutdown = true }
  override fun shutdownNow(): MutableList<Runnable> {
    shutdown = true
    return mutableListOf()
  }
  override fun isShutdown(): Boolean = shutdown
  override fun isTerminated(): Boolean = shutdown
  override fun awaitTermination(timeout: Long, unit: TimeUnit): Boolean = true
  override fun execute(command: Runnable) { command.run() }
}

private class LocalBackupTestActivity : Activity() {
  val launched = mutableListOf<Intent>()
  var startFailure: (() -> Exception?)? = null

  @Deprecated("Deprecated in Java")
  override fun startActivityForResult(intent: Intent, requestCode: Int) {
    launched.add(intent)
    startFailure?.invoke()?.let { throw it }
  }
}

private class LocalBackupTestMessenger : BinaryMessenger {
  private var handler: BinaryMessenger.BinaryMessageHandler? = null

  override fun send(channel: String, message: ByteBuffer?) {}
  override fun send(
    channel: String,
    message: ByteBuffer?,
    callback: BinaryMessenger.BinaryReply?,
  ) {}

  override fun setMessageHandler(
    channel: String,
    handler: BinaryMessenger.BinaryMessageHandler?,
  ) {
    this.handler = handler
  }

  data class Reply(var completed: Boolean = false, var value: Any? = null, var errorCode: String? = null)

  fun invoke(method: String, arguments: Any? = null): Reply {
    val reply = Reply()
    val encoded = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
    encoded.rewind()
    handler?.onMessage(encoded) { bytes ->
      reply.completed = true
      if (bytes != null) {
        bytes.rewind()
        try {
          reply.value = StandardMethodCodec.INSTANCE.decodeEnvelope(bytes)
        } catch (error: io.flutter.plugin.common.FlutterException) {
          reply.errorCode = error.code
        }
      }
    }
    return reply
  }
}

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [29, 33])
class LocalBackupFolderChannelTest {
  private lateinit var activity: LocalBackupTestActivity
  private lateinit var messenger: LocalBackupTestMessenger
  private lateinit var channel: LocalBackupFolderChannel

  @Before
  fun setUp() {
    activity = Robolectric.buildActivity(LocalBackupTestActivity::class.java).setup().get()
    messenger = LocalBackupTestMessenger()
    val direct: ExecutorService = DirectExecutorService()
    channel = LocalBackupFolderChannel(activity, messenger, direct)
  }

  @After
  fun tearDown() {
    channel.dispose()
    activity.finish()
  }

  @Test
  fun `formatTreeDisplayInfo formats primary and external SD SAF URIs cleanly`() {
    val primary = Uri.parse(
      "content://com.android.externalstorage.documents/tree/primary%3ADocuments%2FJotsyBackup",
    )
    assertEquals(
      "Documents/JotsyBackup" to "JotsyBackup",
      LocalBackupFolderChannel.formatTreeDisplayInfo(primary, "JotsyBackup"),
    )

    val sdCard = Uri.parse(
      "content://com.android.externalstorage.documents/tree/ABCD-1234%3ABackups%2FJotsy",
    )
    assertEquals(
      "ABCD-1234/Backups/Jotsy" to "Jotsy",
      LocalBackupFolderChannel.formatTreeDisplayInfo(sdCard, "Jotsy"),
    )

    val customProvider = Uri.parse("content://org.nextcloud.documents/tree/folder123")
    assertEquals(
      "MyCloud" to "MyCloud",
      LocalBackupFolderChannel.formatTreeDisplayInfo(customProvider, "MyCloud"),
    )
  }

  @Test
  fun `isSafeFileName blocks path traversal and null bytes`() {
    assertTrue(LocalBackupFolderChannel.isSafeFileName("jotsy_backup_20260701_090000.zip"))
    assertFalse(LocalBackupFolderChannel.isSafeFileName(""))
    assertFalse(LocalBackupFolderChannel.isSafeFileName(".."))
    assertFalse(LocalBackupFolderChannel.isSafeFileName("../evil.zip"))
    assertFalse(LocalBackupFolderChannel.isSafeFileName("a/b.zip"))
    assertFalse(LocalBackupFolderChannel.isSafeFileName("a\\b.zip"))
  }

  @Test
  fun `isNoSpaceError detects nested ENOSPC causes`() {
    val nested = IOException("write failed", ErrnoException("write", OsConstants.ENOSPC))
    assertTrue(LocalBackupFolderChannel.isNoSpaceError(nested))
    assertFalse(LocalBackupFolderChannel.isNoSpaceError(IOException("broken pipe")))
  }

  @Test
  fun `pickDirectory launches ACTION_OPEN_DOCUMENT_TREE with persistable flags and handles cancel`() {
    val reply = messenger.invoke("pickDirectory")
    val intent = activity.launched.single()
    assertEquals(Intent.ACTION_OPEN_DOCUMENT_TREE, intent.action)
    assertTrue(intent.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION != 0)
    assertTrue(intent.flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION != 0)
    assertTrue(intent.flags and Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION != 0)

    // 并发第二次请求被拒绝
    val second = messenger.invoke("pickDirectory")
    assertEquals("already_active", second.errorCode)

    // 用户取消返回 null
    assertTrue(
      channel.onActivityResult(
        LocalBackupFolderChannel.PICK_DIRECTORY_REQUEST_CODE,
        Activity.RESULT_CANCELED,
        null,
      ),
    )
    assertTrue(reply.completed)
    assertNull(reply.errorCode)
    assertNull(reply.value)
  }

  @Test
  fun `checkDirectory reports invalid_uri cleanly for malformed URI`() {
    val reply = messenger.invoke("checkDirectory", mapOf("uri" to "not-a-tree-uri"))
    assertTrue(reply.completed)
    @Suppress("UNCHECKED_CAST")
    val map = reply.value as Map<String, Any?>
    assertEquals(false, map["accessible"])
    assertEquals(false, map["writable"])
    assertEquals("invalid_uri", map["errorCode"])
  }

  private class InMemorySafWriteOps(
    var supportsRename: Boolean = true,
    var failWriteOnTemp: Boolean = false,
    var failSecondRename: Boolean = false,
  ) : LocalBackupFolderChannel.Companion.SafWriteOps {
    private var nextId = 1
    // docUri -> (displayName, bytes)
    val docs = linkedMapOf<Uri, Pair<String, ByteArray>>()
    private var renameCount = 0

    fun seed(name: String, content: String): Uri {
      val uri = Uri.parse("content://test.saf/doc/${nextId++}")
      docs[uri] = name to content.toByteArray()
      return uri
    }

    fun contentByName(name: String): String? =
      docs.values.firstOrNull { it.first == name }?.second?.toString(Charsets.UTF_8)

    override fun findChildByName(treeUri: Uri, treeDocId: String, targetName: String): Uri? =
      docs.entries.firstOrNull { it.value.first == targetName }?.key

    override fun createDocument(parentDocUri: Uri, mimeType: String, displayName: String): Uri? {
      var actualName = displayName
      if (docs.values.any { it.first == actualName }) {
        val dot = displayName.lastIndexOf('.')
        val stem = if (dot > 0) displayName.substring(0, dot) else displayName
        val ext = if (dot > 0) displayName.substring(dot) else ""
        var suffix = 1
        while (docs.values.any { it.first == "$stem ($suffix)$ext" }) suffix++
        actualName = "$stem ($suffix)$ext"
      }
      val uri = Uri.parse("content://test.saf/doc/${nextId++}")
      docs[uri] = actualName to ByteArray(0)
      return uri
    }

    override fun openOutputStream(docUri: Uri): OutputStream {
      val entry = docs[docUri] ?: throw IOException("missing doc $docUri")
      if (failWriteOnTemp && entry.first.startsWith(".jotsy_tmp_")) {
        return object : OutputStream() {
          override fun write(b: Int) {
            throw IOException("Simulated disk disconnect mid-write")
          }
        }
      }
      val buffer = ByteArrayOutputStream()
      return object : OutputStream() {
        override fun write(b: Int) = buffer.write(b)
        override fun write(b: ByteArray, off: Int, len: Int) = buffer.write(b, off, len)
        override fun close() {
          val current = docs[docUri] ?: return
          docs[docUri] = current.first to buffer.toByteArray()
        }
      }
    }

    override fun renameDocument(docUri: Uri, newDisplayName: String): Uri? {
      if (!supportsRename) return null
      renameCount++
      if (failSecondRename && renameCount == 2) return null
      val existing = docs.remove(docUri) ?: return null
      val newUri = Uri.parse("content://test.saf/doc/${nextId++}")
      docs[newUri] = newDisplayName to existing.second
      return newUri
    }

    override fun deleteDocument(docUri: Uri) {
      docs.remove(docUri)
    }
  }

  private fun createTempSourceFile(content: String): File {
    val file = File.createTempFile("jotsy_saf_src_", ".zip")
    file.writeText(content)
    file.deleteOnExit()
    return file
  }

  @Test
  fun `writeFileSafely preserves both recovery points on same-second full ZIP collision`() {
    val ops = InMemorySafWriteOps(supportsRename = true)
    ops.seed("jotsy_backup_20260701_090000.zip", "FIRST_BACKUP")
    val src = createTempSourceFile("SECOND_BACKUP")
    val tree = Uri.parse("content://test.saf/tree/primary%3ABackups")

    val (writtenUri, written) = LocalBackupFolderChannel.writeFileSafely(
      treeUri = tree,
      treeDocId = "primary:Backups",
      parentDocUri = tree,
      sourceFile = src,
      safeName = "jotsy_backup_20260701_090000.zip",
      effectiveMime = "application/zip",
      ops = ops,
    )

    assertEquals(src.length(), written)
    assertEquals("FIRST_BACKUP", ops.contentByName("jotsy_backup_20260701_090000.zip"))
    assertEquals("jotsy_backup_20260701_090000_2.zip", ops.docs[writtenUri]?.first)
    assertEquals("SECOND_BACKUP", ops.contentByName("jotsy_backup_20260701_090000_2.zip"))
    assertEquals(2, ops.docs.size)
  }

  @Test
  fun `writeFileSafely preserves existing file when mid-write fails`() {
    val ops = InMemorySafWriteOps(failWriteOnTemp = true)
    val fileName = "jotsy_inc_20260701_090000000000Z_deadbeef_0123456789abcdef.idx"
    ops.seed(fileName, "OLD_GOOD_INDEX")
    val src = createTempSourceFile("NEW_INDEX_PAYLOAD")
    val tree = Uri.parse("content://test.saf/tree/primary%3ABackups")

    var failed = false
    try {
      LocalBackupFolderChannel.writeFileSafely(
        treeUri = tree,
        treeDocId = "primary:Backups",
        parentDocUri = tree,
        sourceFile = src,
        safeName = fileName,
        effectiveMime = "application/vnd.jotsy.backup",
        ops = ops,
      )
    } catch (_: IOException) {
      failed = true
    }

    assertTrue(failed)
    assertEquals("OLD_GOOD_INDEX", ops.contentByName(fileName))
    assertEquals(1, ops.docs.size)
  }

  @Test
  fun `writeFileSafely atomically replaces existing file after full write succeeds`() {
    val ops = InMemorySafWriteOps(supportsRename = true)
    val fileName = "jotsy_inc_20260701_090000000000Z_deadbeef_0123456789abcdef.idx"
    ops.seed(fileName, "OLD_GOOD_INDEX")
    val src = createTempSourceFile("NEW_VERIFIED_INDEX")
    val tree = Uri.parse("content://test.saf/tree/primary%3ABackups")

    val (_, written) = LocalBackupFolderChannel.writeFileSafely(
      treeUri = tree,
      treeDocId = "primary:Backups",
      parentDocUri = tree,
      sourceFile = src,
      safeName = fileName,
      effectiveMime = "application/vnd.jotsy.backup",
      ops = ops,
    )

    assertEquals(src.length(), written)
    assertEquals("NEW_VERIFIED_INDEX", ops.contentByName(fileName))
    assertEquals(1, ops.docs.size)
  }

  @Test
  fun `writeFileSafely restores old file when second rename fails`() {
    val ops = InMemorySafWriteOps(supportsRename = true, failSecondRename = true)
    val fileName = "jotsy_inc_20260701_090000000000Z_deadbeef_0123456789abcdef.idx"
    ops.seed(fileName, "OLD_GOOD_INDEX")
    val src = createTempSourceFile("NEW_INDEX_PAYLOAD")
    val tree = Uri.parse("content://test.saf/tree/primary%3ABackups")

    var failed = false
    try {
      LocalBackupFolderChannel.writeFileSafely(
        treeUri = tree,
        treeDocId = "primary:Backups",
        parentDocUri = tree,
        sourceFile = src,
        safeName = fileName,
        effectiveMime = "application/vnd.jotsy.backup",
        ops = ops,
      )
    } catch (_: IOException) {
      failed = true
    }

    assertTrue(failed)
    assertEquals("OLD_GOOD_INDEX", ops.contentByName(fileName))
    assertEquals(1, ops.docs.size)
  }

  @Test
  fun `recovery backup name is never treated as temp part and auto-restores when original is missing`() {
    val originalName = "jotsy_inc_20260701_090000000000Z_deadbeef_0123456789abcdef.idx"
    val recoveryName = LocalBackupFolderChannel.buildRecoveryBackupName(originalName)

    assertFalse(LocalBackupFolderChannel.isTempPartFileName(recoveryName))
    assertEquals(originalName, LocalBackupFolderChannel.parseRecoveryOriginalName(recoveryName))

    // 场景 1：进程在旧文件改名后、新文件就位前崩溃 -> 即使 includeTemp=true（清理模式）
    // 也绝不把 .jotsy_prev_* 当作 .part 暴露删除，而是自动恢复回原名。
    val ops = InMemorySafWriteOps(supportsRename = true)
    val orphanedOldUri = ops.seed(recoveryName, "RECOVERABLE_OLD_BACKUP")
    val staleTempUri = ops.seed(".jotsy_tmp_stale.part", "PARTIAL_BYTES")
    val listedForClean = LocalBackupFolderChannel.recoverAndFilterListedEntries(
      rawEntries = listOf(
        LocalBackupFolderChannel.Companion.ListedSafEntry(recoveryName, orphanedOldUri, 22L, 1000L),
        LocalBackupFolderChannel.Companion.ListedSafEntry(".jotsy_tmp_stale.part", staleTempUri, 13L, 1000L),
      ),
      includeTemp = true,
      renameDocument = { uri, target -> ops.renameDocument(uri, target) },
      deleteDocument = { uri -> ops.deleteDocument(uri) },
    )
    assertEquals("RECOVERABLE_OLD_BACKUP", ops.contentByName(originalName))
    assertTrue(listedForClean.any { it.fileName == originalName })
    assertTrue(listedForClean.any { it.fileName == ".jotsy_tmp_stale.part" })
    assertFalse(listedForClean.any { it.fileName == recoveryName })

    // 场景 2：新文件已安全就位且仍残留 .jotsy_prev_* -> 自动清理旧暂避副本，保留新文件。
    val ops2 = InMemorySafWriteOps(supportsRename = true)
    val newUri = ops2.seed(originalName, "NEW_COMPLETE_BACKUP")
    val leftoverPrevUri = ops2.seed(recoveryName, "SUPERSEDED_OLD_BACKUP")
    val listedAfter = LocalBackupFolderChannel.recoverAndFilterListedEntries(
      rawEntries = listOf(
        LocalBackupFolderChannel.Companion.ListedSafEntry(originalName, newUri, 19L, 2000L),
        LocalBackupFolderChannel.Companion.ListedSafEntry(recoveryName, leftoverPrevUri, 21L, 1000L),
      ),
      includeTemp = false,
      renameDocument = { uri, target -> ops2.renameDocument(uri, target) },
      deleteDocument = { uri -> ops2.deleteDocument(uri) },
    )
    assertEquals("NEW_COMPLETE_BACKUP", ops2.contentByName(originalName))
    assertEquals(1, ops2.docs.size)
    assertEquals(listOf(originalName), listedAfter.map { it.fileName })
  }
}
