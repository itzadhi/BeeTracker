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
 * Net worth widget (small/medium/large three tiers).
 *
 * Corresponds to `netWorthSmall/Medium/Large` in `lib/widget/widget_spec.dart`, rendering
 * pipeline writes images to `widget_netWorth_small` / `widget_netWorth_medium` /
 * `widget_netWorth_large` three keys respectively.
 *
 * Android lacks iOS WidgetKit's mechanism of automatically distributing TimelineProvider by family,
 * this provider class name covers all three size tiers simultaneously, determining in `onUpdate`
 * which image key to use based on the current actual size read via `AppWidgetManager.getAppWidgetOptions`
 * (see [resolveImageKey]).
 *
 * Size distribution: Dart side `WidgetSpec.matchInstalledAll` renders **all sizes** of images
 * for the matched class name, and this class's `resolveImageKey` selects the corresponding key based on
 * the real size read via `AppWidgetManager.getAppWidgetOptions`, so any zoom tier has ready-to-display images.
 */
open class BeeCountNetWorthWidgetProvider : HomeWidgetProvider() {
    companion object {
        private const val TAG = "BeeCountNetWorthWidget"

        // Thresholds taken from logicalSize in widget_spec.dart:
        // small(155x155) / medium(364x169) / large(364x382).
        // The two numbers below are small↔medium width midpoint and medium↔large height midpoint,
        // just rough tiering, not exact conversion.
        private const val WIDTH_BREAKPOINT_SMALL_MEDIUM_DP = 260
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

                val views = RemoteViews(context.packageName, R.layout.net_worth_widget).apply {
                    setWidgetArtwork(context, widgetData, imageKey)

                    // Whole block click -> Assets page. Version 1 unpartitioned.
                    // TODO: When large has account detail list, consider row-based partitioning for deep link to specific accounts.
                    try {
                        val intent = createLaunchIntentWithDeepLink(context, "beetracker://open?page=assets")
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
     * Determine small/medium/large tier based on current widget actual size (`OPTION_APPWIDGET_MIN_WIDTH/HEIGHT`),
     * and select the corresponding image key. Fall back to medium when size info cannot be obtained (option missing or 0).
     */
    private fun resolveImageKey(appWidgetManager: AppWidgetManager, widgetId: Int): String {
        val options = appWidgetManager.getAppWidgetOptions(widgetId)
        val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)

        if (minWidth <= 0 && minHeight <= 0) {
            return "widget_netWorth_medium"
        }
        return when {
            minWidth < WIDTH_BREAKPOINT_SMALL_MEDIUM_DP -> "widget_netWorth_small"
            minHeight >= HEIGHT_BREAKPOINT_MEDIUM_LARGE_DP -> "widget_netWorth_large"
            else -> "widget_netWorth_medium"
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
