package com.xeland314.x314_music

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.concurrent.Executors

/** Canal "x314/native" entre Dart y Android. Todo se usa desde el hilo principal. */
object NativeBridge {
    private const val CHANNEL = "x314/native"

    /** Lo registra la actividad visible; sin actividad no se puede elegir carpeta. */
    var folderPicker: ((MethodChannel.Result) -> Unit)? = null

    /** También de la actividad: elegir los videos que se van a importar. */
    var videoPicker: ((MethodChannel.Result) -> Unit)? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()

    private var engineRef: WeakReference<FlutterEngine>? = null
    private var channel: MethodChannel? = null
    private var dartReady = false
    private val pending = mutableListOf<Pair<String, () -> Unit>>()

    /** Idempotente por engine. Si audio_service creó uno nuevo, se empieza de cero. */
    fun attach(context: Context, engine: FlutterEngine) {
        if (engineRef?.get() === engine) return
        val appContext = context.applicationContext
        engineRef = WeakReference(engine)
        dartReady = false
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler { call, result -> onCall(appContext, call, result) }
        }
    }

    /**
     * Entrega una acción del widget, o la encola hasta que Dart llame a ready().
     * [onHandled] avisa de que Dart ya la recibió y la procesó.
     */
    fun sendWidgetAction(action: String, onHandled: () -> Unit) {
        val target = channel
        if (!dartReady || target == null) {
            pending += action to onHandled
            // Si Dart arrancó antes que este canal, su ready() ya falló: que lo repita.
            target?.invokeMethod("wake", null)
            return
        }
        target.invokeMethod(
            "widgetAction",
            action,
            object : MethodChannel.Result {
                override fun success(result: Any?) = onHandled()
                override fun error(code: String, message: String?, details: Any?) = onHandled()
                override fun notImplemented() = onHandled()
            },
        )
    }

    private fun onCall(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFolder" -> folderPicker?.invoke(result)
                ?: result.error("no_activity", "La app no está en pantalla", null)

            "pickVideos" -> videoPicker?.invoke(result)
                ?: result.error("no_activity", "La app no está en pantalla", null)

            "canWrite" -> result.success(canWrite(context, call.arguments as? String))

            "importVideo" -> importVideo(context, call, result)

            "hasAccess" -> result.success(hasAccess(context, call.arguments as? String))

            "listAudio" -> listAudio(context, call.arguments as? String, result)

            "updateWidget" -> {
                MusicWidgetProvider.save(
                    context,
                    title = call.argument("title"),
                    subtitle = call.argument("subtitle"),
                    playing = call.argument<Boolean>("playing") ?: false,
                )
                result.success(null)
            }

            "ready" -> {
                dartReady = true
                val delivered = pending.toList()
                pending.clear()
                result.success(delivered.map { it.first })
                // Dart aún tiene que ejecutarlas: el receiver sigue vivo hasta su límite.
                mainHandler.postDelayed({ delivered.forEach { it.second() } }, 3_000)
            }

            else -> result.notImplemented()
        }
    }

    private fun hasAccess(context: Context, uri: String?): Boolean =
        uri != null && context.contentResolver.persistedUriPermissions.any {
            it.isReadPermission && it.uri == Uri.parse(uri)
        }

    private fun canWrite(context: Context, uri: String?): Boolean =
        uri != null && context.contentResolver.persistedUriPermissions.any {
            it.isReadPermission && it.isWritePermission && it.uri == Uri.parse(uri)
        }

    private fun importVideo(context: Context, call: MethodCall, result: MethodChannel.Result) {
        val video = Uri.parse(call.argument<String>("uri")!!)
        val name = call.argument<String>("name")!!
        val tree = Uri.parse(call.argument<String>("tree")!!)
        val folder = call.argument<String>("folder")!!
        io.execute {
            val outcome = runCatching { AudioImporter.import(context, video, name, tree, folder) }
            mainHandler.post {
                outcome.fold(
                    onSuccess = { result.success(null) },
                    onFailure = {
                        val code = (it as? AudioImporter.ImportException)?.code ?: "import_failed"
                        result.error(code, it.message ?: "No se pudo importar", null)
                    },
                )
            }
        }
    }

    private fun listAudio(context: Context, uri: String?, result: MethodChannel.Result) {
        if (uri == null) {
            result.error("list_failed", "Falta la carpeta", null)
            return
        }
        io.execute {
            val outcome = runCatching { AudioFolder.list(context, Uri.parse(uri)) }
            mainHandler.post {
                outcome.fold(
                    onSuccess = { result.success(it) },
                    onFailure = {
                        result.error("list_failed", it.message ?: "No se pudo leer la carpeta", null)
                    },
                )
            }
        }
    }
}
