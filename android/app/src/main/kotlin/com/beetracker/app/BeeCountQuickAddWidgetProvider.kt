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
 * Quick add widget (small/medium two tiers).
 *
 * Corresponds to `quickAddSmall/Medium` in `lib/widget/widget_spec.dart`, rendering pipeline writes
 * images to `widget_quickAdd_small` / `widget_quickAdd_medium` keys respectively.
 *
 * Size determination mechanism same as [BeeCountNetWorthWidgetProvider]: this provider class name covers
 * both size tiers, `onUpdate` selects image key based on actual size read via `AppWidgetManager.getAppWidgetOptions`
 * (see [resolveImageKey]); Dart side `matchInstalledAll` renders all sizes of images for the matched class name,
 * so any zoom tier has ready-to-display images.
 */
open class BeeCountQuickAddWidgetProvider : HomeWidgetProvider() {
    companion object {
        private const val TAG = "BeeCountQuickAddWidget"

        // Threshold taken from logicalSize midpoint of small(155x155) and medium(364x169)
        // widths in widget_spec.dart, just a rough tiering, not exact conversion.
        private const val WIDTH_BREAKPOINT_SMALL_MEDIUM_DP = 260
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

                val views = RemoteViews(context.packageName, R.layout.quick_add_widget).apply {
                    setWidgetArtwork(context, widgetData, imageKey)

                    // Whole block click -> New expense. Version 1 unpartitioned.
                    // TODO: After splitting common category cells click areas, change to category deep link
                    // beetracker://new?type=expense&category=<id>.
                    try {
                        val intent = createLaunchIntentWithDeepLink(context, "beetracker://new?type=expense")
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
     * Determine small/medium tier based on current widget actual size (`OPTION_APPWIDGET_MIN_WIDTH`),
     * and select the corresponding image key. Fall back to medium when size info cannot be obtained (option missing or 0).
     */
    private fun resolveImageKey(appWidgetManager: AppWidgetManager, widgetId: Int): String {
        val options = appWidgetManager.getAppWidgetOptions(widgetId)
        val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)

        if (minWidth <= 0) {
            return "widget_quickAdd_medium"
        }
        return if (minWidth < WIDTH_BREAKPOINT_SMALL_MEDIUM_DP) {
            "widget_quickAdd_small"
        } else {
            "widget_quickAdd_medium"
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
