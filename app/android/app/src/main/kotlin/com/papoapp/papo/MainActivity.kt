package com.papoapp.papo

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "papo/call_service").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    try {
                        val intent = Intent(this, CallService::class.java).apply {
                            putExtra(CallService.EXTRA_MIC, call.argument<Boolean>("mic") ?: true)
                            putExtra(CallService.EXTRA_CAMERA, call.argument<Boolean>("camera") ?: false)
                            putExtra(CallService.EXTRA_SCREEN, call.argument<Boolean>("screen") ?: false)
                            putExtra(CallService.EXTRA_TEXT, call.argument<String>("text") ?: "Em chamada")
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent) else startService(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("start_failed", e.toString(), null)
                    }
                }
                "stop" -> {
                    stopService(Intent(this, CallService::class.java))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "papo/screen_audio").setMethodCallHandler { call, result ->
            when (call.method) {
                "supported" -> result.success(ScreenAudio.supported)
                "start" -> result.success(ScreenAudio.start())
                "stop" -> {
                    ScreenAudio.stop()
                    result.success(true)
                }
                "setMicMuted" -> result.success(ScreenAudio.setMicMuted(call.argument<Boolean>("muted") ?: false))
                else -> result.notImplemented()
            }
        }
        // Nome do aparelho para a lista "Aparelhos conectados" (ex.: "Samsung SM-A515F").
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "papo/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "model" -> {
                    val brand = Build.MANUFACTURER.orEmpty().replaceFirstChar { it.uppercase() }
                    val model = Build.MODEL.orEmpty()
                    result.success(if (brand.isEmpty() || model.startsWith(brand, ignoreCase = true)) model else "$brand $model")
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "papo/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "abi" -> result.success(Build.SUPPORTED_ABIS.firstOrNull() ?: "")
                "cacheDir" -> result.success(cacheDir.absolutePath)
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("no_path", "sem arquivo", null)
                    } else {
                        Thread {
                            try {
                                UpdateInstaller.install(applicationContext, File(path))
                                runOnUiThread { result.success(true) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("install_failed", e.toString(), null) }
                            }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
