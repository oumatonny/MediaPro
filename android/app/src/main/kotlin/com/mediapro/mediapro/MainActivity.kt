package com.mediapro.mediapro

import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Marker for "no result" from a background block (Flutter receives null). */
private val NONE = Any()

// FlutterFragmentActivity is required by local_auth (BiometricPrompt).
class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()

    // Media queries and thumbnail decoding; separate from the PIN worker so
    // a slow PBKDF2 run never stalls the library (and vice versa).
    private val mediaWorkers = Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // Small platform-info channel: avoids adding a device-info plugin
        // just to read the Android API level.
        MethodChannel(messenger, "mediapro/platform").setMethodCallHandler { call, result ->
            when (call.method) {
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                // Stops the screen from sleeping during video playback.
                "keepScreenOn" -> {
                    if (call.argument<Boolean>("on") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        val media = MediaStoreBridge(applicationContext)
        MethodChannel(messenger, "mediapro/media").setMethodCallHandler { call, result ->
            when (call.method) {
                "query" -> background(result, mediaWorkers) {
                    media.query(call.argument<String>("kind")!!)
                }
                "thumbnail" -> background(result, mediaWorkers) {
                    media.thumbnail(
                        call.argument<String>("uri")!!,
                        call.argument<String>("kind")!!,
                        call.argument<Int>("size") ?: 256,
                    ) ?: NONE
                }
                "image" -> background(result, mediaWorkers) {
                    media.image(
                        call.argument<String>("uri")!!,
                        call.argument<Int>("maxSide") ?: 2560,
                    ) ?: NONE
                }
                else -> result.notImplemented()
            }
        }

        val lock = VaultLock(applicationContext)
        MethodChannel(messenger, "mediapro/vault_lock").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPin" -> result.success(lock.hasPin())
                "lockoutRemainingMs" -> result.success(lock.lockoutRemainingMs())
                // PIN hashing is deliberately slow; keep it off the UI thread.
                "setPin" -> background(result) {
                    lock.setPin(call.argument<String>("pin")!!); true
                }
                "verifyPin" -> background(result) {
                    lock.verifyPin(call.argument<String>("pin")!!)
                }
                "reset" -> background(result) { lock.reset(); true }
                // Blocks screenshots and hides the app preview in Recents
                // while vault content is on screen.
                "setSecure" -> {
                    if (call.argument<Boolean>("secure") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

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
            } catch (e: SecurityException) {
                main.post { result.error("denied", "Media access not granted", null) }
            } catch (e: Exception) {
                // No PIN or key material in the message.
                main.post { result.error("failure", e.javaClass.simpleName, null) }
            }
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        mediaWorkers.shutdown()
        super.onDestroy()
    }
}
