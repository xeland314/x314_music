package com.xeland314.x314_music

import android.app.Service
import android.content.Intent
import androidx.annotation.RequiresApi
import androidx.core.app.AppComponentFactory
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServicePlugin

/**
 * El servicio de audio, que además conecta el canal nativo. Android puede arrancarlo
 * solo (auriculares, otra app), sin pasar por la actividad ni por el widget.
 */
class MusicService : AudioService() {
    override fun onCreate() {
        super.onCreate()
        NativeBridge.attach(this, AudioServicePlugin.getFlutterEngine(this))
    }
}

/**
 * Pone [MusicService] donde se pide AudioService: el plugin se conecta a esa clase por
 * su nombre, así que no basta con declarar otra en el manifiesto. Antes de Android 9 no
 * se usa, y todo sigue como sin ella.
 */
@RequiresApi(28)
class ComponentFactory : AppComponentFactory() {
    override fun instantiateServiceCompat(
        cl: ClassLoader,
        className: String,
        intent: Intent?,
    ): Service =
        if (className == AudioService::class.java.name) {
            MusicService()
        } else {
            super.instantiateServiceCompat(cl, className, intent)
        }
}
