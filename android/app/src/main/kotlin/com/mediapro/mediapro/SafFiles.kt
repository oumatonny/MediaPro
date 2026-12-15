package com.mediapro.mediapro

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * File operations on folders the user granted through the Storage Access
 * Framework (ACTION_OPEN_DOCUMENT_TREE). Nothing outside those grants is
 * reachable: this is Android's supported way to manage shared storage.
 *
 * A document is addressed by (treeUri, documentId).
 */
class SafFiles(private val context: Context) {
    private val resolver: ContentResolver get() = context.contentResolver

    /** Operation ids the user cancelled; long copies check this per chunk. */
    val cancelled: MutableSet<String> = ConcurrentHashMap.newKeySet()

    class Cancelled : IOException("Cancelled")

    fun persist(tree: Uri) {
        resolver.takePersistableUriPermission(
            tree,
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
        )
    }

    fun roots(): List<Map<String, Any?>> = resolver.persistedUriPermissions
        .filter { it.isReadPermission && DocumentsContract.isTreeUri(it.uri) }
        .mapNotNull { perm ->
            val tree = perm.uri
            val rootId = DocumentsContract.getTreeDocumentId(tree)
            val info = runCatching { stat(tree, rootId) }.getOrNull() ?: return@mapNotNull null
            info + mapOf("writable" to perm.isWritePermission)
        }

