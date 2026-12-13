package com.xeland314.x314_music

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer

/** Copia la pista de audio de un video, sin recomprimir, a la carpeta de música. */
object AudioImporter {
    class ImportException(val code: String, message: String) : Exception(message)

    private class Container(val extension: String, val muxerFormat: Int)

    private val FORBIDDEN = Regex("[\\\\/:*?\"<>|\\x00-\\x1f]")
    private const val BUFFER_SIZE = 1 shl 20

    /** Llamar fuera del hilo principal. Crea [folder] (relativa a [tree]) si no existe. */
    fun import(context: Context, video: Uri, name: String, tree: Uri, folder: String) {
        val extractor = MediaExtractor()
        val temp = File(context.cacheDir, "importando.tmp")
        try {
            extractor.setDataSource(context, video, null)
            val track = (0 until extractor.trackCount).firstOrNull {
                mimeOf(extractor.getTrackFormat(it)).startsWith("audio/")
            } ?: throw ImportException("no_audio", "El video no tiene audio")
            val format = extractor.getTrackFormat(track)
            val container = containerFor(mimeOf(format))

            val base = name.substringBeforeLast('.').replace(FORBIDDEN, "_").trim()
            val fileName = "${base.ifEmpty { "audio" }}.${container.extension}"
            val parent = openFolder(context, tree, folder)
            if (findChild(context, tree, parent, fileName) != null) {
                throw ImportException("exists", "Ya está en la playlist")
            }

            extractor.selectTrack(track)
            remux(extractor, format, container, temp)
            save(context, temp, parent, fileName)
        } finally {
            extractor.release()
            temp.delete()
        }
    }

    private fun mimeOf(format: MediaFormat) = format.getString(MediaFormat.KEY_MIME).orEmpty()

    private fun containerFor(mime: String): Container = when {
        mime == MediaFormat.MIMETYPE_AUDIO_AAC ->
            Container("m4a", MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        mime == MediaFormat.MIMETYPE_AUDIO_OPUS && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ->
            Container("opus", MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG)
        mime == MediaFormat.MIMETYPE_AUDIO_OPUS ->
            throw ImportException("unsupported", "El audio Opus necesita Android 10 o superior")
        else -> throw ImportException("unsupported", "Formato de audio no compatible ($mime)")
    }

    private fun remux(
        extractor: MediaExtractor,
        format: MediaFormat,
        container: Container,
        output: File,
    ) {
        val muxer = MediaMuxer(output.path, container.muxerFormat)
        try {
            val track = muxer.addTrack(format)
            muxer.start()
            val buffer = ByteBuffer.allocateDirect(BUFFER_SIZE)
            val info = MediaCodec.BufferInfo()
            while (true) {
                val size = extractor.readSampleData(buffer, 0)
                if (size < 0) break
                info.set(0, size, extractor.sampleTime, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                muxer.writeSampleData(track, buffer, info)
                extractor.advance()
            }
            muxer.stop()
        } finally {
            muxer.release()
        }
    }

    private fun openFolder(context: Context, tree: Uri, folder: String): Uri {
        var current = DocumentsContract.buildDocumentUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree),
        )
        for (part in folder.split('/')) {
            val name = part.replace(FORBIDDEN, "_").trim()
            if (name.isEmpty()) continue
            current = findChild(context, tree, current, name)
                ?: DocumentsContract.createDocument(
                    context.contentResolver, current, Document.MIME_TYPE_DIR, name,
                )
                ?: throw IOException("No se pudo crear la carpeta $name")
        }
        return current
    }

    private fun findChild(context: Context, tree: Uri, parent: Uri, name: String): Uri? {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree,
            DocumentsContract.getDocumentId(parent),
        )
        val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME)
        context.contentResolver.query(children, columns, null, null, null)?.use {
            while (it.moveToNext()) {
                // La tarjeta SD no distingue mayúsculas.
                if (it.getString(1).equals(name, ignoreCase = true)) {
                    return DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0))
                }
            }
        } ?: throw IOException("No se pudo leer la carpeta")
        return null
    }

    private fun save(context: Context, source: File, parent: Uri, name: String) {
        val resolver = context.contentResolver
        // Con un tipo genérico Android respeta la extensión tal cual.
        val target = DocumentsContract.createDocument(
            resolver, parent, "application/octet-stream", name,
        ) ?: throw IOException("No se pudo crear el archivo")
        try {
            val output = resolver.openOutputStream(target)
                ?: throw IOException("No se pudo escribir el archivo")
            output.use { out -> source.inputStream().use { it.copyTo(out) } }
        } catch (e: Exception) {
            runCatching { DocumentsContract.deleteDocument(resolver, target) }
            throw e
        }
    }
}
