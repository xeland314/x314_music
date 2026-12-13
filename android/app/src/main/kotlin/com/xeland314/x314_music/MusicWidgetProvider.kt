package com.xeland314.x314_music

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** Widget de pantalla de inicio: canción actual y controles. */
class MusicWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        manager.updateAppWidget(ids, render(context))
    }

    companion object {
        private const val PREFS = "x314_widget"

        // En memoria a propósito: si el proceso muere vuelve a false, y la siguiente
        // actualización periódica del sistema deja de mostrar el botón de pausa.
        private var playing = false

        fun save(context: Context, title: String?, subtitle: String?, playing: Boolean) {
            this.playing = playing
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("title", title)
                .putString("subtitle", subtitle)
                .apply()
            val widget = ComponentName(context, MusicWidgetProvider::class.java)
            AppWidgetManager.getInstance(context)?.updateAppWidget(widget, render(context))
        }

        private fun render(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val title = prefs.getString("title", null) ?: context.getString(R.string.app_name)
            val subtitle = prefs.getString("subtitle", null)
                ?: context.getString(R.string.widget_empty)
            return RemoteViews(context.packageName, R.layout.music_widget).apply {
                setTextViewText(R.id.widget_title, title)
                setTextViewText(R.id.widget_subtitle, subtitle)
                setImageViewResource(
                    R.id.widget_toggle,
                    if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
                )
                setContentDescription(
                    R.id.widget_toggle,
                    context.getString(if (playing) R.string.widget_pause else R.string.widget_play),
                )
                setOnClickPendingIntent(R.id.widget_text, openApp(context))
                setOnClickPendingIntent(R.id.widget_previous, action(context, "previous"))
                setOnClickPendingIntent(R.id.widget_toggle, action(context, "toggle"))
                setOnClickPendingIntent(R.id.widget_next, action(context, "next"))
            }
        }

        private fun openApp(context: Context): PendingIntent = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        private fun action(context: Context, name: String): PendingIntent =
            PendingIntent.getBroadcast(
                context,
                1 + WidgetActionReceiver.ACTIONS.indexOf(name),
                Intent(context, WidgetActionReceiver::class.java)
                    .setAction(WidgetActionReceiver.PREFIX + name)
                    .addFlags(Intent.FLAG_RECEIVER_FOREGROUND),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
    }
}
