package tarc.edu.my.tarumt_portal_1

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val FILE_CHANNEL = "tarc.edu.my.tarumt_portal_1/file_utils"
    private val NETWORK_CHANNEL = "tarc.edu.my.tarumt_portal_1/network_guard"
    private val NOTIF_CHANNEL = "tarc.edu.my.tarumt_portal_1/replacement_notifications"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. File Utilities Channel (Downloads & Viewing)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FILE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> {
                    val fileName = call.argument<String>("fileName") ?: "download.pdf"
                    val bytes = call.argument<ByteArray>("bytes")
                    val mimeType = call.argument<String>("mimeType") ?: "application/pdf"

                    if (bytes == null) {
                        result.error("INVALID_ARGS", "Bytes cannot be null", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val savedPath = saveFileToPublicDownloads(fileName, bytes, mimeType)
                        result.success(savedPath)
                    } catch (e: Exception) {
                        result.error("SAVE_FAILED", e.message, null)
                    }
                }
                "openFile" -> {
                    val filePath = call.argument<String>("filePath")
                    val mimeType = call.argument<String>("mimeType") ?: "application/pdf"

                    if (filePath == null) {
                        result.error("INVALID_ARGS", "FilePath cannot be null", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val file = File(filePath)
                        if (!file.exists() || file.length() == 0L) {
                            result.error("FILE_NOT_FOUND", "File does not exist or is empty", null)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.fileprovider",
                            file
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, mimeType)
                            clipData = android.content.ClipData.newRawUri("", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }

                        val resInfoList = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            packageManager.queryIntentActivities(
                                intent,
                                android.content.pm.PackageManager.ResolveInfoFlags.of(
                                    android.content.pm.PackageManager.MATCH_DEFAULT_ONLY.toLong()
                                )
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.queryIntentActivities(
                                intent,
                                android.content.pm.PackageManager.MATCH_DEFAULT_ONLY
                            )
                        }
                        for (resolveInfo in resInfoList) {
                            val packageName = resolveInfo.activityInfo.packageName
                            grantUriPermission(packageName, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }

                        val chooser = Intent.createChooser(intent, "Open with").apply {
                            clipData = android.content.ClipData.newRawUri("", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // 2. Network Guard Channel (Wi-Fi Transport Inspector for Attendance)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkWifiStatus" -> {
                    try {
                        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                        if (cm == null) {
                            result.success(
                                mapOf(
                                    "isWifi" to false,
                                    "isCellular" to false,
                                    "isConnected" to false,
                                    "transport" to "NONE"
                                )
                            )
                            return@setMethodCallHandler
                        }

                        val activeNetwork = cm.activeNetwork
                        val caps = cm.getNetworkCapabilities(activeNetwork)
                        val isWifi = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                        val isCellular = caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true
                        val isConnected = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true

                        val transport = when {
                            isWifi -> "WIFI"
                            isCellular -> "CELLULAR"
                            else -> "NONE"
                        }

                        result.success(
                            mapOf(
                                "isWifi" to isWifi,
                                "isCellular" to isCellular,
                                "isConnected" to (isConnected && (isWifi || isCellular)),
                                "transport" to transport
                            )
                        )
                    } catch (e: Exception) {
                        result.error("NET_CHECK_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // 3. Replacement Class Notification Channel (Lock Screen & Pop-up Reminders)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIF_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS
                        ) == PackageManager.PERMISSION_GRANTED
                        if (!granted) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2001)
                        }
                        result.success(granted)
                    } else {
                        result.success(true)
                    }
                }
                "showReplacementNotification" -> {
                    try {
                        ReplacementAlarmReceiver.createNotificationChannel(applicationContext)

                        val notifId = call.argument<Int>("id") ?: 1001
                        val title = call.argument<String>("title") ?: "📅 Replacement Class Tomorrow"
                        val body = call.argument<String>("body") ?: "You have a replacement class scheduled tomorrow."
                        val courseCode = call.argument<String>("courseCode") ?: ""
                        val classType = call.argument<String>("classType") ?: ""
                        val date = call.argument<String>("date") ?: ""
                        val time = call.argument<String>("time") ?: ""
                        val venue = call.argument<String>("venue") ?: ""

                        val intent = Intent(applicationContext, ReplacementAlarmReceiver::class.java).apply {
                            action = "tarc.edu.my.tarumt_portal_1.REPLACEMENT_CLASS_ALARM"
                            putExtra("notif_id", notifId)
                            putExtra("title", title)
                            putExtra("body", body)
                            putExtra("course_code", courseCode)
                            putExtra("class_type", classType)
                            putExtra("date", date)
                            putExtra("time", time)
                            putExtra("venue", venue)
                        }

                        sendBroadcast(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("NOTIF_ERROR", e.message, null)
                    }
                }
                "scheduleReplacementNotification" -> {
                    try {
                        ReplacementAlarmReceiver.createNotificationChannel(applicationContext)

                        val notifId = call.argument<Int>("id") ?: 1001
                        val triggerAtMillis = call.argument<Long>("triggerAtMillis") ?: 0L
                        val title = call.argument<String>("title") ?: "📅 Replacement Class Tomorrow"
                        val body = call.argument<String>("body") ?: "You have a replacement class scheduled tomorrow."
                        val courseCode = call.argument<String>("courseCode") ?: ""
                        val classType = call.argument<String>("classType") ?: ""
                        val date = call.argument<String>("date") ?: ""
                        val time = call.argument<String>("time") ?: ""
                        val venue = call.argument<String>("venue") ?: ""

                        val intent = Intent(applicationContext, ReplacementAlarmReceiver::class.java).apply {
                            action = "tarc.edu.my.tarumt_portal_1.REPLACEMENT_CLASS_ALARM"
                            putExtra("notif_id", notifId)
                            putExtra("title", title)
                            putExtra("body", body)
                            putExtra("course_code", courseCode)
                            putExtra("class_type", classType)
                            putExtra("date", date)
                            putExtra("time", time)
                            putExtra("venue", venue)
                        }

                        val pendingIntent = PendingIntent.getBroadcast(
                            applicationContext,
                            notifId,
                            intent,
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE else PendingIntent.FLAG_UPDATE_CURRENT
                        )

                        val alarmManager = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                        val now = System.currentTimeMillis()

                        if (triggerAtMillis <= now + 60000L) {
                            // If trigger time is within 1 minute or in the past, fire immediately
                            sendBroadcast(intent)
                        } else if (alarmManager != null) {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent)
                            } else {
                                alarmManager.setExact(AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent)
                            }
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ALARM_ERROR", e.message, null)
                    }
                }
                "showDeviceNotification" -> {
                    try {
                        val notifId = call.argument<Int>("id") ?: (System.currentTimeMillis() % 100000).toInt()
                        val channelId = call.argument<String>("channelId") ?: "tarumt_general_alerts"
                        val channelName = call.argument<String>("channelName") ?: "TARUMT Alerts"
                        val channelDescription = call.argument<String>("channelDescription") ?: "TARUMT Updates & Notifications"
                        val title = call.argument<String>("title") ?: "TARUMT Notification"
                        val body = call.argument<String>("body") ?: ""
                        val bigText = call.argument<String>("bigText") ?: body
                        val category = call.argument<String>("category") ?: "message"

                        createNotificationChannel(applicationContext, channelId, channelName, channelDescription)

                        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                        } ?: Intent(applicationContext, MainActivity::class.java).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                        }

                        val pendingIntent = PendingIntent.getActivity(
                            applicationContext,
                            notifId,
                            launchIntent,
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE else PendingIntent.FLAG_UPDATE_CURRENT
                        )

                        val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                        val iconRes = resources.getIdentifier("ic_launcher", "mipmap", packageName).takeIf { it != 0 }
                            ?: android.R.drawable.ic_dialog_info

                        val builder = NotificationCompat.Builder(applicationContext, channelId)
                            .setSmallIcon(iconRes)
                            .setContentTitle(title)
                            .setContentText(body)
                            .setStyle(NotificationCompat.BigTextStyle().bigText(bigText))
                            .setPriority(NotificationCompat.PRIORITY_MAX)
                            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                            .setCategory(if (category == "reminder") NotificationCompat.CATEGORY_REMINDER else NotificationCompat.CATEGORY_MESSAGE)
                            .setDefaults(NotificationCompat.DEFAULT_ALL)
                            .setSound(soundUri)
                            .setVibrate(longArrayOf(0, 400, 200, 400))
                            .setAutoCancel(true)
                            .setFullScreenIntent(pendingIntent, false)
                            .setContentIntent(pendingIntent)

                        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        notificationManager.notify(notifId, builder.build())
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("NOTIF_ERROR", e.message, null)
                    }
                }
                "saveSession" -> {
                    try {
                        val userJson = call.argument<String>("user_json") ?: ""
                        val expiresAt = (call.argument<Any>("expires_at") as? Number)?.toLong() ?: 0L
                        val prefs = getSharedPreferences("tarumt_session", Context.MODE_PRIVATE)
                        prefs.edit()
                            .putString("user_json", userJson)
                            .putLong("expires_at", expiresAt)
                            .commit()
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SESSION_SAVE_ERROR", e.message, null)
                    }
                }
                "loadSession" -> {
                    try {
                        val prefs = getSharedPreferences("tarumt_session", Context.MODE_PRIVATE)
                        val userJson = prefs.getString("user_json", null)
                        val expiresAt = prefs.getLong("expires_at", 0L)
                        val now = System.currentTimeMillis()
                        if (userJson != null && (expiresAt == 0L || expiresAt > now)) {
                            result.success(mapOf("user_json" to userJson, "expires_at" to expiresAt))
                        } else {
                            if (userJson != null && expiresAt > 0L && expiresAt <= now) {
                                prefs.edit().clear().commit()
                            }
                            result.success(null)
                        }
                    } catch (e: Exception) {
                        result.error("SESSION_LOAD_ERROR", e.message, null)
                    }
                }
                "clearSession" -> {
                    try {
                        val prefs = getSharedPreferences("tarumt_session", Context.MODE_PRIVATE)
                        prefs.edit().clear().commit()
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SESSION_CLEAR_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun createNotificationChannel(
        context: Context,
        channelId: String,
        channelName: String,
        channelDescription: String
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val existing = notificationManager.getNotificationChannel(channelId)
            if (existing != null && existing.importance < NotificationManager.IMPORTANCE_HIGH) {
                notificationManager.deleteNotificationChannel(channelId)
            }

            val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val audioAttributes = AudioAttributes.Builder()
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .build()

            val channel = NotificationChannel(
                channelId,
                channelName,
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = channelDescription
                enableLights(true)
                lightColor = Color.BLUE
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 400, 200, 400)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(soundUri, audioAttributes)
                setShowBadge(true)
            }

            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun saveFileToPublicDownloads(fileName: String, bytes: ByteArray, mimeType: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val contentValues = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, contentValues)
                if (uri != null) {
                    contentResolver.openOutputStream(uri)?.use { outputStream ->
                        outputStream.write(bytes)
                    }
                    contentValues.clear()
                    contentValues.put(MediaStore.MediaColumns.IS_PENDING, 0)
                    contentResolver.update(uri, contentValues, null, null)
                    return "Downloads/$fileName"
                }
            } catch (e: Exception) {
                // Fall through to direct file write if MediaStore insert fails
            }
        }

        val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        if (!downloadsDir.exists()) downloadsDir.mkdirs()
        val file = File(downloadsDir, fileName)
        FileOutputStream(file).use { it.write(bytes) }

        try {
            val intent = Intent(Intent.ACTION_MEDIA_SCANNER_SCAN_FILE)
            intent.data = Uri.fromFile(file)
            sendBroadcast(intent)
        } catch (_: Exception) {}

        return file.absolutePath
    }
}
