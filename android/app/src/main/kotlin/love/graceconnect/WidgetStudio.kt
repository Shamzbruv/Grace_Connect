package love.graceconnect

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews

object WidgetStudio {
    private val skins = intArrayOf(R.drawable.grace_night, R.drawable.grace_grove, R.drawable.grace_orbit)
    fun style(context: Context, manager: AppWidgetManager, id: Int, views: RemoteViews, shortcuts: Boolean = false) {
        val prefs = context.getSharedPreferences("studio", Context.MODE_PRIVATE)
        val options = manager.getAppWidgetOptions(id)
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 180)
        val locked = options.getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY) and
            AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD != 0
        val compact = height < 140 || width < 195
        val inset = ((if (shortcuts || compact) 7 else 15) * context.resources.displayMetrics.density).toInt()
        views.setViewPadding(R.id.grace_content, inset, inset, inset, inset)
        views.setInt(R.id.grace_content, "setBackgroundResource", skins[prefs.getInt("skin", 0).coerceIn(0, 2)])
        if (shortcuts) return
        views.setViewVisibility(R.id.grace_header, if (compact || width < 225) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.grace_actions, if (height < 205 || width < 225 || locked) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.grace_reference, if (height < 115) View.GONE else View.VISIBLE)
        val size = when {
            compact -> 13f
            height >= 245 -> 21f
            else -> 16f
        }
        views.setTextViewTextSize(R.id.grace_verse, TypedValue.COMPLEX_UNIT_SP,
            size * prefs.getFloat("scale", 1f).coerceIn(.85f, 1.25f))
    }
}

class GraceShortcuts : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.grace_shortcuts)
            WidgetStudio.style(context, manager, id, views, true)
            listOf(R.id.open_bible to "bible", R.id.open_quiz to "quiz", R.id.open_events to "events")
                .forEachIndexed { index, (view, route) ->
                    val intent = Intent(context, MainActivity::class.java).apply {
                        action = DailyGraceWidget.ACTION
                        data = android.net.Uri.parse("grace-shortcut://open/" + route)
                        putExtra(DailyGraceWidget.EXTRA_DESTINATION, route)
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                    }
                    views.setOnClickPendingIntent(view, PendingIntent.getActivity(context, index, intent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
                }
            manager.updateAppWidget(id, views)
        }
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        onUpdate(context, manager, intArrayOf(id))
    }

    companion object {
        fun pin(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < 26) return false
            val manager = AppWidgetManager.getInstance(context)
            return manager.isRequestPinAppWidgetSupported &&
                manager.requestPinAppWidget(ComponentName(context, GraceShortcuts::class.java), null, null)
        }
    }
}
