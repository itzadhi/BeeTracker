package com.beetracker.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

class NotificationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.d("NotificationReceiver", "Received broadcast: ${intent.action}")

        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_PACKAGE_REPLACED -> {
                Log.d("NotificationReceiver", "System booted or app updated, need to reschedule notifications")
                // Here we could send a broadcast to the Flutter app to let it reschedule notifications
                // But since the Flutter app might not be started yet, we record the log first
                rescheduleNotifications(context)
            }
            else -> {
                // Handle scheduled notifications
                val title = intent.getStringExtra("title") ?: "Expense Reminder"
                val body = intent.getStringExtra("body") ?: "Don't forget to record today's income and expenses 💰"
                val notificationId = intent.getIntExtra("notificationId", 1001)
                showNotification(context, title, body, notificationId)
            }
        }
    }

    private fun rescheduleNotifications(context: Context) {
        // Send an implicit Intent to start MainActivity and notify that notifications need to be rescheduled
        try {
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            launchIntent?.let {
                it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                it.putExtra("reschedule_notifications", true)
                context.startActivity(it)
                Log.d("NotificationReceiver", "Started app to reschedule notifications")
            }
        } catch (e: Exception) {
            Log.e("NotificationReceiver", "Failed to start app to reschedule notifications: $e")
        }
    }

    private fun showNotification(context: Context, title: String, body: String, notificationId: Int) {
        Log.d("NotificationReceiver", "Starting to show notification: ID=$notificationId")
        Log.d("NotificationReceiver", "Title: $title")
        Log.d("NotificationReceiver", "Content: $body")

        try {
            val channelId = "accounting_reminder"
            val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            // Create notification channel (Android 8.0+)
            // Channels are normally created by the Flutter side in-app language; this is a fallback only when missing.
            // Do not recreate unconditionally: createNotificationChannel overrides the channel name with this
            // text, causing English users to see Chinese names in system settings (#576).
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                notificationManager.getNotificationChannel(channelId) == null) {
                val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                val audioAttributes = AudioAttributes.Builder()
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .build()

                val channel = NotificationChannel(
                    channelId,
                    context.getString(R.string.notification_channel_reminder),
                    NotificationManager.IMPORTANCE_MAX // Use maximum importance to show banner
                ).apply {
                    description = context.getString(R.string.notification_channel_reminder_description)
                    enableVibration(true)
                    enableLights(true)
                    setBypassDnd(true) // Allow showing in Do Not Disturb mode
                    setSound(soundUri, audioAttributes)
                    vibrationPattern = longArrayOf(0, 500, 250, 500, 250, 500)
                    lightColor = android.graphics.Color.BLUE
                    lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
                }
                notificationManager.createNotificationChannel(channel)
                Log.d("NotificationReceiver", "Notification channel created - with sound and vibration")
            }

            // Check notification permissions
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                if (!notificationManager.areNotificationsEnabled()) {
                    Log.w("NotificationReceiver", "⚠️ Notification permission not enabled")
                    return
                }
            }

            // Create PendingIntent for notification click - try multiple methods
            Log.d("NotificationReceiver", "Starting to create PendingIntent")

            // Directly use MainActivity to handle notification clicks
            val clickIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra("from_notification", true)
                putExtra("from_notification_click", true)
                putExtra("notification_id", notificationId)
                putExtra("title", title)
                putExtra("timestamp", System.currentTimeMillis())
                putExtra("click_timestamp", System.currentTimeMillis())
            }

            Log.d("NotificationReceiver", "Click Intent: $clickIntent")
            Log.d("NotificationReceiver", "Click Intent flags: ${clickIntent.flags}")

            val pendingIntent = PendingIntent.getActivity(
                context,
                notificationId, // Use notification ID as requestCode
                clickIntent,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
            )

            Log.d("NotificationReceiver", "PendingIntent creation completed: $pendingIntent")

            // Create notification - simplified configuration, focusing on ensuring click functionality
            val notificationBuilder = NotificationCompat.Builder(context, channelId)
                .setContentTitle(title)
                .setContentText(body)
                .setSmallIcon(android.R.drawable.ic_dialog_info)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setAutoCancel(true) // Automatically cancel after click
                .setDefaults(NotificationCompat.DEFAULT_ALL)
                .setWhen(System.currentTimeMillis())
                .setShowWhen(true)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(pendingIntent) // Key: set click Intent

            // Verify if click Intent is correctly set
            if (pendingIntent != null) {
                Log.d("NotificationReceiver", "✅ Notification click Intent set: $pendingIntent")
            } else {
                Log.e("NotificationReceiver", "❌ PendingIntent is null, notification cannot be clicked")
            }

            val notification = notificationBuilder.build()

            // Show notification
            notificationManager.notify(notificationId, notification)
            Log.d("NotificationReceiver", "✅ Notification sent: ID=$notificationId")
        } catch (e: Exception) {
            Log.e("NotificationReceiver", "❌ Failed to show notification: $e")
        }
    }
}