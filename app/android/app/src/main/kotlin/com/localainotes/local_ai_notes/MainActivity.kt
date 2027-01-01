package com.localainotes.local_ai_notes

import android.Manifest
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getTotalMemoryBytes" -> {
                        val manager =
                            getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                        val info = ActivityManager.MemoryInfo()
                        manager.getMemoryInfo(info)
                        result.success(info.totalMem)
                    }
                    "vibrateShort" -> {
                        vibrate(40)
                        result.success(null)
                    }
                    "playCompletionFeedback" -> {
                        playCompletionFeedback()
                        result.success(null)
                    }
                    "showCompletionNotification" -> {
                        val title = call.argument<String>("title") ?: "Local AI Notes"
                        val body = call.argument<String>("body") ?: ""
                        showCompletionNotification(title, body)
                        result.success(null)
                    }
                    "beginModelWork" -> {
                        val title = call.argument<String>("title") ?: "AI model working"
                        requestNotificationPermissionIfNeeded()
                        val intent =
                            Intent(this, ModelWorkService::class.java).apply {
                                putExtra(ModelWorkService.EXTRA_TITLE, title)
                            }
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                        } catch (e: Exception) {
                            Log.w(ModelWorkService.TAG, "beginModelWork failed", e)
                        }
                        result.success(null)
                    }
                    "endModelWork" -> {
                        try {
                            stopService(Intent(this, ModelWorkService::class.java))
                        } catch (e: Exception) {
                            Log.w(ModelWorkService.TAG, "endModelWork failed", e)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun vibrate(milliseconds: Long) {
        try {
            val vibrator: Vibrator? =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager)
                        .defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                }
            vibrator?.vibrate(
                VibrationEffect.createOneShot(
                    milliseconds,
                    VibrationEffect.DEFAULT_AMPLITUDE,
                )
            )
            Log.d(TAG, "vibrate ${milliseconds}ms")
        } catch (e: Exception) {
            Log.w(TAG, "vibrate failed", e)
        }
    }

    /**
     * Completion feedback honoring the ringer mode:
     * silent -> nothing, vibrate -> vibration only,
     * normal -> vibration + short notification "ting".
     */
    private fun playCompletionFeedback() {
        try {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            when (audio.ringerMode) {
                AudioManager.RINGER_MODE_SILENT -> {
                    Log.d(TAG, "completion feedback: silent mode, nothing")
                }
                AudioManager.RINGER_MODE_VIBRATE -> {
                    Log.d(TAG, "completion feedback: vibrate mode")
                    vibrate(120)
                }
                else -> {
                    Log.d(TAG, "completion feedback: normal mode, vibrate+ting")
                    vibrate(120)
                    val uri =
                        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                    val ringtone = RingtoneManager.getRingtone(applicationContext, uri)
                    ringtone?.audioAttributes =
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    ringtone?.play()
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "completion feedback failed", e)
        }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return
        }
        val granted =
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        if (!granted) {
            Log.d(TAG, "POST_NOTIFICATIONS not granted, requesting")
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                NOTIFICATION_PERMISSION_REQUEST,
            )
        }
    }

    private fun showCompletionNotification(title: String, body: String) {
        try {
            val manager =
                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel =
                    NotificationChannel(
                        CHANNEL_ID,
                        "Model results",
                        NotificationManager.IMPORTANCE_LOW,
                    )
                channel.description = "Speech and chat model results"
                manager.createNotificationChannel(channel)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                requestNotificationPermissionIfNeeded()
            }
            val launchIntent = Intent(this, MainActivity::class.java)
            launchIntent.setFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            val pendingIntent =
                PendingIntent.getActivity(
                    this,
                    4100,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            val icon =
                if (applicationInfo.icon != 0) applicationInfo.icon
                else android.R.drawable.ic_dialog_info
            val notification =
                Notification.Builder(this, CHANNEL_ID)
                    .setSmallIcon(icon)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(Notification.BigTextStyle().bigText(body))
                    .setAutoCancel(true)
                    .setContentIntent(pendingIntent)
                    .build()
            val id = (title.hashCode() and 0x7fffffff)
            manager.notify(id, notification)
            Log.d(TAG, "notification shown id=$id title=$title")
        } catch (e: Exception) {
            Log.w(TAG, "showCompletionNotification failed", e)
        }
    }

    private companion object {
        const val CHANNEL = "local_ai_notes/device"
        const val CHANNEL_ID = "model_completion"
        const val TAG = "AINotesFeedback"
        const val NOTIFICATION_PERMISSION_REQUEST = 4101
    }
}
