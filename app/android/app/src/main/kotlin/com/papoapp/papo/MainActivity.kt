package com.papoapp.papo

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
    }
}
