package cn.toside.music.liquid.engine

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.provider.DocumentsContract
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.net.URI
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.util.Locale
import java.util.UUID

object DownloadStorage {
    fun defaultDownloadDir(context: Context): File =
        context.getExternalFilesDir(Environment.DIRECTORY_MUSIC)?.let { File(it, "Irisonic") }
            ?: File(context.filesDir, "downloads")

    fun defaultDisplayLabel(): String = "应用专属音乐目录（默认）"

    fun formatTreeUriLabel(uri: Uri): String = try {
        val documentId = DocumentsContract.getTreeDocumentId(uri)
        val volume = documentId.substringBefore(':')
        if (':' !in documentId) documentId else {
            val storage = if (volume.equals("primary", ignoreCase = true)) "内部存储" else "外置存储"
            val path = documentId.substringAfter(':').trim('/')
            if (path.isEmpty()) storage else "$storage/$path"
        }
    } catch (_: IllegalArgumentException) {
        defaultDisplayLabel()
    }

    fun persistTreePermission(context: Context, treeUri: Uri): Boolean = try {
        context.contentResolver.takePersistableUriPermission(
            treeUri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
        )
        true
    } catch (_: SecurityException) {
        false
    }

    fun hasTreePermission(context: Context, treeUriString: String): Boolean {
        if (treeUriString.isBlank()) return false
        val uri = Uri.parse(treeUriString)
        return DocumentsContract.isTreeUri(uri) && context.contentResolver.persistedUriPermissions.any {
            it.uri == uri && it.isReadPermission && it.isWritePermission
        }
    }

    fun sanitizeFileName(raw: String, fallback: String = "track"): String =
        cleanFileName(raw).ifBlank { cleanFileName(fallback).ifBlank { "track" } }

    private fun cleanFileName(raw: String): String = raw.replace(invalidFileChars, " ")
        .replace(whitespace, " ")
        .trim(' ', '.')
        .take(100)
        .trimEnd(' ', '.')
        .dropLastWhile { it.isHighSurrogate() }

    fun resolveExtensionAndMime(contentType: String?, url: String, qualityKey: String): Pair<String, String> {
        val mediaType = contentType?.substringBefore(';')?.trim()?.lowercase(Locale.ROOT)
        val detected = when (mediaType) {
            "audio/x-flac" -> "flac"
            "audio/mp3", "audio/x-mp3" -> "mp3"
            "audio/x-m4a", "video/mp4" -> "m4a"
            "audio/x-wav", "audio/wave", "audio/vnd.wave" -> "wav"
            "application/ogg" -> "ogg"
            else -> audioTypes.entries.firstOrNull { it.value == mediaType }?.key
        }
        val name = url.substringBefore('#').substringBefore('?').substringAfter("://", "").substringAfter('/', "")
            .substringAfterLast('/')
        val suffix = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
        val ext = detected ?: when (suffix) {
            "mp4" -> "m4a"
            "oga" -> "ogg"
            in audioTypes -> suffix
            else -> if (qualityKey.lowercase(Locale.ROOT).startsWith("flac")) "flac" else "mp3"
        }
        return ext to audioTypes.getValue(ext)
    }

    fun toPlayableUri(localUri: String): String = when {
        localUri.startsWith("content://") || localUri.startsWith("file:") -> localUri
        else -> File(localUri).toURI().toString()
    }

    fun exists(context: Context, localUri: String): Boolean {
        if (localUri.isBlank()) return false
        return fileOperation("读取下载文件") {
            if (localUri.startsWith("content://")) {
                context.contentResolver.openAssetFileDescriptor(Uri.parse(localUri), "r")?.use { it.length != 0L } == true
            } else {
                val file = localFile(localUri)
                file.isFile && file.canRead() && file.length() > 0L
            }
        }
    }

    fun delete(context: Context, localUri: String): Boolean {
        if (localUri.isBlank()) return false
        return fileOperation("删除下载文件") {
            if (localUri.startsWith("content://")) {
                DocumentsContract.deleteDocument(context.contentResolver, Uri.parse(localUri))
            } else {
                localFile(localUri).delete()
            }
        }
    }

    fun formatByteSize(bytes: Long): String {
        val size = bytes.coerceAtLeast(0L)
        val kib = 1024L
        val mib = kib * kib
        val gib = mib * kib
        return when {
            size < kib -> "$size B"
            size < mib -> formatSize(size, kib, "0", "KB")
            size < gib -> formatSize(size, mib, "0.#", "MB")
            else -> formatSize(size, gib, "0.##", "GB")
        }
    }

    private fun formatSize(size: Long, unit: Long, pattern: String, label: String): String =
        "${DecimalFormat(pattern, DecimalFormatSymbols.getInstance(Locale.ROOT)).format(size.toDouble() / unit)} $label"

    internal fun cleanupStalePartFiles(context: Context, activeFiles: Set<File> = emptySet()): Int =
        cleanupStalePartFiles(defaultDownloadDir(context), activeFiles)

    internal fun cleanupStalePartFiles(dir: File, activeFiles: Set<File> = emptySet()): Int {
        if (!dir.isDirectory) return 0
        val activePaths = activeFiles.mapTo(HashSet(activeFiles.size), ::normalizeFile)
        val entries = try {
            dir.listFiles().orEmpty()
        } catch (e: SecurityException) {
            AppLogger.warn("Download", "无法列举下载目录残片 (${e.javaClass.simpleName})")
            return 0
        }
        var deleted = 0
        for (file in entries) {
            try {
                if (!file.isFile) continue
                val name = file.name
                if (!name.startsWith("audio-", ignoreCase = true) || !name.endsWith(".part", ignoreCase = true)) continue
                if (normalizeFile(file) in activePaths) continue
                if (file.delete()) deleted++
            } catch (e: SecurityException) {
                AppLogger.warn("Download", "清理下载残片失败 (${e.javaClass.simpleName})")
            } catch (e: IOException) {
                AppLogger.warn("Download", "清理下载残片失败 (${e.javaClass.simpleName})")
            }
        }
        return deleted
    }

