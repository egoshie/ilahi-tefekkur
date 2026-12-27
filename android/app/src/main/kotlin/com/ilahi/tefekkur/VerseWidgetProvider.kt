package com.ilahi.tefekkur

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

class VerseWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: android.os.Bundle) {
        updateAppWidget(context,manager,id)
    }

    companion object {
        const val OPEN="com.ilahi.tefekkur.OPEN_PUBLIC_VERSE"

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences("ilahi_widget_prefs", Context.MODE_PRIVATE)
            val arabic = prefs.getString("arabic", "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ")
            val translation = prefs.getString("translation", "Rahmân ve Rahîm olan Allah’ın adıyla.")
            val reference = prefs.getString("reference", "Fâtiha 1:1")
            val badge = prefs.getString("badge", "SAATLİK KISA AYET")

            val views = RemoteViews(context.packageName, R.layout.verse_widget_layout)
            val opts=appWidgetManager.getAppWidgetOptions(appWidgetId)
            val h=opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110)
            val w=opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 240)
            val scale=context.resources.configuration.fontScale.coerceAtLeast(1f)
            val compact=h/scale<105 || w/scale<165
            val hideBody=h/scale<74
            views.setViewVisibility(R.id.widget_badge, if (h/scale>=150 && !compact) 0 else 8)
            views.setViewVisibility(R.id.widget_translation, if (compact) 8 else 0)
            views.setViewVisibility(R.id.widget_arabic, if (hideBody) 8 else 0)
            views.setInt(R.id.widget_arabic, "setMaxLines", if (h/scale>=175) 2 else 1)
            views.setInt(R.id.widget_translation, "setMaxLines", if (h/scale>=175) 3 else 1)
            views.setTextViewText(R.id.widget_badge, badge)
            val open=android.content.Intent(context,MainActivity::class.java)
                .setAction(OPEN).putExtra("ayahKey",prefs.getString("ayahKey",if(!prefs.contains("reference")) "1:1" else null))
                .addFlags(android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP or android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val tap=android.app.PendingIntent.getActivity(context,appWidgetId,open,
                android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
            views.setOnClickPendingIntent(R.id.widget_root,tap)
            views.setTextViewText(R.id.widget_arabic, arabic)
            views.setTextViewText(R.id.widget_translation, translation)
            views.setTextViewText(R.id.widget_reference, "— $reference")

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        fun pushUpdateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, VerseWidgetProvider::class.java))
            for (id in ids) {
                updateAppWidget(context, manager, id)
            }
        }
    }
}
