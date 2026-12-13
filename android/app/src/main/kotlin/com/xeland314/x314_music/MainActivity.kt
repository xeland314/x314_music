package com.xeland314.x314_music

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Comparte el engine de audio_service y resuelve los selectores de carpetas y archivos. */
class MainActivity : AudioServiceActivity() {
    private var pendingPick: MethodChannel.Result? = null
    private val picker: (MethodCall, MethodChannel.Result) -> Unit = ::onPick

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeBridge.attach(this, flutterEngine)
        NativeBridge.picker = picker
    }

    private fun onPick(call: MethodCall, result: MethodChannel.Result) = when (call.method) {
        "pickFolder" -> pickFolder(result)
        "pickVideos" -> pickVideos(result)
        "createFile" -> pick(
            Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/json")
                .putExtra(Intent.EXTRA_TITLE, call.arguments as String),
            REQUEST_FILE,
            result,
        )
        // Sin filtrar por JSON: muchos gestores de archivos no reconocen ese tipo.
        else -> pick(
            Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*"),
            REQUEST_FILE,
            result,
        )
    }

    private fun pickFolder(result: MethodChannel.Result) = pick(
        Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
            FOLDER_ACCESS or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
        ),
        REQUEST_FOLDER,
        result,
    )

    private fun pickVideos(result: MethodChannel.Result) = pick(
        Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("video/*")
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true),
        REQUEST_VIDEOS,
        result,
    )

    private fun pick(intent: Intent, request: Int, result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("pick_in_progress", "Ya hay un selector abierto", null)
            return
        }
        pendingPick = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, request)
        } catch (e: ActivityNotFoundException) {
            pendingPick = null
            result.error("pick_failed", "El teléfono no tiene selector de archivos", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode !in REQUEST_FOLDER..REQUEST_FILE) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pendingPick ?: return
        pendingPick = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null)
        } else if (requestCode == REQUEST_VIDEOS) {
            val clip = data.clipData
            val uris = if (clip != null) {
                (0 until clip.itemCount).map { clip.getItemAt(it).uri }
            } else {
                listOfNotNull(data.data)
            }
            result.success(uris.map { mapOf("uri" to it.toString(), "name" to nameOf(it)) })
        } else if (requestCode == REQUEST_FILE) {
            result.success(data.data?.toString())
        } else {
            keepFolder(data.data, result)
        }
    }

    private fun keepFolder(uri: Uri?, result: MethodChannel.Result) {
        if (uri == null) {
            result.success(null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(uri, FOLDER_ACCESS)
            result.success(uri.toString())
        } catch (e: SecurityException) {
            result.error("pick_failed", "Android no concedió acceso a la carpeta", e.message)
        }
    }

    private fun nameOf(uri: Uri): String =
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
            ?: uri.lastPathSegment.orEmpty()

    override fun onDestroy() {
        // Una actividad nueva puede haberse registrado antes de destruirse esta.
        if (NativeBridge.picker === picker) NativeBridge.picker = null
        pendingPick?.success(null)
        pendingPick = null
        super.onDestroy()
    }

    private companion object {
        const val REQUEST_FOLDER = 3141
        const val REQUEST_VIDEOS = 3142
        const val REQUEST_FILE = 3143
        const val FOLDER_ACCESS =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
}
