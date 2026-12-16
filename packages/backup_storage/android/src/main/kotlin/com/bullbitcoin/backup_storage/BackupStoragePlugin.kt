package com.bullbitcoin.backup_storage

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.database.ContentObserver
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.system.ErrnoException
import android.system.OsConstants
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class BackupStoragePlugin : FlutterPlugin, ActivityAware,
    MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {

    private lateinit var channel: MethodChannel
    private lateinit var resolver: ContentResolver
    // Provider work (listing, reading, creating, deleting): one thread, so writes stay ordered.
    // A slow provider holds this thread, so nothing that must stay prompt runs on it.
    private lateinit var io: ExecutorService
    // Closing and releasing touch no provider: they never wait behind a long operation.
    private lateinit var control: ExecutorService
    private val main = Handler(Looper.getMainLooper())
    private var binding: ActivityPluginBinding? = null
    private var picker: Picker? = null
    // Read on io, closed on control. Closing a selection never releases a persisted URI.
    private val selections = ConcurrentHashMap<String, Selection>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        io = Executors.newSingleThreadExecutor()
        control = Executors.newSingleThreadExecutor()
        resolver = binding.applicationContext.contentResolver
        channel = MethodChannel(binding.binaryMessenger, "com.bullbitcoin.backup_storage/folder")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        finishPicker()?.result?.error("unavailable", null, null)
        io.shutdown()
        control.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addActivityResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() {
        binding?.removeActivityResultListener(this)
        binding = null
    }

    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        finishPicker()?.result?.error("unavailable", null, null)
        // A map operation, no provider call: it must not wait behind a stuck operation.
        selections.clear()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> respond(result) { pick(result) }
            "pickVaultFolder" -> respond(result) {
                pick(result, call.required<Boolean>("writable"))
            }
            "closeSelection", "release" -> submit(control, result, bounded = false) {
                it.success(operate(call))
            }
            "inspect", "list", "listBounded", "create", "read", "delete", "persistSelection" ->
                submit(io, result) { it.success(operate(call)) }
            else -> result.notImplemented()
        }
    }

    private fun pick(result: MethodChannel.Result, writable: Boolean? = null) {
        val activity = binding?.activity ?: throw FolderError("unavailable")
        if (picker != null) throw FolderError("unavailable")
        val request = nextRequest.getAndUpdate { if (it == 49999) 42000 else it + 1 }
        val timeout = Runnable {
            if (picker?.request == request) {
                finishPicker()?.result?.error("unavailable", null, null)
                activity.finishActivity(request)
            }
        }
        val flags = if (writable == false) Intent.FLAG_GRANT_READ_URI_PERMISSION else accessFlags
        picker = Picker(request, result, timeout, writable)
        try {
            activity.startActivityForResult(
                Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                    flags or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
                ),
                request,
            )
            main.postDelayed(timeout, 115_000)
        } catch (error: Exception) {
            finishPicker()
            throw error
        }
    }

    private fun finishPicker(): Picker? {
        val current = picker
        picker = null
        current?.let { main.removeCallbacks(it.timeout) }
        return current
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (picker?.request != requestCode) return false
        val current = finishPicker() ?: return false
        if (resultCode != Activity.RESULT_OK) {
            current.result.error("cancelled", null, null)
            return true
        }

        submit(io, current.result) { result ->
            run {
                val selection = data ?: throw FolderError("permissionRevoked")
                val tree = selection.data ?: throw FolderError("permissionRevoked")
                val required = if (current.writable == false) Intent.FLAG_GRANT_READ_URI_PERMISSION else accessFlags
                if ((selection.flags and required) != required) {
                    throw FolderError("permissionRevoked")
                }
                if (current.writable != null) {
                    val info = inspect(tree)
                    val id = UUID.randomUUID().toString()
                    selections[id] = Selection(tree, current.writable)
                    result.success(info + mapOf("token" to tree.toString(), "lease" to id))
                    return@run
                }
                val existed = hasGrant(tree)
                resolver.takePersistableUriPermission(tree, accessFlags)
                try {
                    result.success(inspect(tree) + ("token" to tree.toString()))
                } catch (error: Exception) {
                    if (!existed) release(tree)
                    throw error
                }
            }
        }
        return true
    }

    private fun operate(call: MethodCall): Any? {
        val lease = call.argument<String>("lease")
        if (call.method == "closeSelection") {
            if (lease != null) selections.remove(lease)
            return null
        }
        val tree = Uri.parse(call.required<String>("token"))
        val selection = lease?.let { selections[it] ?: throw FolderError("permissionRevoked") }
        if (selection != null && selection.tree != tree) throw FolderError("permissionRevoked")
        if (call.method == "release") {
            if (selection != null) throw FolderError("permissionRevoked")
            release(tree)
            return null
        }
        if (selection == null && !hasGrant(tree)) throw FolderError("permissionRevoked")
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val root = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
        val name = verifyRoot(root)
        val accountId = "${tree.authority}:$rootId"
        if (call.method != "inspect" && call.required<String>("accountId") != accountId) {
            throw FolderError("permissionRevoked")
        }

        return when (call.method) {
            "inspect" -> mapOf("id" to accountId, "name" to name)
            "persistSelection" -> {
                if (selection?.writable != true) throw FolderError("permissionRevoked")
                if (!hasGrant(tree)) resolver.takePersistableUriPermission(tree, accessFlags)
                null
            }
            "list" -> {
                val (entries, truncated) = childrenPage(tree, maxEntries)
                if (truncated) throw FolderError("unavailable")
                entries
            }
            "listBounded" -> {
                val limit = call.required<Int>("maxObjects")
                if (limit <= 0) throw FolderError("unexpected")
                val (entries, truncated) = childrenPage(tree, limit.coerceAtMost(maxEntries))
                mapOf("objects" to entries, "truncated" to truncated)
            }
            "create" -> {
                if (selection?.writable == false) throw FolderError("permissionRevoked")
                create(tree, root, call)
            }
            "read" -> {
                val maxBytes = call.required<Number>("maxBytes").toLong()
                val target = child(tree, call.required("id"), maxBytes, call.argument<Int>("maxObjects"))
                read(target, maxBytes)
            }
            "delete" -> {
                if (selection != null) throw FolderError("permissionRevoked")
                val target = child(tree, call.required("id"))
                if (!DocumentsContract.deleteDocument(resolver, target)) {
                    throw FolderError("unavailable")
                }
                null
            }
            else -> throw FolderError("unexpected")
        }
    }

    private fun hasGrant(tree: Uri) = resolver.persistedUriPermissions.any {
        it.uri == tree && it.isReadPermission && it.isWritePermission
    }

    private fun release(tree: Uri) {
        val grant = resolver.persistedUriPermissions.firstOrNull { it.uri == tree } ?: return
        var flags = 0
        if (grant.isReadPermission) flags = flags or Intent.FLAG_GRANT_READ_URI_PERMISSION
        if (grant.isWritePermission) flags = flags or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        if (flags != 0) resolver.releasePersistableUriPermission(tree, flags)
    }

    private fun inspect(tree: Uri): Map<String, String> {
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        val root = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
        val entry = verifyRoot(root)
        return mapOf("id" to "${tree.authority}:$rootId", "name" to entry)
    }

    private fun verifyRoot(root: Uri): String {
        try {
            return resolver.query(
                root, arrayOf(Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE), null, null, null,
            )?.use {
                if (!it.moveToFirst() || it.getString(1) != Document.MIME_TYPE_DIR) {
                    throw FolderError("permissionRevoked")
                }
                it.getString(0)
            } ?: throw FolderError("unavailable")
        } catch (error: FileNotFoundException) {
            throw FolderError("permissionRevoked")
        } catch (error: IllegalArgumentException) {
            throw FolderError("permissionRevoked")
        }
    }

    private fun childrenPage(tree: Uri, limit: Int): Pair<List<Map<String, Any?>>, Boolean> {
        val parent = DocumentsContract.getTreeDocumentId(tree)
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
        val deadline = SystemClock.elapsedRealtime() + loadingWaitMs
        while (true) {
            val latch = CountDownLatch(1)
            val observer = object : ContentObserver(main) {
                override fun onChange(selfChange: Boolean) = latch.countDown()
            }
            resolver.registerContentObserver(uri, false, observer)
            try {
                val (entries, truncated, loading) = queryChildren(uri, limit)
                // A provider still loading returns a partial list: never report it as complete.
                if (!loading) return entries to truncated
                val remaining = deadline - SystemClock.elapsedRealtime()
                if (remaining <= 0 || !latch.await(remaining, TimeUnit.MILLISECONDS)) {
                    return entries to true
                }
            } finally {
                resolver.unregisterContentObserver(observer)
            }
        }
    }

    private fun queryChildren(uri: Uri, limit: Int): Triple<List<Map<String, Any?>>, Boolean, Boolean> {
        return resolver.query(uri, columns, null, null, null)?.use { cursor ->
            val loading = cursor.extras?.getBoolean(DocumentsContract.EXTRA_LOADING, false) == true
            var examined = 0
            var truncated = false
            val entries = buildList<Map<String, Any?>> {
                while (cursor.moveToNext()) {
                    if (examined >= limit) {
                        truncated = true
                        break
                    }
                    examined++
                    if (cursor.getString(2) != Document.MIME_TYPE_DIR) {
                        add(
                            mapOf(
                                "id" to cursor.getString(0),
                                "name" to cursor.getString(1),
                                "size" to if (cursor.isNull(3)) null else cursor.getLong(3),
                                "modifiedMs" to if (cursor.isNull(4)) null else cursor.getLong(4),
                            ),
                        )
                    }
                }
            }
            Triple(entries, truncated, loading)
        } ?: throw FolderError("unavailable")
    }

    private fun child(tree: Uri, id: String, maxBytes: Long? = null, limit: Int? = null): Uri {
        val (entries, truncated) = childrenPage(tree, limit?.coerceIn(1, maxEntries) ?: maxEntries)
        val entry = entries.firstOrNull { it["id"] == id }
            ?: throw FolderError(if (truncated) "unavailable" else "notFound")
        val size = entry["size"] as? Long
        if (maxBytes != null && size != null && size > maxBytes) throw FolderError("tooLarge")
        return DocumentsContract.buildDocumentUriUsingTree(tree, id)
    }

    private fun create(tree: Uri, root: Uri, call: MethodCall): Map<String, Any> {
        val name = call.required<String>("name")
        if (name.isEmpty() || name == "." || name == ".." || name.any { it == '/' || it == '\\' || it == '\u0000' }) {
            throw FolderError("unexpected")
        }
        val bytes = call.required<ByteArray>("bytes")
        val (existing, truncated) = childrenPage(tree, maxEntries - 1)
        if (truncated) throw FolderError("unavailable")
        if (existing.any { it["name"] == name }) throw FolderError("unavailable")

        val target = DocumentsContract.createDocument(resolver, root, call.required("mimeType"), name)
            ?: throw FolderError("unavailable")
        val id = DocumentsContract.getDocumentId(target)
        if (existing.any { it["id"] == id }) throw FolderError("unavailable")
        try {
            val actualName = resolver.query(
                target, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null,
            )?.use { if (it.moveToFirst()) it.getString(0) else null }
            if (actualName != name) throw FolderError("unavailable")
            val stream = resolver.openOutputStream(target, "wt") ?: throw FolderError("unavailable")
            stream.use { it.write(bytes) }
        } catch (error: Exception) {
            try {
                DocumentsContract.deleteDocument(resolver, target)
            } catch (_: Exception) {
                // The caller can reconcile an ambiguous create by name.
            }
            throw error
        }
        return mapOf("id" to id, "name" to name, "size" to bytes.size)
    }

    private fun read(target: Uri, maxBytes: Long): ByteArray {
        if (maxBytes < 0) throw FolderError("tooLarge")
        val source = resolver.openInputStream(target) ?: throw FolderError("unavailable")
        return source.use {
            val output = ByteArrayOutputStream()
            val chunk = ByteArray(8192)
            var total = 0L
            while (true) {
                val count = it.read(chunk, 0, (minOf(chunk.size - 1L, maxBytes - total) + 1).toInt())
                if (count == -1) break
                total += count
                if (total > maxBytes) throw FolderError("tooLarge")
                output.write(chunk, 0, count)
            }
            output.toByteArray()
        }
    }

    /**
     * Runs [work] on [executor] and answers [result] once: with the work's outcome, or with
     * "unavailable" when it has not finished in [operationTimeoutMs], whether it is stuck in the
     * provider or still queued behind an operation that is. A late outcome is dropped.
     */
    private fun submit(
        executor: ExecutorService,
        result: MethodChannel.Result,
        bounded: Boolean = true,
        work: (MethodChannel.Result) -> Unit,
    ) {
        val once = OnceResult(result)
        val expire = Runnable { once.error("unavailable", null, null) }
        if (bounded) {
            once.onAnswered = { main.removeCallbacks(expire) }
            main.postDelayed(expire, operationTimeoutMs)
        }
        try {
            executor.execute { respond(once) { work(once) } }
        } catch (_: RejectedExecutionException) {
            once.error("unavailable", null, null)
        }
    }

    private fun respond(result: MethodChannel.Result, operation: () -> Unit) {
        try {
            operation()
        } catch (error: Exception) {
            val cause = generateSequence<Throwable>(error) { it.cause?.takeUnless { cause -> cause === it } }
            val code = when {
                error is FolderError -> error.code
                cause.any {
                    it is ErrnoException && (it.errno == OsConstants.ENOSPC || it.errno == OsConstants.EDQUOT)
                } -> "quotaExceeded"
                error is SecurityException -> "permissionRevoked"
                error is FileNotFoundException -> "notFound"
                error is IOException -> "unavailable"
                else -> "unexpected"
            }
            result.error(code, null, null)
        }
    }

    private fun <T> MethodCall.required(key: String): T =
        argument<T>(key) ?: throw FolderError("unexpected")

    private class FolderError(val code: String) : Exception()

    private class OnceResult(private val delegate: MethodChannel.Result) : MethodChannel.Result {
        private val answered = AtomicBoolean(false)
        var onAnswered: (() -> Unit)? = null

        override fun success(result: Any?) {
            if (answered.compareAndSet(false, true)) {
                onAnswered?.invoke()
                delegate.success(result)
            }
        }

        override fun error(code: String, message: String?, details: Any?) {
            if (answered.compareAndSet(false, true)) {
                onAnswered?.invoke()
                delegate.error(code, message, details)
            }
        }

        override fun notImplemented() {
            if (answered.compareAndSet(false, true)) {
                onAnswered?.invoke()
                delegate.notImplemented()
            }
        }
    }
    private data class Picker(
        val request: Int, val result: MethodChannel.Result, val timeout: Runnable, val writable: Boolean?,
    )
    private data class Selection(val tree: Uri, val writable: Boolean)

    companion object {
        private val nextRequest = AtomicInteger(42000)
        private const val maxEntries = 128
        private const val loadingWaitMs = 5000L
        // What a caller waits for any provider operation, queued time included.
        private const val operationTimeoutMs = 60_000L
        private const val accessFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        private val columns = arrayOf(
            Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED,
        )
    }
}