    private fun normalizeFile(file: File): File = try {
        file.canonicalFile
    } catch (_: IOException) {
        file.absoluteFile
    }

    internal fun openOutputTarget(
        context: Context, treeUriString: String, baseFileName: String, ext: String, mimeType: String,
    ): DownloadOutputTarget {
        val base = sanitizeFileName(baseFileName)
        return if (treeUriString.isBlank()) openLocalTarget(context, base, ext)
        else openTreeTarget(context, treeUriString, "$base.$ext", mimeType)
    }

    private fun openLocalTarget(context: Context, baseFileName: String, ext: String): DownloadOutputTarget {
        val dir = defaultDownloadDir(context)
        try {
            if (!dir.isDirectory && !dir.mkdirs() && !dir.isDirectory) {
                throw IOException("无法创建应用专属下载目录")
            }
            return LocalOutputTarget(File.createTempFile("audio-", ".part", dir), baseFileName, ext)
        } catch (e: IOException) {
            throw DownloadStorageException("无法写入应用专属下载目录，请检查可用空间", e)
        } catch (e: SecurityException) {
            throw DownloadStorageException("没有权限写入应用专属下载目录", e)
        }
    }

    private fun openTreeTarget(context: Context, treeUriString: String, fileName: String, mimeType: String): DownloadOutputTarget {
        if (!hasTreePermission(context, treeUriString)) {
            throw DownloadStorageException("下载目录授权已失效，请在设置中重新选择目录")
        }
        val resolver = context.contentResolver
        val treeUri = Uri.parse(treeUriString)
        return try {
            val parent = DocumentsContract.buildDocumentUriUsingTree(treeUri, DocumentsContract.getTreeDocumentId(treeUri))
            val document = DocumentsContract.createDocument(resolver, parent, mimeType, fileName)
                ?: throw IOException("文档提供器未返回新文件")
            TreeOutputTarget(resolver, document, fileName)
        } catch (e: Exception) {
            throw DownloadStorageException("无法在所选目录创建下载文件，请检查授权及可用空间", e)
        }
    }

    private fun localFile(path: String): File = if (path.startsWith("file:")) File(URI.create(path)) else File(path)

    private val invalidFileChars = Regex("[\\\\/:*?\"<>|\\x00-\\x1f]")
    private val whitespace = Regex("[\\s\\p{Z}]+")
    private val audioTypes = mapOf(
        "flac" to "audio/flac", "mp3" to "audio/mpeg", "m4a" to "audio/mp4", "ogg" to "audio/ogg",
        "opus" to "audio/opus", "wav" to "audio/wav", "aac" to "audio/aac",
    )
}

internal interface DownloadOutputTarget {
    fun openStream(): OutputStream
    fun commit(): CommittedDownload
    fun abort()
}

internal data class CommittedDownload(val localUri: String, val fileName: String)

internal class DownloadStorageException(message: String, cause: Throwable? = null) : IOException(message, cause)

private class LocalOutputTarget(
    private val partial: File,
    private val baseFileName: String,
    private val ext: String,
) : DownloadOutputTarget {
    private var committed: File? = null

    override fun openStream(): OutputStream = partial.outputStream()

    override fun commit(): CommittedDownload = synchronized(installLock) {
        val base = baseFileName.take(75).dropLastWhile { it.isHighSurrogate() }.trimEnd(' ', '.')
        val dir = partial.parentFile
        var target = File(dir, "$base.$ext")
        while (target.exists()) {
            val suffix = UUID.randomUUID().toString().take(8)
            target = File(dir, "$base ($suffix).$ext")
        }
        if (!partial.renameTo(target)) throw DownloadStorageException("无法保存下载文件，请检查可用空间")
        committed = target
        CommittedDownload(target.absolutePath, target.name)
    }

    override fun abort() {
        fileOperation("清理下载残片") {
            val file = committed ?: partial
            if (file.exists() && !file.delete()) throw IOException("无法删除下载残片")
            true
        }
    }

    private companion object {
        val installLock = Any()
    }
}

private class TreeOutputTarget(
    private val resolver: ContentResolver,
    private val uri: Uri,
    private val requestedName: String,
) : DownloadOutputTarget {
    override fun openStream(): OutputStream = resolver.openOutputStream(uri, "w")
        ?: throw DownloadStorageException("无法写入所选下载目录")

    override fun commit(): CommittedDownload {
        val actualName = try {
            val columns = arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            resolver.query(uri, columns, null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
        } catch (e: RuntimeException) {
            AppLogger.warn("Download", "无法读取下载文件名 (${e.javaClass.simpleName})")
            null
        }
        return CommittedDownload(uri.toString(), actualName ?: requestedName)
    }

    override fun abort() {
        fileOperation("清理下载残片") {
            if (!DocumentsContract.deleteDocument(resolver, uri)) throw IOException("提供器无法删除下载残片")
            true
        }
    }
}

private inline fun fileOperation(action: String, block: () -> Boolean): Boolean = try {
    block()
} catch (e: IOException) {
    AppLogger.warn("Download", "$action 失败 (${e.javaClass.simpleName})")
    false
} catch (e: RuntimeException) {
    AppLogger.warn("Download", "$action 失败 (${e.javaClass.simpleName})")
    false
}
