package com.xeland314.x314_music

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Comparte el engine de audio_service y resuelve el selector de carpetas. */
class MainActivity : AudioServiceActivity() {
    private var pendingPick: MethodChannel.Result? = null
    private val folderPicker: (MethodChannel.Result) -> Unit = ::pickFolder

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeBridge.attach(this, flutterEngine)
        NativeBridge.folderPicker = folderPicker
    }

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("pick_in_progress", "Ya hay un selector de carpetas abierto", null)
            return
        }
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
        )
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_FOLDER)
        } catch (e: ActivityNotFoundException) {
            pendingPick = null
            result.error("pick_failed", "El teléfono no tiene selector de carpetas", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_FOLDER) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pendingPick ?: return
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
            result.success(uri.toString())
        } catch (e: SecurityException) {
            result.error("pick_failed", "Android no concedió acceso a la carpeta", e.message)
        }
    }

    override fun onDestroy() {
        // Una actividad nueva puede haberse registrado antes de destruirse esta.
        if (NativeBridge.folderPicker === folderPicker) NativeBridge.folderPicker = null
        pendingPick?.success(null)
        pendingPick = null
        super.onDestroy()
    }

    private companion object {
        const val REQUEST_FOLDER = 3141
    }
}
