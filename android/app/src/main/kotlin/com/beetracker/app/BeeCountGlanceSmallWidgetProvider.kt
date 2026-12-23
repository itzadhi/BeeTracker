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
 * Income & Expense Glance widget - Small (1x1 square, single tier).
 *
 * Corresponds to `glanceSmall` in `lib/widget/widget_spec.dart`, rendering pipeline writes image
 * to fixed key `widget_glance_small`. The reason this is an independent provider instead of adding size tiering
 * to the historical [BeeCountWidgetProvider] (medium): old provider carries legacy users'
 * placed widgets (D2 back-compat, zero-change principle), small is added as a new standalone class,
 * mutually unaffected.
 */
class BeeCountGlanceSmallWidgetProvider : HomeWidgetProvider() {
    companion object {
        private const val TAG = "BeeCountGlanceSmall"
        private const val IMAGE_KEY = "widget_glance_small"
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

                val views = RemoteViews(context.packageName, R.layout.glance_small_widget).apply {
                    setWidgetArtwork(context, widgetData, IMAGE_KEY)

                    // Whole block click -> Record expense (small main visual is today's expense large number, lacks medium's
                    // left/right partition semantics; consistent with iOS small family's full card link behavior).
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
