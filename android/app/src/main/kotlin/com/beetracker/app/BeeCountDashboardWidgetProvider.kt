package com.beetracker.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Bundle
import kotlin.math.roundToInt
import android.util.Log
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Comprehensive dashboard widget (large only).
 *
 * Corresponds to `dashboardLarge` in `lib/widget/widget_spec.dart`, rendering pipeline writes image
 * to fixed key `widget_dashboard_large` -- only one size tier, `onUpdate` does not need to tier by
 * `getAppWidgetOptions` like [BeeCountNetWorthWidgetProvider].
 */
class BeeCountDashboardWidgetProvider : HomeWidgetProvider() {
    companion object {
        private const val TAG = "BeeCountDashboardWidget"
        private const val IMAGE_KEY = "widget_dashboard_large"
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

                val views = RemoteViews(context.packageName, R.layout.dashboard_widget).apply {
                    setWidgetArtwork(context, widgetData, IMAGE_KEY)

                    // Partitioned click (2026-07 physical device feedback: bottom drawn with "Record" but whole block jumped
                    // to details, tapping record went to insights page): upper main body -> details, bottom quick
                    // bookkeeping row -> record expense.
                    try {
                        val detailIntent = createLaunchIntentWithDeepLink(context, "beetracker://open?page=detail")
                        val detailPending = PendingIntent.getActivity(
                            context, widgetId * 10 + 1, detailIntent,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        setOnClickPendingIntent(R.id.widget_root, detailPending)

                        val expenseIntent = createLaunchIntentWithDeepLink(context, "beetracker://new?type=expense")
                        val expensePending = PendingIntent.getActivity(
                            context, widgetId * 10 + 2, expenseIntent,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        val options = appWidgetManager.getAppWidgetOptions(widgetId)
                        removeAllViews(R.id.dashboard_action_container)
                        addView(R.id.dashboard_action_container,
                            dashboardActions(context, options, detailPending, expensePending))
                        Log.d(TAG, "Set click handlers (detail + quick add)")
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

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager,
                                           id: Int, newOptions: Bundle) {
        super.onAppWidgetOptionsChanged(context, manager, id, newOptions)
        onUpdate(context, manager, intArrayOf(id))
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

/** Keep the same 82/18 split as DashboardView, inside the fit-center image. */
internal fun dashboardActions(context: Context, options: Bundle,
                              detail: PendingIntent?, expense: PendingIntent?): RemoteViews {
    val density = context.resources.displayMetrics.density
    fun inset(width: Int, height: Int): Int {
        if (width <= 0 || height <= 0) return 0
        return ((height - width * 382f / 364f).coerceAtLeast(0f) * density / 2).roundToInt()
    }
    fun actions(padding: Int) = RemoteViews(context.packageName, R.layout.dashboard_widget_actions).apply {
        setViewPadding(R.id.dashboard_actions, 0, padding, 0, padding)
        setOnClickPendingIntent(R.id.widget_click, detail)
        setOnClickPendingIntent(R.id.click_quick_add, expense)
    }
    // A host gives the minimum width and maximum height for portrait, the
    // reverse for landscape. Unknown dimensions retain the full-cell split.
    val portrait = inset(options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH),
        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT))
    val landscape = inset(options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH),
        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT))
    return if (portrait == landscape) actions(portrait)
    else RemoteViews(actions(landscape), actions(portrait))
}
