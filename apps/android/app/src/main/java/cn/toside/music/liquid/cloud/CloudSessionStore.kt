package cn.toside.music.liquid.cloud

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.util.Base64
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import java.io.ByteArrayOutputStream
import java.util.UUID

private val Context.cloudSessionDataStore: DataStore<Preferences> by preferencesDataStore(
    name = "irisonic_cloud_session",
)

data class CloudSessionSnapshot(
    val serverUrl: String = DEFAULT_CLOUD_SERVER_URL,
    val deviceId: String = "",
    val accessToken: String = "",
    val refreshToken: String = "",
    val user: CloudUser? = null,
    val syncCursor: Long = 0L,
    val lastSyncedAt: Long = 0L,
    val initialMergeCompleted: Boolean = false,
    val snapshotHashes: Map<String, String> = emptyMap(),
) {
    val isLoggedIn: Boolean get() = accessToken.isNotBlank() && refreshToken.isNotBlank()
}

class CloudSessionStore(private val context: Context) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private object Keys {
        val SERVER_URL = stringPreferencesKey("cloud_server_url")
        val DEVICE_ID = stringPreferencesKey("cloud_device_id")
        val ACCESS_TOKEN = stringPreferencesKey("cloud_access_token")
        val REFRESH_TOKEN = stringPreferencesKey("cloud_refresh_token")
        val USER_JSON = stringPreferencesKey("cloud_user_json")
        val SYNC_CURSOR = longPreferencesKey("cloud_sync_cursor")
        val LAST_SYNCED_AT = longPreferencesKey("cloud_last_synced_at")
        val MERGE_COMPLETED = booleanPreferencesKey("cloud_merge_completed")
        val SNAPSHOT_HASHES = stringPreferencesKey("cloud_snapshot_hashes")
    }

    private val _session = MutableStateFlow(CloudSessionSnapshot())
    val session: StateFlow<CloudSessionSnapshot> = _session.asStateFlow()

    init {
        scope.launch {
            context.cloudSessionDataStore.data.map(::decodePrefs).collect { _session.value = it }
        }
    }

    suspend fun ensureLoaded(): CloudSessionSnapshot {
        val loaded = decodePrefs(context.cloudSessionDataStore.data.first())
        val ensured = if (loaded.deviceId.isBlank()) {
            val newId = generateDeviceId()
            context.cloudSessionDataStore.edit { it[Keys.DEVICE_ID] = newId }
            loaded.copy(deviceId = newId)
        } else {
            loaded
        }
        _session.value = ensured
        return ensured
    }

    suspend fun getOrCreateDeviceId(): String {
        val existing = _session.value.deviceId
        if (existing.isNotBlank()) return existing
        return ensureLoaded().deviceId
    }

    suspend fun saveServerUrl(url: String) {
        val normalized = normalizeCloudServerUrl(url)
        context.cloudSessionDataStore.edit { it[Keys.SERVER_URL] = normalized }
        _session.value = _session.value.copy(serverUrl = normalized)
    }

    suspend fun saveAuth(
        serverUrl: String,
        accessToken: String,
        refreshToken: String,
        user: CloudUser,
    ) {
        val normalized = normalizeCloudServerUrl(serverUrl)
        val deviceId = getOrCreateDeviceId()
        context.cloudSessionDataStore.edit { prefs ->
            prefs[Keys.SERVER_URL] = normalized
            prefs[Keys.DEVICE_ID] = deviceId
            prefs[Keys.ACCESS_TOKEN] = accessToken
            prefs[Keys.REFRESH_TOKEN] = refreshToken
            prefs[Keys.USER_JSON] = user.toStoredJson()
            prefs[Keys.SYNC_CURSOR] = 0L
            prefs[Keys.LAST_SYNCED_AT] = 0L
            prefs[Keys.MERGE_COMPLETED] = false
            prefs[Keys.SNAPSHOT_HASHES] = "{}"
        }
        _session.value = _session.value.copy(
            serverUrl = normalized,
            deviceId = deviceId,
            accessToken = accessToken,
            refreshToken = refreshToken,
            user = user,
            syncCursor = 0L,
            lastSyncedAt = 0L,
            initialMergeCompleted = false,
            snapshotHashes = emptyMap(),
        )
    }

    suspend fun updateTokens(accessToken: String, refreshToken: String, user: CloudUser?) {
        val effectiveUser = user ?: _session.value.user
        context.cloudSessionDataStore.edit { prefs ->
            prefs[Keys.ACCESS_TOKEN] = accessToken
            prefs[Keys.REFRESH_TOKEN] = refreshToken
            if (effectiveUser != null) prefs[Keys.USER_JSON] = effectiveUser.toStoredJson()
        }
        _session.value = _session.value.copy(
            accessToken = accessToken,
            refreshToken = refreshToken,
            user = effectiveUser,
        )
    }

    suspend fun updateUser(user: CloudUser) {
        context.cloudSessionDataStore.edit { it[Keys.USER_JSON] = user.toStoredJson() }
        _session.value = _session.value.copy(user = user)
    }

    suspend fun saveSyncState(
        cursor: Long,
        syncedAt: Long,
        snapshotHashes: Map<String, String>,
        mergeCompleted: Boolean? = null,
    ) {
        val encoded = cloudJson.encodeToString(snapshotHashes)
        val nextMergeCompleted = mergeCompleted ?: _session.value.initialMergeCompleted
        context.cloudSessionDataStore.edit { prefs ->
            prefs[Keys.SYNC_CURSOR] = cursor
            prefs[Keys.LAST_SYNCED_AT] = syncedAt
            prefs[Keys.SNAPSHOT_HASHES] = encoded
            prefs[Keys.MERGE_COMPLETED] = nextMergeCompleted
        }
        _session.value = _session.value.copy(
            syncCursor = cursor,
            lastSyncedAt = syncedAt,
            snapshotHashes = snapshotHashes,
            initialMergeCompleted = nextMergeCompleted,
        )
    }

    suspend fun clearAuth() {
        val preservedUrl = _session.value.serverUrl
        val preservedDevice = _session.value.deviceId
        context.cloudSessionDataStore.edit { prefs ->
            prefs.remove(Keys.ACCESS_TOKEN)
            prefs.remove(Keys.REFRESH_TOKEN)
            prefs.remove(Keys.USER_JSON)
            prefs[Keys.SYNC_CURSOR] = 0L
            prefs[Keys.LAST_SYNCED_AT] = 0L
            prefs[Keys.MERGE_COMPLETED] = false
            prefs[Keys.SNAPSHOT_HASHES] = "{}"
        }
        _session.value = CloudSessionSnapshot(
            serverUrl = preservedUrl,
            deviceId = preservedDevice,
        )
    }

    private fun decodePrefs(prefs: Preferences): CloudSessionSnapshot {
        val serverUrl = normalizeCloudServerUrl(prefs[Keys.SERVER_URL].orEmpty())
        val user = parseStoredCloudUser(prefs[Keys.USER_JSON].orEmpty(), serverUrl)
        val hashes = prefs[Keys.SNAPSHOT_HASHES]?.takeIf { it.isNotBlank() }?.let { raw ->
            runCatching { cloudJson.decodeFromString<Map<String, String>>(raw) }.getOrNull()
        }.orEmpty()
        return CloudSessionSnapshot(
            serverUrl = serverUrl,
            deviceId = prefs[Keys.DEVICE_ID].orEmpty(),
            accessToken = prefs[Keys.ACCESS_TOKEN].orEmpty(),
            refreshToken = prefs[Keys.REFRESH_TOKEN].orEmpty(),
            user = user,
            syncCursor = prefs[Keys.SYNC_CURSOR] ?: 0L,
            lastSyncedAt = prefs[Keys.LAST_SYNCED_AT] ?: 0L,
            initialMergeCompleted = prefs[Keys.MERGE_COMPLETED] ?: false,
            snapshotHashes = hashes,
        )
    }

    private fun generateDeviceId(): String =
        "android-${UUID.randomUUID().toString().replace("-", "").take(16)}"
}

