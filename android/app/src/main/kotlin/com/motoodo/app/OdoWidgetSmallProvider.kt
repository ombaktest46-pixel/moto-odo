package com.motoodo.app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle

class OdoWidgetSmallProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        OdoWidgetUpdater.updateSmallWidgets(context, appWidgetManager, appWidgetIds, goAsync())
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
        OdoWidgetUpdater.updateSmallWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            OdoWidgetUpdater.ACTION_TOGGLE_AUTO_TRACKING -> {
                OdoWidgetUpdater.handleToggleAutoTracking(context, goAsync())
            }
            OdoWidgetUpdater.ACTION_TOGGLE_TRACKING -> {
                OdoWidgetUpdater.handleToggleTracking(context, goAsync())
            }
            OdoWidgetUpdater.ACTION_REFRESH -> {
                OdoWidgetUpdater.updateAllWidgets(context, goAsync())
            }
        }
    }
}
