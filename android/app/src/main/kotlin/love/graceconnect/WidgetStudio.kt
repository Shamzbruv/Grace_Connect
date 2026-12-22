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

// Launcher options are in dp. Some hosts report zero while a widget is being restored.
internal data class StudioLayout(
    val inset: Int, val header: Boolean, val reference: Boolean,
    val actions: Boolean, val textSp: Float, val lines: Int
) {
    companion object {
        fun resolve(widthDp: Int, heightDp: Int, lock: Boolean, scale: Float, fontScale: Float): StudioLayout {
            val width = widthDp.takeIf { it > 0 } ?: 180
            val height = heightDp.takeIf { it > 0 } ?: 100
            val font = fontScale.coerceIn(0.8f, 2f)
            val compact = height < 140 || width < 195
            val header = !compact && width >= 225 * font && height >= 150 * font
            val actions = !lock && width >= 225 * font && height >= 205 * font
            val reference = heightDp > 0 && widthDp > 0 && height >= 115 * font && width >= 130
            val inset = if (compact) 7 else 15
            val available = height - 2 * inset - 6 - (if (header) 28 else 0) -
                (if (reference) 22 + 16 * font else 0f) - (if (actions) 48 else 0)
            val size = (if (compact) 13f else if (height >= 245) 21f else 16f) *
                (if (scale.isFinite()) scale.coerceIn(.85f, 1.25f) else 1f)
            return StudioLayout(inset, header, reference, actions, size,
                (available / (size * font * 1.32f)).toInt().coerceIn(1, 14))
        }
    }
}

object WidgetStudio {
    private val skins = intArrayOf(R.drawable.grace_night, R.drawable.grace_grove, R.drawable.grace_orbit)
    fun style(context: Context, manager: AppWidgetManager, id: Int, views: RemoteViews, shortcuts: Boolean = false) {
        val prefs = context.getSharedPreferences("studio", Context.MODE_PRIVATE)
        val options = manager.getAppWidgetOptions(id) ?: Bundle.EMPTY
        val landscape = context.resources.configuration.orientation ==
            android.content.res.Configuration.ORIENTATION_LANDSCAPE
        val minWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val minHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        val width = if (landscape) options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, minWidth) else minWidth
        val height = if (landscape) minHeight else options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, minHeight)
        val locked = (options.getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY) and
            AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD) != 0
        val layout = StudioLayout.resolve(width, height, locked, prefs.getFloat("scale", 1f),
            context.resources.configuration.fontScale)
        val inset = ((if (shortcuts) 2 else layout.inset) * context.resources.displayMetrics.density).toInt()
        views.setViewPadding(R.id.grace_content, inset, inset, inset, inset)
        views.setInt(R.id.grace_content, "setBackgroundResource", skins[prefs.getInt("skin", 0).coerceIn(0, 2)])
        if (shortcuts) return
        views.setViewVisibility(R.id.grace_header, if (layout.header) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.grace_actions, if (layout.actions) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.grace_reference, if (layout.reference) View.VISIBLE else View.GONE)
        views.setInt(R.id.grace_verse, "setMaxLines", layout.lines)
        views.setTextViewTextSize(R.id.grace_verse, TypedValue.COMPLEX_UNIT_SP, layout.textSp)
    }
}

class GraceShortcuts : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val manager = AppWidgetManager.getInstance(context)
            onUpdate(context, manager, manager.getAppWidgetIds(ComponentName(context, GraceShortcuts::class.java)))
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.grace_shortcuts)
            WidgetStudio.style(context, manager, id, views, true)
            listOf(R.id.open_bible to "bible", R.id.open_quiz to "quiz", R.id.open_events to "events")
                .forEachIndexed { index, (view, route) ->
                    // Distinct private action avoids collisions with existing widget buttons.
                    // A data URI would also be interpreted as a Flutter deep link.
                    val intent = Intent(context, MainActivity::class.java).apply {
                        action = ACTION
                        putExtra(DailyGraceWidget.EXTRA_DESTINATION, route)
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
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
        const val ACTION = "love.graceconnect.STUDIO_SHORTCUT"
        fun pin(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < 26) return false
            val manager = AppWidgetManager.getInstance(context)
            return manager.isRequestPinAppWidgetSupported &&
                manager.requestPinAppWidget(ComponentName(context, GraceShortcuts::class.java), null, null)
        }
    }
}
