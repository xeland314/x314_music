package com.xeland314.x314_music

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.lang.ref.WeakReference
import java.util.concurrent.Executors

/** Canal "x314/native" entre Dart y Android. Todo se usa desde el hilo principal. */
object NativeBridge {
    private const val CHANNEL = "x314/native"

    /** Copias más grandes que esto no son de la app: evita cargar un video entero. */
    private const val MAX_TEXT_BYTES = 16 * 1024 * 1024

    /** Lo registra la actividad visible; sin ella no se puede abrir un selector. */
    var picker: ((MethodCall, MethodChannel.Result) -> Unit)? = null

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
            "pickFolder", "pickVideos", "pickFile", "createFile" -> picker?.invoke(call, result)
                ?: result.error("no_activity", "La app no está en pantalla", null)

            "writeText" -> inBackground(result, "No se pudo guardar el archivo") {
                val uri = Uri.parse(call.argument<String>("uri")!!)
                val text = call.argument<String>("text")!!
                context.contentResolver.openOutputStream(uri, "wt")!!
                    .use { it.write(text.toByteArray()) }
                null
            }

            "readText" -> inBackground(result, "No se pudo leer el archivo") {
                val uri = Uri.parse(call.arguments as String)
                context.contentResolver.openInputStream(uri)!!.use { readText(it) }
            }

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

    private fun readText(input: InputStream): String {
        val bytes = ByteArrayOutputStream()
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val read = input.read(buffer)
            if (read < 0) return bytes.toString("UTF-8")
            bytes.write(buffer, 0, read)
            if (bytes.size() > MAX_TEXT_BYTES) throw IOException("archivo demasiado grande")
        }
    }

    private fun inBackground(result: MethodChannel.Result, failure: String, task: () -> Any?) {
        io.execute {
            val outcome = runCatching(task)
            mainHandler.post {
                outcome.fold(
                    onSuccess = { result.success(it) },
                    onFailure = {
                        val detail = it.message?.let { m -> ": $m" }.orEmpty()
                        result.error("io_failed", failure + detail, null)
                    },
                )
            }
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
