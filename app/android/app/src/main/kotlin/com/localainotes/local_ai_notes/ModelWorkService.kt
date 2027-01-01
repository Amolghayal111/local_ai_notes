package com.localainotes.local_ai_notes

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log

/**
 * Foreground service that keeps long model work (downloads, transcription,
 * chat generation) running while the user is away from the app, so the
 * completion notification can still be posted when work finishes.
 * Started/stopped from Dart via the `local_ai_notes/device` channel.
 */
class ModelWorkService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "AI model working"
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel =
                NotificationChannel(
                    WORK_CHANNEL_ID,
                    "Model working",
                    NotificationManager.IMPORTANCE_LOW,
                )
            channel.description = "Shown while a speech/chat model works"
            manager.createNotificationChannel(channel)
        }
        val launchIntent =
            Intent(this, MainActivity::class.java).apply {
                setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
        val pendingIntent =
            PendingIntent.getActivity(
                this,
                4102,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        val icon =
            if (applicationInfo.icon != 0) applicationInfo.icon
            else android.R.drawable.ic_dialog_info
        val notification =
            Notification.Builder(this, WORK_CHANNEL_ID)
                .setSmallIcon(icon)
                .setContentTitle(title)
                .setContentText("Running on this device — you can leave the app.")
                .setOngoing(true)
                .setContentIntent(pendingIntent)
                .build()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            Log.d(TAG, "model work service started: $title")
        } catch (e: Exception) {
            Log.w(TAG, "startForeground failed", e)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    companion object {
        const val TAG = "AINotesFeedback"
        const val WORK_CHANNEL_ID = "model_work"
        const val NOTIFICATION_ID = 4102
        const val EXTRA_TITLE = "title"
    }
}
