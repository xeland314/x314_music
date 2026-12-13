package com.xeland314.x314_music

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.IOException

/** Lista los audios de una carpeta elegida con el selector de Android (SAF). */
object AudioFolder {
    private val EXTENSIONS = setOf("mp3", "m4a", "aac", "ogg", "opus", "flac", "wav")

    // Son "audio/…" pero no contienen sonido reproducible: listas (m3u, pls) y MIDI.
    private val NOT_PLAYABLE = Regex("mpegurl|scpls|midi|/mid$")

    private val COLUMNS = arrayOf(
        Document.COLUMN_DOCUMENT_ID,
        Document.COLUMN_DISPLAY_NAME,
        Document.COLUMN_MIME_TYPE,
    )

    /** Llamar fuera del hilo principal. Rutas relativas a [tree], separadas por "/". */
    fun list(context: Context, tree: Uri): List<Map<String, String>> {
        val found = mutableListOf<Map<String, String>>()
        val folders = ArrayDeque<Pair<String, String>>()
        folders += DocumentsContract.getTreeDocumentId(tree) to ""

        while (folders.isNotEmpty()) {
            val (folderId, prefix) = folders.removeFirst()
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, folderId)
            val cursor = context.contentResolver.query(children, COLUMNS, null, null, null)
                ?: throw IOException("No se pudo leer la carpeta")
            cursor.use {
                while (it.moveToNext()) {
                    val id = it.getString(0) ?: continue
                    val name = it.getString(1) ?: continue
                    val mime = it.getString(2).orEmpty()
                    if (name.startsWith(".")) continue
                    if (mime == Document.MIME_TYPE_DIR) {
                        folders += id to "$prefix$name/"
                    } else if (isAudio(name, mime)) {
                        found += mapOf(
                            "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                            "path" to "$prefix$name",
                        )
                    }
                }
            }
        }
        return found
    }

    private fun isAudio(name: String, mime: String): Boolean =
        name.substringAfterLast('.', "").lowercase() in EXTENSIONS ||
            (mime.startsWith("audio/") && !NOT_PLAYABLE.containsMatchIn(mime))
}
