package com.beetracker.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

class NotificationClickReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.d("NotificationClickReceiver", "Received notification click broadcast: ${intent.action}")

        val notificationId = intent.getIntExtra("notification_id", -1)
        val title = intent.getStringExtra("title") ?: ""

        Log.d("NotificationClickReceiver", "Notification ID: $notificationId")
        Log.d("NotificationClickReceiver", "Title: $title")

        try {
            // Create Intent to start MainActivity
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra("from_notification_click", true)
                putExtra("notification_id", notificationId)
                putExtra("notification_title", title)
                putExtra("click_timestamp", System.currentTimeMillis())
            }

            Log.d("NotificationClickReceiver", "Starting MainActivity: $launchIntent")
            context.startActivity(launchIntent)
            Log.d("NotificationClickReceiver", "✅ MainActivity started successfully")

        } catch (e: Exception) {
            Log.e("NotificationClickReceiver", "❌ Failed to start MainActivity: $e")
        }
    }
}