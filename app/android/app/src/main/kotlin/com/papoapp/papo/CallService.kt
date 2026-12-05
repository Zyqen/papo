package com.papoapp.papo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log

/**
 * Serviço em primeiro plano enquanto há uma chamada.
 * Mantém microfone/câmera funcionando com o app em segundo plano e é exigido
 * pelo Android 10+ para capturar a tela (tipo mediaProjection).
 */
class CallService : Service() {
    companion object {
        const val CHANNEL_ID = "papo_call"
        const val NOTIFICATION_ID = 4471
        const val EXTRA_MIC = "mic"
        const val EXTRA_CAMERA = "camera"
        const val EXTRA_SCREEN = "screen"
        const val EXTRA_TEXT = "text"
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val mic = intent?.getBooleanExtra(EXTRA_MIC, true) ?: true
        val camera = intent?.getBooleanExtra(EXTRA_CAMERA, false) ?: false
        val screen = intent?.getBooleanExtra(EXTRA_SCREEN, false) ?: false
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: "Em chamada"

        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL_ID, "Chamadas", NotificationManager.IMPORTANCE_LOW)
            channel.description = "Aparece enquanto você está em uma chamada"
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
        }

        val open = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        }
        val pending = PendingIntent.getActivity(
            this, 0, open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        val notification = builder
            .setContentTitle("Papo")
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_stat_papo)
            .setOngoing(true)
            .setContentIntent(pending)
            .setCategory(Notification.CATEGORY_CALL)
            .build()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                var types = 0
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    if (mic) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                    if (camera) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                }
                if (screen) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                if (types == 0) types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MANIFEST
                startForeground(NOTIFICATION_ID, notification, types)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            // Ex.: permissão negada. A chamada continua, só não fica ativa em segundo plano.
            Log.w("PapoCallService", "startForeground falhou: $e")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // App fechado pelo usuário: encerra o serviço junto.
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }
}
