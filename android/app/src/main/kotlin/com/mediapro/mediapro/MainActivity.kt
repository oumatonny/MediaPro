package com.mediapro.mediapro

import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

// FlutterFragmentActivity is required by local_auth (BiometricPrompt).
class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // Small platform-info channel: avoids adding a device-info plugin
        // just to read the Android API level.
        MethodChannel(messenger, "mediapro/platform").setMethodCallHandler { call, result ->
            when (call.method) {
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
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

    private fun background(result: MethodChannel.Result, block: () -> Any) {
        worker.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: IllegalArgumentException) {
                main.post { result.error("invalid", e.message, null) }
            } catch (e: Exception) {
                // No PIN or key material in the message.
                main.post { result.error("failure", e.javaClass.simpleName, null) }
            }
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}
