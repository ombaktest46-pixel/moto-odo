package com.motoodo.app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle

open class OdoWidgetLargeProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val pendingResult = goAsync()
        OdoWidgetUpdater.updateLargeWidgets(
            context,
            appWidgetManager,
            appWidgetIds,
            pendingResult
        )
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        OdoWidgetUpdater.updateAllWidgets(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        OdoWidgetUpdater.updateLargeWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            OdoWidgetUpdater.ACTION_DISMISS_SESSION -> OdoWidgetUpdater.dismissSession(context)
            OdoWidgetUpdater.ACTION_TOGGLE_TRACKING -> {
                val pendingResult = goAsync()
                OdoWidgetUpdater.handleToggleTracking(context, pendingResult)
            }
            OdoWidgetUpdater.ACTION_TOGGLE_AUTO_TRACKING -> {
                val pendingResult = goAsync()
                OdoWidgetUpdater.handleToggleAutoTracking(context, pendingResult)
            }
            OdoWidgetUpdater.ACTION_REFRESH -> {
                val pendingResult = goAsync()
                OdoWidgetUpdater.updateAllWidgets(context, pendingResult)
            }
            OdoWidgetUpdater.ACTION_MAP_ZOOM_IN -> {
                val pendingResult = goAsync()
                OdoWidgetUpdater.handleMapZoomDelta(context, +1, pendingResult)
            }
            OdoWidgetUpdater.ACTION_MAP_ZOOM_OUT -> {
                val pendingResult = goAsync()
                OdoWidgetUpdater.handleMapZoomDelta(context, -1, pendingResult)
            }
            OdoWidgetUpdater.ACTION_MAP_LOCATE -> {
                val pendingResult = goAsync()
                OdoWidgetUpdater.handleMapLocateReset(context, pendingResult)
            }
        }
    }
}