fun currentAndroidDeviceName(): String {
    val manufacturer = Build.MANUFACTURER?.trim().orEmpty()
    val model = Build.MODEL?.trim().orEmpty()
    return when {
        model.isBlank() && manufacturer.isBlank() -> "Android"
        manufacturer.isBlank() -> model
        model.startsWith(manufacturer, ignoreCase = true) -> model
        else -> "${manufacturer.replaceFirstChar { it.uppercaseChar() }} $model"
    }
}

internal suspend fun encodeAvatarUriToBase64Png(context: Context, uri: Uri): String =
    withContext(Dispatchers.IO) {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        val stream = context.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("无法读取所选图片")
        stream.use { BitmapFactory.decodeStream(it, null, bounds) }

        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw IllegalStateException("图片格式无效")
        }

        val sampleSize = computeSampleSize(bounds.outWidth, bounds.outHeight, targetPx = 512)
        val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val decoded = context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, decodeOpts)
        } ?: throw IllegalStateException("图片解码失败")

        val side = minOf(decoded.width, decoded.height)
        val offsetX = (decoded.width - side) / 2
        val offsetY = (decoded.height - side) / 2
        val cropped = Bitmap.createBitmap(decoded, offsetX, offsetY, side, side)
        if (cropped !== decoded) decoded.recycle()

        val scaled = if (side == 256) cropped else Bitmap.createScaledBitmap(cropped, 256, 256, true)
        if (scaled !== cropped) cropped.recycle()

        try {
            val out = ByteArrayOutputStream()
            check(scaled.compress(Bitmap.CompressFormat.PNG, 100, out)) { "头像编码失败" }
            Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
        } finally {
            scaled.recycle()
        }
    }

private fun computeSampleSize(width: Int, height: Int, targetPx: Int): Int {
    var sample = 1
    var w = width
    var h = height
    while (w / 2 >= targetPx && h / 2 >= targetPx) {
        w /= 2
        h /= 2
        sample *= 2
    }
    return sample
}
