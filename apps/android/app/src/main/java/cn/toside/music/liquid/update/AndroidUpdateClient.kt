package cn.toside.music.liquid.update

import android.content.Context
import android.os.Build
import androidx.core.content.pm.PackageInfoCompat
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

private const val MANIFEST_URL = "https://irisonic.novelver.xyz/api/v1/updates/android"
private const val UPDATE_CACHE_DIR = "android-updates"

internal fun verifiedAndroidUpdateApk(context: Context): File =
    File(File(context.cacheDir, UPDATE_CACHE_DIR), "irisonic-update.apk")

private const val MAX_MANIFEST_BYTES = 256L * 1024
private val apkFilename = Regex("[A-Za-z0-9][A-Za-z0-9._-]*\\.apk")
private val sha256Hex = Regex("[0-9a-fA-F]{64}")

@Serializable
private data class UpdateManifest(
    val version: String,
    val version_code: Long,
    val notes: String,
    val packages: List<AndroidUpdatePackage>,
)

@Serializable
internal data class AndroidUpdatePackage(
    val arch: String,
    val filename: String,
    val size: Long,
    val sha256: String,
)

internal data class AndroidUpdate(
    val version: String,
    val versionCode: Long,
    val notes: String,
    val apk: AndroidUpdatePackage,
)

internal sealed interface AndroidUpdateCheck {
    data object Unpublished : AndroidUpdateCheck
    data object UpToDate : AndroidUpdateCheck
    data object UnsupportedAbi : AndroidUpdateCheck
    data class Available(val update: AndroidUpdate) : AndroidUpdateCheck
}

internal class AndroidUpdateException(message: String) : IOException(message)

internal object AndroidUpdateClient {
    private val json = Json { ignoreUnknownKeys = true }
    private val http = OkHttpClient.Builder()
        .followRedirects(false)
        .followSslRedirects(false)
        .build()

    suspend fun check(context: Context): AndroidUpdateCheck = withContext(Dispatchers.IO) {
        fetch(MANIFEST_URL, 20).use { response ->
            if (response.code == 404) return@withContext AndroidUpdateCheck.Unpublished
            val source = response.requireBody().source()
            if (source.request(MAX_MANIFEST_BYTES + 1)) invalidManifest()
            val manifest = try {
                json.decodeFromString<UpdateManifest>(source.readUtf8())
            } catch (_: SerializationException) {
                invalidManifest()
            }
            if (manifest.version.isBlank() || manifest.version_code <= 0 || manifest.packages.isEmpty()) {
                invalidManifest()
            }
            val installed = context.packageManager.getPackageInfo(context.packageName, 0)
            if (manifest.version_code <= PackageInfoCompat.getLongVersionCode(installed)) {
                return@withContext AndroidUpdateCheck.UpToDate
            }
            val apk = (Build.SUPPORTED_ABIS.toList() + "universal")
                .firstNotNullOfOrNull { abi -> manifest.packages.firstOrNull { it.arch == abi } }
                ?: return@withContext AndroidUpdateCheck.UnsupportedAbi
            if (!apkFilename.matches(apk.filename) || apk.size <= 0 || !sha256Hex.matches(apk.sha256)) {
                invalidManifest()
            }
            AndroidUpdateCheck.Available(AndroidUpdate(manifest.version, manifest.version_code, manifest.notes, apk))
        }
    }

    suspend fun download(context: Context, update: AndroidUpdate): Unit = withContext(Dispatchers.IO) {
        val verifiedApk = verifiedAndroidUpdateApk(context)
        val directory = requireNotNull(verifiedApk.parentFile)
        if (!directory.mkdirs() && !directory.isDirectory) {
            throw AndroidUpdateException("无法创建更新缓存目录。")
        }
        val partial = File.createTempFile("irisonic-", ".apk", context.cacheDir)
        try {
            downloadAndVerify(update.apk, partial)
            verifyApkIdentity(context, partial, update.versionCode)
            currentCoroutineContext().ensureActive()
            if (!partial.renameTo(verifiedApk)) throw AndroidUpdateException("无法保存更新安装包。")
        } finally {
            partial.delete()
        }
    }

    private suspend fun downloadAndVerify(apk: AndroidUpdatePackage, file: File) {
        val coroutineContext = currentCoroutineContext()
        val digest = MessageDigest.getInstance("SHA-256")
        var size = 0L
        fetch("$MANIFEST_URL/packages/${apk.filename}", 600).use { response ->
            val body = response.requireBody()
            val contentLength = body.contentLength()
            if (contentLength >= 0 && contentLength != apk.size) invalidApk()
            body.byteStream().use { input ->
                file.outputStream().buffered().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        coroutineContext.ensureActive()
                        val count = input.read(buffer)
                        if (count == -1) break
                        if (count > apk.size - size) invalidApk()
                        output.write(buffer, 0, count)
                        digest.update(buffer, 0, count)
                        size += count
                    }
                }
            }
        }
        val checksum = digest.digest().joinToString("") { "%02x".format(it) }
        if (size != apk.size || !checksum.equals(apk.sha256, ignoreCase = true)) invalidApk()
    }

    private fun verifyApkIdentity(context: Context, file: File, versionCode: Long) {
        val info = context.packageManager.getPackageArchiveInfo(file.absolutePath, 0)
        if (info == null || info.packageName != context.packageName ||
            PackageInfoCompat.getLongVersionCode(info) != versionCode
        ) {
            throw AndroidUpdateException("安装包的应用或版本与更新信息不符。")
        }
    }

    private fun fetch(url: String, timeoutSeconds: Long): Response {
        val call = http.newCall(Request.Builder().url(url).build())
        call.timeout().timeout(timeoutSeconds, TimeUnit.SECONDS)
        return call.execute()
    }

    private fun Response.requireBody(): okhttp3.ResponseBody {
        if (!isSuccessful) throw AndroidUpdateException("更新服务请求失败（HTTP $code）。")
        return body ?: throw AndroidUpdateException("更新服务未返回内容。")
    }

    private fun invalidManifest(): Nothing = throw AndroidUpdateException("服务器返回的更新信息无效。")

    private fun invalidApk(): Nothing = throw AndroidUpdateException("安装包大小或 SHA-256 校验失败。")
}
