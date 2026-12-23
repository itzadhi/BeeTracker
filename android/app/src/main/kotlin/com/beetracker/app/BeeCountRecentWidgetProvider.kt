package com.beetracker.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.util.Log
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Recent transactions widget (medium/large two tiers).
 *
 * Corresponds to `recentMedium/Large` in `lib/widget/widget_spec.dart`, rendering pipeline writes
 * images to `widget_recent_medium` / `widget_recent_large` keys respectively.
 *
 * Both tiers have same width (364dp) and different height (169dp/382dp), so tiering is based on height only, see
 * [resolveImageKey]. Size determination mechanism same as [BeeCountNetWorthWidgetProvider]:
 * Dart side `matchInstalledAll` renders all sizes of images for the matched class name, so any zoom
 * tier has ready-to-display images.
 */
open class BeeCountRecentWidgetProvider : HomeWidgetProvider() {
    companion object {
        private const val TAG = "BeeCountRecentWidget"

        // Threshold taken from logicalSize midpoint of medium(364x169) and large(364x382)
        // heights in widget_spec.dart, just a rough tiering, not exact conversion.
        private const val HEIGHT_BREAKPOINT_MEDIUM_LARGE_DP = 275
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        Log.d(TAG, "onUpdate called for ${appWidgetIds.size} widgets")
        appWidgetIds.forEach { widgetId ->
            try {
                Log.d(TAG, "Updating widget $widgetId")
                val imageKey = resolveImageKey(appWidgetManager, widgetId)
                Log.d(TAG, "Widget $widgetId resolved image key: $imageKey")

                val views = RemoteViews(context.packageName, R.layout.recent_widget).apply {
                    setWidgetArtwork(context, widgetData, imageKey)

                    // Whole block click -> Details page. Version 1 unpartitioned.
                    // TODO: Tapping single transaction to jump to its detail is phase 2 optimization, requiring row-based partitioned deep link
                    // carrying transaction id, e.g. beetracker://open?page=detail&id=<id>.
                    try {
                        val intent = createLaunchIntentWithDeepLink(context, "beetracker://open?page=detail")
                        val pending = PendingIntent.getActivity(
                            context, widgetId, intent,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        setOnClickPendingIntent(R.id.widget_click, pending)
                        Log.d(TAG, "Set click handler")
                    } catch (e: Exception) {
                        Log.e(TAG, "Failed to set click", e)
                    }
                }

                appWidgetManager.updateAppWidget(widgetId, views)
                Log.d(TAG, "Widget $widgetId updated successfully")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to update widget $widgetId", e)
            }
        }
    }

    /**
     * Determine medium/large tier based on current widget actual size (`OPTION_APPWIDGET_MIN_HEIGHT`),
     * and select the corresponding image key. Fall back to medium when size info cannot be obtained (option missing or 0).
     */
    private fun resolveImageKey(appWidgetManager: AppWidgetManager, widgetId: Int): String {
        val options = appWidgetManager.getAppWidgetOptions(widgetId)
        val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)

        if (minHeight <= 0) {
            return "widget_recent_medium"
        }
        return if (minHeight >= HEIGHT_BREAKPOINT_MEDIUM_LARGE_DP) {
            "widget_recent_large"
        } else {
            "widget_recent_medium"
        }
    }

    private fun createLaunchIntentWithDeepLink(context: Context, url: String): Intent {
        // Use launch intent to ensure App can be opened while carrying deep link data
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                setPackage(context.packageName)
            }
        intent.data = Uri.parse(url)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        return intent
    }
}
