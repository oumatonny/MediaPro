package com.mediapro.mediapro

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Point
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.OperationCanceledException
import android.os.SystemClock
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Marker for "no result" from a background block (Flutter receives null). */
private val NONE = Any()

// AudioServiceFragmentActivity: background music (audio_service) plus the
// FragmentActivity that BiometricPrompt needs.
class MainActivity : AudioServiceFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor() // PIN + vault index
    private val mediaWorkers = Executors.newFixedThreadPool(3) // queries, thumbnails
    private val fileWorkers = Executors.newFixedThreadPool(2) // copies, zips
    private val main = Handler(Looper.getMainLooper())

    private lateinit var platform: MethodChannel
    private lateinit var filesChannel: MethodChannel
    private lateinit var vaultChannel: MethodChannel

    // System pickers and confirmation dialogs. Registered at construction,
    // as the Activity Result API requires.
    private var pendingResult: ((Int, Intent?) -> Unit)? = null
    private val launcher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        val cb = pendingResult
        pendingResult = null
        cb?.invoke(it.resultCode, it.data)
    }
    private var pendingSender: ((Boolean) -> Unit)? = null
    private val senderLauncher = registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) {
        val cb = pendingSender
        pendingSender = null
        cb?.invoke(it.resultCode == Activity.RESULT_OK)
    }

    private fun launch(intent: Intent, result: MethodChannel.Result, cb: (Int, Intent?) -> Unit) {
        if (pendingResult != null) return result.error("busy", "Another picker is open", null)
        pendingResult = cb
        try {
            launcher.launch(intent)
        } catch (e: ActivityNotFoundException) {
            pendingResult = null
            result.error("noApp", "No app can handle this", null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val media = MediaStoreBridge(applicationContext)
        val files = SafFiles(applicationContext)
        val lock = VaultLock(applicationContext)
        val store = VaultStore(applicationContext)
        val bio = VaultBiometric(this, lock)

        platform = MethodChannel(messenger, "mediapro/platform")
        platform.setMethodCallHandler { call, result -> handlePlatform(call, result) }

        MethodChannel(messenger, "mediapro/media").setMethodCallHandler { call, result ->
            handleMedia(media, call, result)
        }

        filesChannel = MethodChannel(messenger, "mediapro/files")
        filesChannel.setMethodCallHandler { call, result -> handleFiles(files, call, result) }

        MethodChannel(messenger, "mediapro/vault_lock").setMethodCallHandler { call, result ->
            handleLock(lock, store, bio, call, result)
        }

        vaultChannel = MethodChannel(messenger, "mediapro/vault")
        vaultChannel.setMethodCallHandler { call, result -> handleVault(store, call, result) }
    }

    // ---- platform --------------------------------------------------------

    private fun handlePlatform(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "sdkInt" -> result.success(Build.VERSION.SDK_INT)
            "appVersion" -> {
                val info = packageManager.getPackageInfo(packageName, 0)
                @Suppress("DEPRECATION")
                val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                result.success(mapOf("name" to info.versionName, "code" to code))
            }
            "keepScreenOn" -> {
                setWindowFlag(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON, call.argument<Boolean>("on") == true)
                result.success(null)
            }
            "getBrightness" -> {
                val own = window.attributes.screenBrightness
                val value = if (own >= 0) own else runCatching {
                    Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255f
                }.getOrDefault(0.5f)
                result.success(value.toDouble())
            }
            "setBrightness" -> {
                // Only this window; -1 returns to the system brightness.
                val v = call.argument<Double>("value") ?: -1.0
                window.attributes = window.attributes.apply {
                    screenBrightness = if (v < 0) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                    else v.toFloat().coerceIn(0.01f, 1f)
                }
                result.success(null)
            }
            "getVolume" -> {
                val audio = getSystemService(AudioManager::class.java)
                result.success(mapOf(
                    "current" to audio.getStreamVolume(AudioManager.STREAM_MUSIC),
                    "max" to audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC),
                ))
            }
            "setVolume" -> {
                val audio = getSystemService(AudioManager::class.java)
                audio.setStreamVolume(AudioManager.STREAM_MUSIC, call.argument<Int>("value") ?: 0, 0)
                result.success(null)
            }
            "pipSupported" -> result.success(
                packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE),
            )
            "enterPip" -> {
                val w = (call.argument<Int>("width") ?: 16).coerceAtLeast(1)
                val h = (call.argument<Int>("height") ?: 9).coerceAtLeast(1)
                // Android accepts ratios between 1:2.39 and 2.39:1.
                val ratio = (w.toDouble() / h).coerceIn(1 / 2.39, 2.39)
                val params = PictureInPictureParams.Builder()
                    .setAspectRatio(Rational((ratio * 1000).toInt(), 1000))
                    .build()
                result.success(runCatching { enterPictureInPictureMode(params) }.getOrDefault(false))
            }
            "share" -> {
                val uris = call.argument<List<String>>("uris").orEmpty().map(Uri::parse)
                val mime = call.argument<String>("mime") ?: "*/*"
                if (uris.isEmpty()) return result.success(false)
                val intent = if (uris.size == 1) {
                    Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
                } else {
                    Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(uris))
                }.apply {
                    type = mime
                    clipData = ClipData.newRawUri(null, uris[0]).apply { uris.drop(1).forEach { addItem(ClipData.Item(it)) } }
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(Intent.createChooser(intent, null))
                result.success(true)
            }
            "openWith" -> {
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(Uri.parse(call.argument<String>("uri")!!), call.argument<String>("mime") ?: "*/*")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                try {
                    startActivity(Intent.createChooser(intent, null))
                    result.success(true)
                } catch (e: ActivityNotFoundException) {
                    result.success(false)
                }
            }
            "storage" -> background(result, mediaWorkers) { storageVolumes() }
            "cacheSize" -> background(result, mediaWorkers) { dirSize(cacheDir) }
            "clearCache" -> background(result, mediaWorkers) {
                cacheDir.listFiles()?.forEach { it.deleteRecursively() }
                true
            }
            else -> result.notImplemented()
        }
    }

    private fun setWindowFlag(flag: Int, on: Boolean) {
        if (on) window.addFlags(flag) else window.clearFlags(flag)
    }

    private fun dirSize(f: File): Long = if (f.isDirectory) f.listFiles()?.sumOf { dirSize(it) } ?: 0 else f.length()

    private fun storageVolumes(): List<Map<String, Any?>> {
        val sm = getSystemService(StorageManager::class.java)
        val stats = getSystemService(android.app.usage.StorageStatsManager::class.java)
        return sm.storageVolumes.mapNotNull { v ->
            if (v.state != android.os.Environment.MEDIA_MOUNTED) return@mapNotNull null
            val (total, free) = if (v.isPrimary) {
                // Exact figures for internal storage (includes system space).
                stats.getTotalBytes(StorageManager.UUID_DEFAULT) to stats.getFreeBytes(StorageManager.UUID_DEFAULT)
            } else {
                val dir = if (Build.VERSION.SDK_INT >= 30) v.directory else null
                if (dir == null) return@mapNotNull mapOf(
                    "name" to v.getDescription(this), "primary" to false,
                    "removable" to v.isRemovable, "total" to null, "free" to null,
                )
                val fs = android.os.StatFs(dir.path)
                fs.totalBytes to fs.availableBytes
            }
            mapOf(
                "name" to v.getDescription(this),
                "primary" to v.isPrimary,
                "removable" to v.isRemovable,
                "total" to total,
                "free" to free,
            )
        }
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPip, newConfig)
        if (::platform.isInitialized) platform.invokeMethod("pipChanged", inPip)
    }

    // ---- media library ---------------------------------------------------

    private fun handleMedia(media: MediaStoreBridge, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "query" -> background(result, mediaWorkers) {
                media.query(call.argument<String>("kind")!!, call.argument<String>("scanId"))
            }
            "cancelScan" -> {
                media.scans[call.argument<String>("scanId")]?.cancel()
                result.success(null)
            }
            "thumbnail" -> background(result, mediaWorkers) {
                media.thumbnail(
                    call.argument<String>("uri")!!,
                    call.argument<String>("kind")!!,
                    call.argument<Int>("size") ?: 256,
                ) ?: NONE
            }
            "image" -> background(result, mediaWorkers) {
                media.image(call.argument<String>("uri")!!, call.argument<Int>("maxSide") ?: 2560) ?: NONE
            }
            "exists" -> background(result, mediaWorkers) { media.exists(call.argument<String>("uri")!!) }
            "readText" -> background(result, mediaWorkers) { media.readText(call.argument<String>("uri")!!) }
            "fingerprint" -> background(result, mediaWorkers) {
                media.fingerprint(call.argument<String>("uri")!!) ?: NONE
            }
            "pickFile" -> {
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                }
                launch(intent, result) { code, data ->
                    val uri = data?.data
                    if (code != Activity.RESULT_OK || uri == null) return@launch result.success(null)
                    result.success(mapOf("uri" to uri.toString(), "name" to displayName(uri)))
                }
            }
            "delete" -> {
                val uris = call.argument<List<String>>("uris").orEmpty()
                val request = media.deleteRequest(uris) ?: return result.error("unsupported", "Android 11+ only", null)
                if (pendingSender != null) return result.error("busy", "Busy", null)
                pendingSender = { ok -> result.success(ok) }
                senderLauncher.launch(IntentSenderRequest.Builder(request.intentSender).build())
            }
            else -> result.notImplemented()
        }
    }

    private fun displayName(uri: Uri): String? = runCatching {
        contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
    }.getOrNull()

    // ---- file manager ----------------------------------------------------

    private fun handleFiles(files: SafFiles, call: MethodCall, result: MethodChannel.Result) {
        fun tree(key: String = "tree") = Uri.parse(call.argument<String>(key)!!)
        fun arg(key: String) = call.argument<String>(key)!!
        when (call.method) {
            "pickRoot" -> {
                launch(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), result) { code, data ->
                    val uri = data?.data
                    if (code != Activity.RESULT_OK || uri == null) return@launch result.success(null)
                    background(result, fileWorkers) {
                        files.persist(uri)
                        files.stat(uri, DocumentsContract.getTreeDocumentId(uri))
                    }
                }
            }
            "roots" -> background(result, fileWorkers) { files.roots() }
            "release" -> background(result, fileWorkers) { files.release(tree()); true }
            "list" -> background(result, fileWorkers) { files.list(tree(), arg("id")) }
            "stat" -> background(result, fileWorkers) { files.stat(tree(), arg("id")) }
            "size" -> background(result, fileWorkers) { files.size(tree(), arg("id")) }
            "createDir" -> background(result, fileWorkers) { files.createDir(tree(), arg("parent"), arg("name")) }
            "rename" -> background(result, fileWorkers) { files.rename(tree(), arg("id"), arg("name")) }
            "delete" -> background(result, fileWorkers) { files.delete(tree(), arg("id")); true }
            "transfer" -> {
                val opId = arg("opId")
                background(result, fileWorkers) {
                    files.transfer(
                        tree(), arg("id"), arg("sourceParent"), tree("targetTree"), arg("targetParent"),
                        call.argument<Boolean>("move") == true, arg("conflict"), opId, progress(filesChannel, opId),
                    )
                }
            }
            "zip" -> {
                val opId = arg("opId")
                background(result, fileWorkers) {
                    files.zip(tree(), call.argument<List<String>>("ids")!!, arg("parent"), arg("name"), opId,
                        progress(filesChannel, opId))
                }
            }
            "unzip" -> {
                val opId = arg("opId")
                background(result, fileWorkers) {
                    files.unzip(tree(), arg("id"), arg("parent"), opId, progress(filesChannel, opId))
                }
            }
            "cancel" -> {
                files.cancelled += arg("opId")
                result.success(null)
            }
            "finish" -> {
                files.cancelled -= arg("opId")
                result.success(null)
            }
            "search" -> background(result, fileWorkers) { files.search(tree(), arg("id"), arg("query")) }
            "thumbnail" -> background(result, mediaWorkers) {
                val size = call.argument<Int>("size") ?: 256
                val bmp = runCatching {
                    DocumentsContract.getDocumentThumbnail(contentResolver, Uri.parse(arg("uri")), Point(size, size), null)
                }.getOrNull() ?: return@background NONE
                ByteArrayOutputStream().also { bmp.compress(Bitmap.CompressFormat.JPEG, 80, it); bmp.recycle() }.toByteArray()
            }
            else -> result.notImplemented()
        }
    }

    /** Byte-progress callback that reports to Dart at most every 200 ms. */
    private fun progress(channel: MethodChannel, opId: String): (Long) -> Unit {
        var bytes = 0L
        var last = 0L
        return { delta ->
            bytes += delta
            val now = SystemClock.uptimeMillis()
            if (now - last > 200) {
                last = now
                val snapshot = bytes
                main.post { channel.invokeMethod("progress", mapOf("opId" to opId, "bytes" to snapshot)) }
            }
        }
    }

    // ---- vault lock ------------------------------------------------------

    private fun handleLock(
        lock: VaultLock,
        store: VaultStore,
        bio: VaultBiometric,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        when (call.method) {
            "hasPin" -> result.success(lock.hasPin())
            "lockoutRemainingMs" -> result.success(lock.lockoutRemainingMs())
            "isUnlocked" -> result.success(VaultSession.dek() != null)
            // PIN hashing is deliberately slow; keep it off the UI thread.
            "setPin" -> background(result) {
                lock.setPin(call.argument<String>("pin")!!)
                store.cleanup()
                true
            }
            "verifyPin" -> background(result) {
                val r = lock.verifyPin(call.argument<String>("pin")!!)
                if (r["ok"] == true) store.cleanup()
                r
            }
            "lock" -> {
                VaultSession.lock()
                result.success(null)
            }
            "reset" -> background(result) {
                bio.disable()
                lock.reset()
                store.wipe()
                true
            }
            "bioAvailable" -> result.success(bio.available())
            "bioEnabled" -> result.success(bio.enabled())
            "bioEnable" -> bio.enable { ok, error -> result.success(mapOf("ok" to ok, "error" to error)) }
            "bioUnlock" -> bio.unlock { ok, error ->
                if (ok) background(result) { store.cleanup(); mapOf("ok" to true, "error" to null) }
                else result.success(mapOf("ok" to false, "error" to error))
            }
            "bioDisable" -> {
                bio.disable()
                result.success(null)
            }
            // Blocks screenshots and hides the app preview in Recents while
            // vault content is on screen.
            "setSecure" -> {
                setWindowFlag(WindowManager.LayoutParams.FLAG_SECURE, call.argument<Boolean>("secure") == true)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ---- vault content ---------------------------------------------------

    private val importCancels = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()

    private fun handleVault(store: VaultStore, call: MethodCall, result: MethodChannel.Result) {
        fun arg(key: String) = call.argument<String>(key)!!
        when (call.method) {
            "list" -> background(result) { store.list() }
            "usage" -> background(result) { store.usage() }
            "createFolder" -> background(result) { store.createFolder(arg("name")) }
            "renameFolder" -> background(result) { store.renameFolder(arg("id"), arg("name")); true }
            "deleteFolder" -> background(result) { store.deleteFolder(arg("id")); true }
            "moveItems" -> background(result) {
                store.moveItems(call.argument<List<String>>("ids")!!, call.argument<String>("folder")); true
            }
            "renameItem" -> background(result) { store.renameItem(arg("id"), arg("name")); true }
            "delete" -> background(result) { store.delete(call.argument<List<String>>("ids")!!); true }
            "read" -> background(result, mediaWorkers) { store.readBytes(arg("id")) }
            "thumbnail" -> background(result, mediaWorkers) {
                store.thumbnail(arg("id"), arg("mime"), call.argument<Int>("size") ?: 256) ?: NONE
            }
            "uri" -> background(result) { store.playbackUri(arg("id"), arg("mime")).toString() }
            "pickAndImport" -> {
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                }
                launch(intent, result) { code, data ->
                    if (code != Activity.RESULT_OK || data == null) return@launch result.success(null)
                    val uris = buildList {
                        data.clipData?.let { clip -> for (i in 0 until clip.itemCount) add(clip.getItemAt(i).uri) }
                        if (isEmpty()) data.data?.let { add(it) }
                    }
                    importAll(store, uris, call.argument<String>("folder"), arg("opId"), result)
                }
            }
            "importUris" -> importAll(
                store, call.argument<List<String>>("uris")!!.map(Uri::parse),
                call.argument<String>("folder"), arg("opId"), result,
            )
            "cancelImport" -> {
                importCancels += arg("opId")
                result.success(null)
            }
            "deleteSources" -> {
                // Originals picked through the document picker: delete where
                // the provider allows it. Library (MediaStore) items need
                // the system confirmation dialog instead.
                val uris = call.argument<List<String>>("uris").orEmpty()
                val (mediaUris, docUris) = uris.partition { it.startsWith("content://media/") }
                background(result, fileWorkers) {
                    var deleted = 0
                    for (u in docUris) {
                        val ok = runCatching { DocumentsContract.deleteDocument(contentResolver, Uri.parse(u)) }
                            .getOrDefault(false)
                        if (ok) deleted++
                    }
                    mapOf("deleted" to deleted, "needsConfirmation" to mediaUris)
                }
            }
            "export" -> {
                val ids = call.argument<List<String>>("ids")!!
                launch(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), result) { code, data ->
                    val tree = data?.data
                    if (code != Activity.RESULT_OK || tree == null) return@launch result.success(null)
                    background(result, fileWorkers) {
                        val parent = DocumentsContract.buildDocumentUriUsingTree(
                            tree, DocumentsContract.getTreeDocumentId(tree),
                        )
                        var exported = 0
                        var failed = 0
                        for (id in ids) {
                            val item = store.item(id) ?: continue
                            try {
                                val target = DocumentsContract.createDocument(
                                    contentResolver, parent, item.getString("mime"), item.getString("name"),
                                ) ?: throw FileNotFoundException()
                                store.export(id, target) {}
                                exported++
                            } catch (e: Exception) {
                                failed++
                            }
                        }
                        mapOf("exported" to exported, "failed" to failed)
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun importAll(store: VaultStore, uris: List<Uri>, folder: String?, opId: String, result: MethodChannel.Result) {
        background(result) {
            val imported = ArrayList<Map<String, Any?>>()
            val sources = ArrayList<String>()
            var failed = 0
            var lowStorage = false
            var cancelled = false
            for ((i, uri) in uris.withIndex()) {
                if (opId in importCancels) {
                    cancelled = true
                    break
                }
                try {
                    var last = 0L
                    imported += store.import(uri, folder, { done, total ->
                        val now = SystemClock.uptimeMillis()
                        if (now - last > 200) {
                            last = now
                            main.post {
                                vaultChannel.invokeMethod("progress", mapOf(
                                    "opId" to opId, "index" to i, "count" to uris.size,
                                    "bytes" to done, "total" to total,
                                ))
                            }
                        }
                    }, { opId in importCancels })
                    sources += uri.toString()
                } catch (e: LowStorageException) {
                    lowStorage = true
                    break
                } catch (e: VaultStore.ImportCancelled) {
                    cancelled = true
                    break
                } catch (e: Exception) {
                    failed++
                }
            }
            importCancels -= opId
            mapOf(
                "imported" to imported, "sources" to sources, "failed" to failed,
                "lowStorage" to lowStorage, "cancelled" to cancelled,
            )
        }
    }

    // ---- helpers ---------------------------------------------------------

    private fun background(
        result: MethodChannel.Result,
        executor: ExecutorService = worker,
        block: () -> Any,
    ) {
        executor.execute {
            try {
                val value = block().takeUnless { it === NONE }
                main.post { result.success(value) }
            } catch (e: IllegalArgumentException) {
                main.post { result.error("invalid", e.message, null) }
            } catch (e: VaultLockedException) {
                main.post { result.error("locked", "Vault is locked", null) }
            } catch (e: OperationCanceledException) {
                main.post { result.error("cancelled", "Cancelled", null) }
            } catch (e: SafFiles.Cancelled) {
                main.post { result.error("cancelled", "Cancelled", null) }
            } catch (e: SecurityException) {
                main.post { result.error("denied", "Access not granted", null) }
            } catch (e: Exception) {
                // Never include paths, names, PINs or key material.
                main.post { result.error("failure", e.javaClass.simpleName, null) }
            }
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        mediaWorkers.shutdown()
        fileWorkers.shutdown()
        super.onDestroy()
    }
}
