package com.beetracker.app

import android.util.Log
import io.flutter.plugin.common.MethodChannel

/**
 * Logger Plugin - Sends Android native logs to Flutter
 */
object LoggerPlugin {
    private const val TAG = "LoggerPlugin"
    private var channel: MethodChannel? = null

    // Log queue, used to cache logs when Flutter side is not ready
    private val logQueue = mutableListOf<Map<String, Any>>()
    private const val MAX_QUEUE_SIZE = 100

    fun setup(channel: MethodChannel) {
        Log.d(TAG, "========== LoggerPlugin setup START ==========")
        this.channel = channel
        Log.d(TAG, "Channel assigned: $channel")
        Log.d(TAG, "Queue size: ${logQueue.size}")

        try {
            // Send queued logs
            flushQueue()
            Log.d(TAG, "========== LoggerPlugin setup SUCCESS ==========")
        } catch (e: Exception) {
            Log.e(TAG, "========== LoggerPlugin setup FAILED ==========", e)
        }
    }

    /**
     * Send log to Flutter
     */
    fun log(level: String, tag: String, message: String) {
        // Print to Android logcat first to ensure it is at least visible
        Log.d(TAG, "[$level] [$tag] $message")

        val logData = mapOf(
            "platform" to "android",
            "level" to level,
            "tag" to tag,
            "message" to message,
            "timestamp" to System.currentTimeMillis()
        )

        if (channel != null) {
            try {
                Log.d(TAG, "Sending to Flutter: $logData")
                channel?.invokeMethod("onNativeLog", logData)
                Log.d(TAG, "Sent successfully")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to send log to Flutter: $e", e)
                // Add to queue on failure
                addToQueue(logData)
            }
        } else {
            Log.w(TAG, "Channel is null, adding to queue: $message")
            // Channel not ready, add to queue
            addToQueue(logData)
        }
    }

    private fun addToQueue(logData: Map<String, Any>) {
        synchronized(logQueue) {
            if (logQueue.size >= MAX_QUEUE_SIZE) {
                logQueue.removeAt(0) // Remove the oldest
            }
            logQueue.add(logData)
        }
    }

    private fun flushQueue() {
        synchronized(logQueue) {
            if (logQueue.isNotEmpty()) {
                Log.d(TAG, "Flushing ${logQueue.size} queued logs")
                logQueue.forEach { logData ->
                    try {
                        channel?.invokeMethod("onNativeLog", logData)
                    } catch (e: Exception) {
                        Log.e(TAG, "Failed to send queued log: $e")
                    }
                }
                logQueue.clear()
            }
        }
    }

    // Convenience methods
    fun debug(tag: String, message: String) = log("DEBUG", tag, message)
    fun info(tag: String, message: String) = log("INFO", tag, message)
    fun warning(tag: String, message: String) = log("WARNING", tag, message)
    fun error(tag: String, message: String) = log("ERROR", tag, message)
}
