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
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val pending = pendingPermissionResult
        pendingPermissionResult = null
        if (pending != null) {
            val granted =
                grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
            pending.success(granted)
        }
    }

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
                    "getPermissionStatuses" -> result.success(permissionStatuses())
                    "requestPermission" -> {
                        val name = call.argument<String>("name") ?: ""
                        requestPermission(name, result)
                    }
                    "openAppSettings" -> {
                        try {
                            val intent =
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.fromParts("package", packageName, null),
                                )
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                        } catch (e: Exception) {
                            Log.w(TAG, "openAppSettings failed", e)
                        }
                        result.success(null)
                    }
                    "getAbi" -> result.success(Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a")
                    "installApk" -> {
                        val path = call.argument<String>("path") ?: ""
                        result.success(installApk(path))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun permissionStatuses(): Map<String, Boolean> {
        fun granted(permission: String): Boolean =
            try {
                checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
            } catch (e: Exception) {
                Log.w(TAG, "permission check failed: $permission", e)
                false
            }
        fun safe(block: () -> Boolean): Boolean =
            try {
                block()
            } catch (e: Exception) {
                Log.w(TAG, "permission status check failed", e)
                false
            }
        val notifications =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                granted(Manifest.permission.POST_NOTIFICATIONS)
            } else {
                true
            }
        val installApps =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                safe { packageManager.canRequestPackageInstalls() }
            } else {
                true
            }
        return mapOf(
            "microphone" to granted(Manifest.permission.RECORD_AUDIO),
            "notifications" to notifications,
            "installApps" to installApps,
            "vibrate" to granted(Manifest.permission.VIBRATE),
            "internet" to granted(Manifest.permission.INTERNET),
        )
    }

    private fun requestPermission(name: String, result: MethodChannel.Result) {
        val permission =
            when (name) {
                "microphone" -> Manifest.permission.RECORD_AUDIO
                "notifications" ->
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        Manifest.permission.POST_NOTIFICATIONS
                    } else {
                        result.success(true)
                        return
                    }
                else -> {
                    // Normal/install permissions are not runtime-requestable;
                    // report current status (UI routes installApps to settings).
                    result.success(permissionStatuses()[name] ?: false)
                    return
                }
            }
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        pendingPermissionResult?.error("busy", "Permission request in progress", null)
        pendingPermissionResult = result
        requestPermissions(arrayOf(permission), PERMISSION_REQUEST)
    }

    private fun installApk(path: String): Boolean {
        return try {
            val canInstall =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    try {
                        packageManager.canRequestPackageInstalls()
                    } catch (e: Exception) {
                        Log.w(TAG, "canRequestPackageInstalls failed", e)
                        false
                    }
                } else {
                    true
                }
            if (!canInstall) {
                val intent =
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.fromParts("package", packageName, null),
                    )
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                Log.d(TAG, "installApk: needs install permission, opened settings")
                return false
            }
            val file = File(path)
            if (!file.exists()) {
                Log.w(TAG, "installApk: file missing")
                return false
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.provider", file)
            val intent = Intent(Intent.ACTION_VIEW)
            intent.setDataAndType(uri, "application/vnd.android.package-archive")
            intent.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
            startActivity(intent)
            Log.d(TAG, "installApk: installer opened")
            true
        } catch (e: Exception) {
            Log.w(TAG, "installApk failed", e)
            false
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
        const val PERMISSION_REQUEST = 4103
    }
}
