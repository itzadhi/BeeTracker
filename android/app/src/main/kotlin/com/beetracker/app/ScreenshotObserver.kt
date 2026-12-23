package com.beetracker.app

import android.content.Context
import android.content.SharedPreferences
import android.database.ContentObserver
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log

/**
 * Screenshot observer
 * Listens to MediaStore Screenshots directory changes, detects new screenshots
 */
class ScreenshotObserver(
    private val context: Context,
    private val onScreenshotDetected: (String) -> Unit
) : ContentObserver(Handler(Looper.getMainLooper())) {

    companion object {
        private const val TAG = "ScreenshotObserver"

        // Screenshot keywords
        private val SCREENSHOT_KEYWORDS = listOf(
            "screenshot",
            "截屏",
            "截图",
            "screen_shot",
            "screen shot"
        )

        // Only process screenshots within the last 30 seconds (to prevent processing historical images)
        private const val MAX_SCREENSHOT_AGE_SECONDS = 30L

        // SharedPreferences related
        private const val PREFS_NAME = "screenshot_monitor_prefs"
        private const val KEY_PROCESSED_PATHS = "processed_paths"
        private const val MAX_STORED_PATHS = 200 // Store at most 200 records
    }

    private val prefs: SharedPreferences = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private var lastCheckTime = System.currentTimeMillis()
    private val processedPaths = mutableSetOf<String>()

    // Debounce: record recent processing time
    private var lastProcessTime = 0L
    private val minProcessInterval = 500L // Minimum processing interval 500ms

    init {
        // Load processed paths from SharedPreferences
        loadProcessedPaths()
        LoggerPlugin.info(TAG, "ScreenshotObserver initialized, loaded ${processedPaths.size} historical records")
    }

    override fun onChange(selfChange: Boolean, uri: Uri?) {
        super.onChange(selfChange, uri)

        val startTime = System.currentTimeMillis()
        try {
            // Debounce: avoid duplicate triggers in a short time
            if (startTime - lastProcessTime < minProcessInterval) {
                val interval = startTime - lastProcessTime
                Log.d(TAG, "⏭️ Debounce skipped: only ${interval}ms since last process")
                LoggerPlugin.debug(TAG, "Debounce skipped: only ${interval}ms since last process")
                return
            }
            lastProcessTime = startTime

            Log.d(TAG, "⏱️ [Performance] onChange triggered: uri=$uri, time=${startTime}")
            LoggerPlugin.info(TAG, "ContentObserver detected media library change: uri=$uri")

            // Directly process changed URI to avoid querying all images
            if (uri != null) {
                checkImageUri(uri)
            } else {
                // Fallback: if no URI, use old query method
                checkForNewScreenshot()
            }

            val elapsed = System.currentTimeMillis() - startTime
            Log.d(TAG, "⏱️ [Performance] onChange processing completed, elapsed=${elapsed}ms")
            LoggerPlugin.debug(TAG, "ContentObserver processing completed, elapsed=${elapsed}ms")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to process media library change", e)
            LoggerPlugin.error(TAG, "Failed to process media library change: ${e.message}")
        }
    }

    /**
     * Directly check images of a specific URI (new optimized method)
     */
    private fun checkImageUri(uri: Uri) {
        val queryStartTime = System.currentTimeMillis()
        try {
            val projection = arrayOf(
                MediaStore.Images.Media._ID,
                MediaStore.Images.Media.DATA,
                MediaStore.Images.Media.DATE_ADDED,
                MediaStore.Images.Media.DISPLAY_NAME
            )

            Log.d(TAG, "⏱️ [Performance] Starting to query single URI: $uri")
            val cursor: Cursor? = context.contentResolver.query(
                uri,
                projection,
                null,
                null,
                null
            )
            val queryElapsed = System.currentTimeMillis() - queryStartTime
            Log.d(TAG, "⏱️ [Performance] URI query completed, elapsed=${queryElapsed}ms")

            val processStartTime = System.currentTimeMillis()
            cursor?.use {
                if (it.moveToFirst()) {
                    val dataIndex = it.getColumnIndex(MediaStore.Images.Media.DATA)
                    val nameIndex = it.getColumnIndex(MediaStore.Images.Media.DISPLAY_NAME)
                    val dateIndex = it.getColumnIndex(MediaStore.Images.Media.DATE_ADDED)

                    if (dataIndex >= 0 && nameIndex >= 0 && dateIndex >= 0) {
                        val imagePath = it.getString(dataIndex) ?: return
                        val imageName = it.getString(nameIndex) ?: ""
                        val dateAdded = it.getLong(dateIndex)

                        // Check image age (to prevent processing historical images)
                        val currentTimeSeconds = System.currentTimeMillis() / 1000
                        val imageAge = currentTimeSeconds - dateAdded
                        if (imageAge > MAX_SCREENSHOT_AGE_SECONDS) {
                            Log.d(TAG, "⏭️ Skipping old image: $imageName (age=${imageAge}s)")
                            LoggerPlugin.debug(TAG, "Skipping old image: $imageName (age=${imageAge}s, exceeding ${MAX_SCREENSHOT_AGE_SECONDS}s threshold)")
                            return
                        }

                        // Check if it's a screenshot
                        if (isScreenshot(imagePath, imageName) && !processedPaths.contains(imagePath)) {
                            Log.d(TAG, "✅ New screenshot detected: $imagePath")
                            Log.d(TAG, "File name: $imageName, age=${imageAge}s")
                            LoggerPlugin.info(TAG, "New screenshot detected: $imageName")

                            processedPaths.add(imagePath)
                            saveProcessedPaths() // Persistence save

                            val callbackStartTime = System.currentTimeMillis()
                            onScreenshotDetected(imagePath)
                            val callbackElapsed = System.currentTimeMillis() - callbackStartTime
                            Log.d(TAG, "⏱️ [Performance] Callback execution completed, elapsed=${callbackElapsed}ms")
                            LoggerPlugin.debug(TAG, "Screenshot callback execution completed, elapsed=${callbackElapsed}ms")

                            // Limit cache size
                            if (processedPaths.size > MAX_STORED_PATHS) {
                                val toRemove = processedPaths.take(50)
                                processedPaths.removeAll(toRemove.toSet())
                                saveProcessedPaths() // Save trimmed list
                                LoggerPlugin.info(TAG, "Processed paths cache trimmed, current count: ${processedPaths.size}")
                            }
                        }
                    }
                }
                val processElapsed = System.currentTimeMillis() - processStartTime
                Log.d(TAG, "⏱️ [Performance] Processing completed, elapsed=${processElapsed}ms")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to check URI: $uri", e)
        }
    }

    /**
     * Check if there are new screenshots (fallback method)
     */
    private fun checkForNewScreenshot() {
        val currentTime = System.currentTimeMillis()
        val queryStartTime = System.currentTimeMillis()

        try {
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }

            val projection = arrayOf(
                MediaStore.Images.Media._ID,
                MediaStore.Images.Media.DATA,
                MediaStore.Images.Media.DATE_ADDED,
                MediaStore.Images.Media.DISPLAY_NAME
            )

            // Query recently added images, but filter out old images via time check
            val currentTimeSeconds = System.currentTimeMillis() / 1000
            val selection = "${MediaStore.Images.Media.DATE_ADDED} > ?"
            val selectionArgs = arrayOf((currentTimeSeconds - MAX_SCREENSHOT_AGE_SECONDS).toString())
            val sortOrder = "${MediaStore.Images.Media.DATE_ADDED} DESC"

            Log.d(TAG, "⏱️ [Performance] Starting MediaStore query (fallback)")
            val cursor: Cursor? = context.contentResolver.query(
                uri,
                projection,
                selection,
                selectionArgs,
                sortOrder
            )
            val queryElapsed = System.currentTimeMillis() - queryStartTime
            Log.d(TAG, "⏱️ [Performance] MediaStore query completed, elapsed=${queryElapsed}ms")

            val processStartTime = System.currentTimeMillis()
            cursor?.use {
                var foundCount = 0
                while (it.moveToNext()) {
                    foundCount++
                    val dataIndex = it.getColumnIndex(MediaStore.Images.Media.DATA)
                    val nameIndex = it.getColumnIndex(MediaStore.Images.Media.DISPLAY_NAME)
                    val dateIndex = it.getColumnIndex(MediaStore.Images.Media.DATE_ADDED)

                    if (dataIndex >= 0 && nameIndex >= 0 && dateIndex >= 0) {
                        val imagePath = it.getString(dataIndex) ?: continue
                        val imageName = it.getString(nameIndex) ?: ""
                        val dateAdded = it.getLong(dateIndex)

                        // Check image age (to prevent processing historical images)
                        val imageAge = currentTimeSeconds - dateAdded
                        if (imageAge > MAX_SCREENSHOT_AGE_SECONDS) {
                            Log.d(TAG, "⏭️ Skipping old image (fallback): $imageName (age=${imageAge}s)")
                            LoggerPlugin.debug(TAG, "Skipping old image (fallback): $imageName (age=${imageAge}s, exceeding ${MAX_SCREENSHOT_AGE_SECONDS}s threshold)")
                            continue
                        }

                        // Check if it's a screenshot
                        if (isScreenshot(imagePath, imageName) && !processedPaths.contains(imagePath)) {
                            Log.d(TAG, "✅ New screenshot detected: $imagePath")
                            Log.d(TAG, "File name: $imageName, age=${imageAge}s")
                            LoggerPlugin.info(TAG, "New screenshot detected (fallback): $imageName")

                            processedPaths.add(imagePath)
                            saveProcessedPaths() // Persistence save

                            val callbackStartTime = System.currentTimeMillis()
                            onScreenshotDetected(imagePath)
                            val callbackElapsed = System.currentTimeMillis() - callbackStartTime
                            Log.d(TAG, "⏱️ [Performance] Callback execution completed, elapsed=${callbackElapsed}ms")
                            LoggerPlugin.debug(TAG, "Screenshot callback execution completed (fallback), elapsed=${callbackElapsed}ms")

                            // Limit cache size
                            if (processedPaths.size > MAX_STORED_PATHS) {
                                val toRemove = processedPaths.take(50)
                                processedPaths.removeAll(toRemove.toSet())
                                saveProcessedPaths() // Save trimmed list
                                LoggerPlugin.info(TAG, "Processed paths cache trimmed (fallback), current count: ${processedPaths.size}")
                            }
                        }
                    }
                }
                val processElapsed = System.currentTimeMillis() - processStartTime
                Log.d(TAG, "⏱️ [Performance] Processed ${foundCount} records, elapsed=${processElapsed}ms")
            }

            lastCheckTime = currentTime
        } catch (e: Exception) {
            Log.e(TAG, "Failed to check new screenshots", e)
        }
    }

    /**
     * Determine if it's a screenshot
     */
    private fun isScreenshot(path: String, name: String): Boolean {
        val lowerPath = path.lowercase()
        val lowerName = name.lowercase()

        // Filter out temporary files (.pending- prefix is temporary file written by Xiaomi system)
        if (lowerName.startsWith(".pending-") || lowerPath.contains("/.pending-")) {
            Log.d(TAG, "⏭️ Skipping temporary file: $name")
            LoggerPlugin.debug(TAG, "Skipping temporary file: $name")
            return false
        }

        return SCREENSHOT_KEYWORDS.any { keyword ->
            lowerPath.contains(keyword) || lowerName.contains(keyword)
        }
    }

    /**
     * Load processed paths from SharedPreferences
     */
    private fun loadProcessedPaths() {
        try {
            val pathsString = prefs.getString(KEY_PROCESSED_PATHS, null)
            if (pathsString != null) {
                val paths = pathsString.split("|").filter { it.isNotEmpty() }
                processedPaths.addAll(paths)
                LoggerPlugin.info(TAG, "Loaded ${paths.size} processed paths from SharedPreferences")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to load processed paths", e)
            LoggerPlugin.error(TAG, "Failed to load processed paths: ${e.message}")
        }
    }

    /**
     * Save processed paths to SharedPreferences
     */
    private fun saveProcessedPaths() {
        try {
            // Only save the most recent MAX_STORED_PATHS records
            val pathsList = processedPaths.toList()
            val pathsToSave = if (pathsList.size > MAX_STORED_PATHS) {
                pathsList.takeLast(MAX_STORED_PATHS)
            } else {
                pathsList
            }

            val pathsString = pathsToSave.joinToString("|")
            prefs.edit().putString(KEY_PROCESSED_PATHS, pathsString).apply()
            LoggerPlugin.debug(TAG, "Saved ${pathsToSave.size} processed paths to SharedPreferences")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to save processed paths", e)
            LoggerPlugin.error(TAG, "Failed to save processed paths: ${e.message}")
        }
    }

    /**
     * Clear processed path cache
     */
    fun clear() {
        processedPaths.clear()
        prefs.edit().remove(KEY_PROCESSED_PATHS).apply()
        LoggerPlugin.info(TAG, "Cleared all processed path cache")
    }
}
