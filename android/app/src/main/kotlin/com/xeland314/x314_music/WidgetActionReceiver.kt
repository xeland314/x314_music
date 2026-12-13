package com.xeland314.x314_music

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import com.ryanheise.audioservice.AudioServicePlugin

/**
 * Botones del widget. Si el proceso estaba muerto, getFlutterEngine arranca Dart sin
 * interfaz, que restaura la última cola y atiende la acción encolada.
 */
class WidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action?.removePrefix(PREFIX)?.takeIf { it in ACTIONS } ?: return
        val broadcast = goAsync()
        val handler = Handler(Looper.getMainLooper())
        var finished = false
        val finish = {
            if (!finished) {
                finished = true
                handler.removeCallbacksAndMessages(null)
                broadcast.finish()
            }
        }
        // Android da unos 10 s a un receiver en primer plano.
        handler.postDelayed({ finish() }, 8_000)
        NativeBridge.attach(context, AudioServicePlugin.getFlutterEngine(context.applicationContext))
        NativeBridge.sendWidgetAction(action) { finish() }
    }

    companion object {
        const val PREFIX = "com.xeland314.x314_music.widget."
        val ACTIONS = listOf("previous", "toggle", "next")
    }
}
