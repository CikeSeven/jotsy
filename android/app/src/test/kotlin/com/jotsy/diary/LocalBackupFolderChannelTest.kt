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
  fun `writeFileSafely preserves existing backup when mid-write fails`() {
    val ops = InMemorySafWriteOps(failWriteOnTemp = true)
    ops.seed("jotsy_backup_20260701_090000.zip", "OLD_GOOD_BACKUP")
    val src = createTempSourceFile("NEW_BACKUP_PAYLOAD")
    val tree = Uri.parse("content://test.saf/tree/primary%3ABackups")

    var failed = false
    try {
      LocalBackupFolderChannel.writeFileSafely(
        treeUri = tree,
        treeDocId = "primary:Backups",
        parentDocUri = tree,
        sourceFile = src,
        safeName = "jotsy_backup_20260701_090000.zip",
        effectiveMime = "application/zip",
        ops = ops,
      )
    } catch (_: IOException) {
      failed = true
    }

    assertTrue(failed)
    assertEquals("OLD_GOOD_BACKUP", ops.contentByName("jotsy_backup_20260701_090000.zip"))
    assertEquals(1, ops.docs.size)
  }

  @Test
  fun `writeFileSafely atomically replaces existing backup after full write succeeds`() {
    val ops = InMemorySafWriteOps(supportsRename = true)
    ops.seed("jotsy_backup_20260701_090000.zip", "OLD_GOOD_BACKUP")
    val src = createTempSourceFile("NEW_VERIFIED_BACKUP")
    val tree = Uri.parse("content://test.saf/tree/primary%3ABackups")

    val (_, written) = LocalBackupFolderChannel.writeFileSafely(
      treeUri = tree,
      treeDocId = "primary:Backups",
      parentDocUri = tree,
      sourceFile = src,
      safeName = "jotsy_backup_20260701_090000.zip",
      effectiveMime = "application/zip",
      ops = ops,
    )

    assertEquals(src.length(), written)
    assertEquals("NEW_VERIFIED_BACKUP", ops.contentByName("jotsy_backup_20260701_090000.zip"))
    assertEquals(1, ops.docs.size)
  }

  @Test
  fun `writeFileSafely restores old backup when second rename fails`() {
    val ops = InMemorySafWriteOps(supportsRename = true, failSecondRename = true)
    ops.seed("jotsy_backup_20260701_090000.zip", "OLD_GOOD_BACKUP")
    val src = createTempSourceFile("NEW_BACKUP_PAYLOAD")
    val tree = Uri.parse("content://test.saf/tree/primary%3ABackups")

    var failed = false
    try {
      LocalBackupFolderChannel.writeFileSafely(
        treeUri = tree,
        treeDocId = "primary:Backups",
        parentDocUri = tree,
        sourceFile = src,
        safeName = "jotsy_backup_20260701_090000.zip",
        effectiveMime = "application/zip",
        ops = ops,
      )
    } catch (_: IOException) {
      failed = true
    }

    assertTrue(failed)
    assertEquals("OLD_GOOD_BACKUP", ops.contentByName("jotsy_backup_20260701_090000.zip"))
    assertEquals(1, ops.docs.size)
  }

  @Test
  fun `writeFileSafely keeps existing ZIP intact when provider does not support rename`() {
    val ops = InMemorySafWriteOps(supportsRename = false)
    ops.seed("jotsy_backup_20260701_090000.zip", "OLD_GOOD_BACKUP")
    val src = createTempSourceFile("NEW_SECOND_BACKUP")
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
    assertEquals("OLD_GOOD_BACKUP", ops.contentByName("jotsy_backup_20260701_090000.zip"))
    assertEquals("NEW_SECOND_BACKUP", ops.docs[writtenUri]?.second?.toString(Charsets.UTF_8))
    assertEquals(2, ops.docs.size)
  }
}