    fun release(tree: Uri) {
        runCatching {
            resolver.releasePersistableUriPermission(
                tree,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        }
    }

    private val columns = arrayOf(
        Document.COLUMN_DOCUMENT_ID,
        Document.COLUMN_DISPLAY_NAME,
        Document.COLUMN_MIME_TYPE,
        Document.COLUMN_SIZE,
        Document.COLUMN_LAST_MODIFIED,
        Document.COLUMN_FLAGS,
    )

    private fun docUri(tree: Uri, docId: String) =
        DocumentsContract.buildDocumentUriUsingTree(tree, docId)

    fun stat(tree: Uri, docId: String): Map<String, Any?> {
        resolver.query(docUri(tree, docId), columns, null, null, null)?.use { c ->
            if (c.moveToFirst()) return row(tree, c)
        }
        throw IOException("Not found")
    }

    private fun row(tree: Uri, c: android.database.Cursor): Map<String, Any?> {
        val id = c.getString(0)
        val mime = c.getString(2) ?: "application/octet-stream"
        val flags = c.getInt(5)
        return mapOf(
            "tree" to tree.toString(),
            "id" to id,
            "uri" to docUri(tree, id).toString(),
            "name" to (c.getString(1) ?: ""),
            "mime" to mime,
            "isDir" to (mime == Document.MIME_TYPE_DIR),
            "size" to if (c.isNull(3)) 0L else c.getLong(3),
            "modified" to if (c.isNull(4)) 0L else c.getLong(4),
            "canWrite" to (flags and Document.FLAG_SUPPORTS_WRITE != 0 ||
                flags and Document.FLAG_DIR_SUPPORTS_CREATE != 0),
            "canDelete" to (flags and Document.FLAG_SUPPORTS_DELETE != 0),
            "canRename" to (flags and Document.FLAG_SUPPORTS_RENAME != 0),
            "canMove" to (flags and Document.FLAG_SUPPORTS_MOVE != 0),
            "canCopy" to (flags and Document.FLAG_SUPPORTS_COPY != 0),
            "hasThumb" to (flags and Document.FLAG_SUPPORTS_THUMBNAIL != 0),
        )
    }

    fun list(tree: Uri, parentId: String): List<Map<String, Any?>> {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
        val out = ArrayList<Map<String, Any?>>()
        resolver.query(children, columns, null, null, null)?.use { c ->
            while (c.moveToNext()) out += row(tree, c)
        }
        return out
    }

    fun createDir(tree: Uri, parentId: String, name: String): Map<String, Any?> {
        val uri = DocumentsContract.createDocument(
            resolver, docUri(tree, parentId), Document.MIME_TYPE_DIR, name,
        ) ?: throw IOException("Could not create folder")
        return stat(tree, DocumentsContract.getDocumentId(uri))
    }

    fun rename(tree: Uri, docId: String, name: String): Map<String, Any?> {
        val uri = DocumentsContract.renameDocument(resolver, docUri(tree, docId), name)
            ?: docUri(tree, docId)
        return stat(tree, DocumentsContract.getDocumentId(uri))
    }

    fun delete(tree: Uri, docId: String) {
        if (!DocumentsContract.deleteDocument(resolver, docUri(tree, docId))) {
            throw IOException("Could not delete")
        }
    }

    /**
     * Copies or moves one document (folders recursively) into
     * [targetParent]. [conflict]: "skip", "replace" or "keepBoth".
     * Returns "done" or "skipped".
     */
    fun transfer(
        tree: Uri,
        docId: String,
        sourceParent: String,
        targetTree: Uri,
        targetParent: String,
        move: Boolean,
        conflict: String,
        opId: String,
        onBytes: (Long) -> Unit,
    ): String {
        val source = stat(tree, docId)
        val name = source["name"] as String
        val existing = list(targetTree, targetParent).firstOrNull { it["name"] == name }
        var targetName = name
        if (existing != null) {
            when (conflict) {
                "skip" -> return "skipped"
                "replace" -> {
                    if (existing["id"] == docId) return "skipped" // same file
                    delete(targetTree, existing["id"] as String)
                }
                else -> targetName = uniqueName(targetTree, targetParent, name)
            }
        }
        // Fast path: provider-side move within the same tree.
        if (move && tree == targetTree && targetName == name && source["canMove"] == true) {
            val moved = runCatching {
                DocumentsContract.moveDocument(
                    resolver, docUri(tree, docId), docUri(tree, sourceParent), docUri(tree, targetParent),
                )
            }.getOrNull()
            if (moved != null) return "done"
        }
        copyRecursive(tree, source, targetTree, targetParent, targetName, opId, onBytes)
        if (move) delete(tree, docId)
        return "done"
    }

    private fun copyRecursive(
        tree: Uri,
        source: Map<String, Any?>,
        targetTree: Uri,
        targetParent: String,
        name: String,
        opId: String,
        onBytes: (Long) -> Unit,
    ) {
        if (opId in cancelled) throw Cancelled()
        if (source["isDir"] == true) {
            val dir = createDir(targetTree, targetParent, name)
            for (child in list(tree, source["id"] as String)) {
                copyRecursive(tree, child, targetTree, dir["id"] as String, child["name"] as String, opId, onBytes)
            }
            return
        }
        val created = DocumentsContract.createDocument(
            resolver, docUri(targetTree, targetParent), source["mime"] as String, name,
        ) ?: throw IOException("Could not create file")
        try {
            resolver.openInputStream(docUri(tree, source["id"] as String)).use { input ->
                resolver.openOutputStream(created, "w").use { output ->
                    if (input == null || output == null) throw IOException("Cannot open")
                    pump(input, output, opId, onBytes)
                }
            }
        } catch (e: Exception) {
            runCatching { DocumentsContract.deleteDocument(resolver, created) }
            throw e
        }
    }

    private fun pump(input: InputStream, output: java.io.OutputStream, opId: String, onBytes: (Long) -> Unit) {
        val buf = ByteArray(256 * 1024)
        while (true) {
            if (opId in cancelled) throw Cancelled()
            val n = input.read(buf)
            if (n < 0) break
            output.write(buf, 0, n)
            onBytes(n.toLong())
        }
    }

    private fun uniqueName(tree: Uri, parent: String, name: String): String {
        val taken = list(tree, parent).map { it["name"] as String }.toSet()
        val dot = name.lastIndexOf('.')
        val base = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        var i = 1
        while (true) {
            val candidate = "$base ($i)$ext"
            if (candidate !in taken) return candidate
            i++
        }
    }

    /** Zips documents (folders recursively) into a new archive in [targetParent]. */
    fun zip(tree: Uri, ids: List<String>, targetParent: String, zipName: String, opId: String, onBytes: (Long) -> Unit): Map<String, Any?> {
        val name = if (zipName.endsWith(".zip", true)) zipName else "$zipName.zip"
        val finalName = if (list(tree, targetParent).any { it["name"] == name }) uniqueName(tree, targetParent, name) else name
        val created = DocumentsContract.createDocument(resolver, docUri(tree, targetParent), "application/zip", finalName)
            ?: throw IOException("Could not create archive")
        try {
            resolver.openOutputStream(created, "w").use { raw ->
                ZipOutputStream(raw ?: throw IOException("Cannot write")).use { zip ->
                    for (id in ids) addToZip(zip, tree, stat(tree, id), "", opId, onBytes)
                }
            }
        } catch (e: Exception) {
            runCatching { DocumentsContract.deleteDocument(resolver, created) }
            throw e
        }
        return stat(tree, DocumentsContract.getDocumentId(created))
    }

    private fun addToZip(zip: ZipOutputStream, tree: Uri, doc: Map<String, Any?>, prefix: String, opId: String, onBytes: (Long) -> Unit) {
        val path = prefix + doc["name"]
        if (doc["isDir"] == true) {
            zip.putNextEntry(ZipEntry("$path/"))
            zip.closeEntry()
            for (child in list(tree, doc["id"] as String)) addToZip(zip, tree, child, "$path/", opId, onBytes)
            return
        }
        zip.putNextEntry(ZipEntry(path))
        resolver.openInputStream(docUri(tree, doc["id"] as String)).use { input ->
            pump(input ?: throw IOException("Cannot open"), zip, opId, onBytes)
        }
        zip.closeEntry()
    }

    /**
     * Extracts an archive into a new folder next to it. Protects against
     * path traversal ("zip slip") and decompression bombs.
     */
    fun unzip(tree: Uri, zipId: String, targetParent: String, opId: String, onBytes: (Long) -> Unit): Map<String, Any?> {
        val zipDoc = stat(tree, zipId)
        val base = (zipDoc["name"] as String).removeSuffix(".zip").removeSuffix(".ZIP")
        val folderName = if (list(tree, targetParent).any { it["name"] == base }) uniqueName(tree, targetParent, base) else base
        val root = createDir(tree, targetParent, folderName)
        val rootId = root["id"] as String
        val dirs = HashMap<String, String>() // relative path -> doc id
        var total = 0L
        var entries = 0
        try {
            resolver.openInputStream(docUri(tree, zipId)).use { raw ->
                ZipInputStream(raw ?: throw IOException("Cannot open")).use { zip ->
                    while (true) {
                        val entry = zip.nextEntry ?: break
                        if (++entries > MAX_ENTRIES) throw IOException("Archive has too many files")
                        val parts = entry.name.replace('\\', '/').split('/').filter { it.isNotEmpty() && it != "." }
                        if (parts.isEmpty()) continue
                        if (parts.any { it == ".." } || entry.name.startsWith("/")) {
                            throw IOException("Archive contains an unsafe path")
                        }
                        val dirParts = if (entry.isDirectory) parts else parts.dropLast(1)
                        var parent = rootId
                        var rel = ""
                        for (p in dirParts) {
                            rel = if (rel.isEmpty()) p else "$rel/$p"
                            parent = dirs.getOrPut(rel) { createDir(tree, parent, p)["id"] as String }
                        }
                        if (entry.isDirectory) continue
                        val file = DocumentsContract.createDocument(
                            resolver, docUri(tree, parent), "application/octet-stream", parts.last(),
                        ) ?: throw IOException("Could not create file")
                        resolver.openOutputStream(file, "w").use { out ->
                            val buf = ByteArray(256 * 1024)
                            while (true) {
                                if (opId in cancelled) throw Cancelled()
                                val n = zip.read(buf)
                                if (n < 0) break
                                total += n
                                if (total > MAX_UNZIPPED) throw IOException("Archive is too large to extract")
                                out!!.write(buf, 0, n)
                                onBytes(n.toLong())
                            }
                        }
                    }
                }
            }
        } catch (e: Exception) {
            // Leave nothing half-extracted.
            runCatching { delete(tree, rootId) }
            throw e
        }
        return root
    }

    /** Recursive name search under a granted folder, bounded. */
    fun search(tree: Uri, rootId: String, query: String, limit: Int = 300): List<Map<String, Any?>> {
        val q = query.lowercase()
        val out = ArrayList<Map<String, Any?>>()
        val stack = ArrayDeque<Pair<String, Int>>().apply { add(rootId to 0) }
        var visited = 0
        while (stack.isNotEmpty() && out.size < limit && visited < 20_000) {
            val (id, depth) = stack.removeLast()
            val children = runCatching { list(tree, id) }.getOrDefault(emptyList())
            for (child in children) {
                visited++
                if ((child["name"] as String).lowercase().contains(q)) out += child
                if (child["isDir"] == true && depth < 12) stack.add(child["id"] as String to depth + 1)
            }
        }
        return out
    }

    fun size(tree: Uri, docId: String): Long {
        val doc = stat(tree, docId)
        if (doc["isDir"] != true) return doc["size"] as Long
        return list(tree, docId).sumOf { if (it["isDir"] == true) size(tree, it["id"] as String) else it["size"] as Long }
    }

    companion object {
        private const val MAX_ENTRIES = 20_000
        private const val MAX_UNZIPPED = 8L * 1024 * 1024 * 1024
    }
}
