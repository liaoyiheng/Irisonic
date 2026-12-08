package cn.toside.music.liquid.data.prefs

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.floatPreferencesKey
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.AudioQuality
import cn.toside.music.liquid.data.model.DesktopLyricConfig
import cn.toside.music.liquid.data.model.LibraryPin
import cn.toside.music.liquid.data.model.MAX_LIBRARY_PINS
import cn.toside.music.liquid.data.model.MaterialStyle
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.data.model.PlaylistFolder
import cn.toside.music.liquid.data.model.SongTransitionMode
import cn.toside.music.liquid.data.model.ThemeMode
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.player.dsp.AudioEffectSettings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

private val settingsJson = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
}

fun encodeAudioEffectSettings(settings: AudioEffectSettings): String =
    settingsJson.encodeToString(AudioEffectSettings.serializer(), settings.normalized())

fun decodeAudioEffectSettings(raw: String?): AudioEffectSettings =
    decodeAudioEffectSettings(raw, onMalformed = {})

private fun decodeAudioEffectSettings(raw: String?, onMalformed: (IllegalArgumentException) -> Unit): AudioEffectSettings {
    if (raw.isNullOrBlank()) return AudioEffectSettings()
    val decoded = try {
        settingsJson.decodeFromString(AudioEffectSettings.serializer(), raw)
    } catch (error: IllegalArgumentException) {
        onMalformed(error)
        return AudioEffectSettings()
    }
    return decoded.normalized()
}

fun encodeLibraryPins(pins: List<LibraryPin>): String = settingsJson.encodeToString(pins.normalizedPins())

fun decodeLibraryPins(raw: String?): List<LibraryPin> =
    decodeLibraryList<LibraryPin>(raw, "资料库置顶").normalizedPins()

fun encodePlaylistFolders(folders: List<PlaylistFolder>): String =
    settingsJson.encodeToString(folders.normalizedFolders())

fun decodePlaylistFolders(raw: String?): List<PlaylistFolder> =
    decodeLibraryList<PlaylistFolder>(raw, "歌单文件夹").normalizedFolders()

private fun List<LibraryPin>.normalizedPins(): List<LibraryPin> = distinctBy { it.id }.take(MAX_LIBRARY_PINS)

private fun List<PlaylistFolder>.normalizedFolders(): List<PlaylistFolder> {
    val assignedPlaylists = mutableSetOf<String>()
    return filter { it.name.isNotBlank() }.distinctBy { it.id }.map { folder ->
        folder.copy(playlistIds = folder.playlistIds.filter(assignedPlaylists::add))
    }
}

private inline fun <reified T> decodeLibraryList(raw: String?, label: String): List<T> {
    if (raw.isNullOrBlank()) return emptyList()
    return try {
        settingsJson.decodeFromString<List<T>>(raw)
    } catch (error: IllegalArgumentException) {
        AppLogger.warn("SettingsStore", "$label JSON 无效，已使用空列表 (${error.javaClass.simpleName})")
        emptyList()
    }
}

private val Context.dataStore: DataStore<Preferences> by preferencesDataStore(name = "lx_liquid_settings")

class SettingsStore(private val context: Context) {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private object Keys {
        val THEME_MODE = stringPreferencesKey("theme_mode")
        val MATERIAL_STYLE = stringPreferencesKey("material_style")
        val QUALITY = stringPreferencesKey("preferred_quality")
        val PLAY_MODE = stringPreferencesKey("play_mode")
        val AUTO_FALLBACK = booleanPreferencesKey("auto_fallback")
        val CACHE_MAX_MB = intPreferencesKey("cache_max_mb")
        val LYRIC_TRANS = booleanPreferencesKey("lyric_trans")
        val LYRIC_ROMA = booleanPreferencesKey("lyric_roma")
        val LYRIC_FONT_SIZE = floatPreferencesKey("lyric_font_size_sp")
        val SHOW_ALBUM = booleanPreferencesKey("show_album")
        val SHOW_DURATION = booleanPreferencesKey("show_duration")
        val ADD_TO_TOP = booleanPreferencesKey("add_to_top")
        val SEARCH_HISTORY = booleanPreferencesKey("search_history")
        val HOT_SEARCH = booleanPreferencesKey("hot_search")
        val SEARCH_TIPS = booleanPreferencesKey("search_tips")
        val PAUSE_NOISY = booleanPreferencesKey("pause_noisy")
        val LOCK_SCREEN_ENABLED = booleanPreferencesKey("lock_screen_enabled")
        val NOTIFICATION_SHOW_LYRIC = booleanPreferencesKey("notification_show_lyric")
        val STATUS_BAR_LYRIC_ENABLED = booleanPreferencesKey("status_bar_lyric_enabled")
        val ACTIVE_API_ID = stringPreferencesKey("active_user_api_id")
        val SYNC_ENABLED = booleanPreferencesKey("sync_enabled")
        val SYNC_URL = stringPreferencesKey("sync_url")
        val SYNC_CODE = stringPreferencesKey("sync_code")
        val SYNC_CLIENT_KEY_JSON = stringPreferencesKey("sync_client_key_json")
        val DL_ENABLED = booleanPreferencesKey("dl_enabled")
        val DL_LOCKED = booleanPreferencesKey("dl_locked")
        val DL_TRANS = booleanPreferencesKey("dl_trans")
        val DL_ROMA = booleanPreferencesKey("dl_roma")
        val DL_SHOW_BG = booleanPreferencesKey("dl_show_bg")
        val DL_FONT = floatPreferencesKey("dl_font")
        val DL_OPACITY = floatPreferencesKey("dl_opacity")
        val DL_ACTIVE_COLOR = stringPreferencesKey("dl_active_color_v2")
        val DL_INACTIVE_COLOR = stringPreferencesKey("dl_inactive_color_v2")
        val DL_POS_Y = floatPreferencesKey("dl_pos_y")
        val AUDIO_EFFECT_JSON = stringPreferencesKey("audio_effect_json")
        val TRANSITION_MODE = stringPreferencesKey("transition_mode")
        val CROSSFADE_SECONDS = intPreferencesKey("crossfade_seconds")
        val LIBRARY_PINS_JSON = stringPreferencesKey("library_pins_json")
        val PLAYLIST_FOLDERS_JSON = stringPreferencesKey("playlist_folders_json")
        val DOWNLOAD_DIR_URI = stringPreferencesKey("download_dir_uri")
        val DOWNLOAD_DIR_LABEL = stringPreferencesKey("download_dir_label")
        val DOWNLOAD_QUALITY = stringPreferencesKey("download_quality")
        val PREFER_LOCAL_DOWNLOAD = booleanPreferencesKey("prefer_local_download")
    }

    val settings: StateFlow<AppSettings> = context.dataStore.data
        .map(::readSettings)
        .stateIn(scope, SharingStarted.Eagerly, AppSettings())

    private fun readSettings(p: Preferences): AppSettings = AppSettings(
        themeMode = p[Keys.THEME_MODE]?.let { runCatching { ThemeMode.valueOf(it) }.getOrNull() } ?: ThemeMode.LIGHT,
        materialStyle = p[Keys.MATERIAL_STYLE]?.let { runCatching { MaterialStyle.valueOf(it) }.getOrNull() } ?: MaterialStyle.LIQUID_GLASS,
        preferredQuality = p[Keys.QUALITY]?.let { AudioQuality.fromKey(it) } ?: AudioQuality.FLAC,
        playMode = p[Keys.PLAY_MODE]?.let { runCatching { PlayMode.valueOf(it) }.getOrNull() } ?: PlayMode.ORDER,
        autoFallbackSource = p[Keys.AUTO_FALLBACK] ?: true,
        audioCacheMaxMb = p[Keys.CACHE_MAX_MB] ?: 512,
        showLyricTranslation = p[Keys.LYRIC_TRANS] ?: true,
        showLyricRoma = p[Keys.LYRIC_ROMA] ?: false,
        lyricFontSizeSp = (p[Keys.LYRIC_FONT_SIZE] ?: 22f).coerceIn(16f, 30f),
        showAlbumName = p[Keys.SHOW_ALBUM] ?: true,
        showTrackDuration = p[Keys.SHOW_DURATION] ?: true,
        addMusicToTop = p[Keys.ADD_TO_TOP] ?: false,
        enableSearchHistory = p[Keys.SEARCH_HISTORY] ?: true,
        enableHotSearch = p[Keys.HOT_SEARCH] ?: true,
        enableSearchTips = p[Keys.SEARCH_TIPS] ?: true,
        pauseOnNoisy = p[Keys.PAUSE_NOISY] ?: true,
        lockScreenEnabled = p[Keys.LOCK_SCREEN_ENABLED] ?: true,
        notificationShowLyric = p[Keys.NOTIFICATION_SHOW_LYRIC] ?: false,
        statusBarLyricEnabled = p[Keys.STATUS_BAR_LYRIC_ENABLED] ?: false,
        activeUserApiId = p[Keys.ACTIVE_API_ID]?.takeIf { it.isNotBlank() },
        syncEnabled = p[Keys.SYNC_ENABLED] ?: false,
        syncServerUrl = p[Keys.SYNC_URL] ?: "",
        syncAuthCode = p[Keys.SYNC_CODE] ?: "",
        desktopLyric = DesktopLyricConfig(
            enabled = p[Keys.DL_ENABLED] ?: false,
            locked = p[Keys.DL_LOCKED] ?: false,
            showTranslation = p[Keys.DL_TRANS] ?: true,
            showRoma = p[Keys.DL_ROMA] ?: false,
            showBackground = p[Keys.DL_SHOW_BG] ?: false,
            fontSizeSp = (p[Keys.DL_FONT] ?: 17f).coerceIn(13f, 26f),
            opacity = p[Keys.DL_OPACITY] ?: 0.96f,
            activeColorHex = p[Keys.DL_ACTIVE_COLOR] ?: "#FFFFFF",
            inactiveColorHex = p[Keys.DL_INACTIVE_COLOR] ?: "#D9FFFFFF",
            posYFraction = p[Keys.DL_POS_Y] ?: 0.08f,
        ),
        audioEffect = decodeAudioEffectSettings(p[Keys.AUDIO_EFFECT_JSON]) { error ->
            AppLogger.warn("SettingsStore", "音效设置 JSON 无效，已使用默认值 (${error.javaClass.simpleName})")
        },
        transitionMode = SongTransitionMode.entries.firstOrNull { it.name == p[Keys.TRANSITION_MODE] }
            ?: SongTransitionMode.OFF,
        crossfadeSeconds = p[Keys.CROSSFADE_SECONDS] ?: 4,
        libraryPins = decodeLibraryPins(p[Keys.LIBRARY_PINS_JSON]),
        playlistFolders = decodePlaylistFolders(p[Keys.PLAYLIST_FOLDERS_JSON]),
        downloadDirUri = p[Keys.DOWNLOAD_DIR_URI].orEmpty(),
        downloadDirLabel = p[Keys.DOWNLOAD_DIR_LABEL].orEmpty(),
        downloadQuality = p[Keys.DOWNLOAD_QUALITY]?.let(AudioQuality::fromKey) ?: AudioQuality.FLAC,
        preferLocalDownload = p[Keys.PREFER_LOCAL_DOWNLOAD] ?: true,
    )

    suspend fun update(transform: (AppSettings) -> AppSettings) {
        context.dataStore.edit { p ->
            val next = transform(readSettings(p))
            p[Keys.THEME_MODE] = next.themeMode.name
            p[Keys.MATERIAL_STYLE] = next.materialStyle.name
            p[Keys.QUALITY] = next.preferredQuality.key
            p[Keys.PLAY_MODE] = next.playMode.name
            p[Keys.AUTO_FALLBACK] = next.autoFallbackSource
            p[Keys.CACHE_MAX_MB] = next.audioCacheMaxMb
            p[Keys.LYRIC_TRANS] = next.showLyricTranslation
            p[Keys.LYRIC_ROMA] = next.showLyricRoma
            p[Keys.LYRIC_FONT_SIZE] = next.lyricFontSizeSp.coerceIn(16f, 30f)
            p[Keys.SHOW_ALBUM] = next.showAlbumName
            p[Keys.SHOW_DURATION] = next.showTrackDuration
            p[Keys.ADD_TO_TOP] = next.addMusicToTop
            p[Keys.SEARCH_HISTORY] = next.enableSearchHistory
            p[Keys.HOT_SEARCH] = next.enableHotSearch
            p[Keys.SEARCH_TIPS] = next.enableSearchTips
            p[Keys.PAUSE_NOISY] = next.pauseOnNoisy
            p[Keys.LOCK_SCREEN_ENABLED] = next.lockScreenEnabled
            p[Keys.NOTIFICATION_SHOW_LYRIC] = next.notificationShowLyric
            p[Keys.STATUS_BAR_LYRIC_ENABLED] = next.statusBarLyricEnabled
            p[Keys.ACTIVE_API_ID] = next.activeUserApiId.orEmpty()
            p[Keys.SYNC_ENABLED] = next.syncEnabled
            p[Keys.SYNC_URL] = next.syncServerUrl
            p[Keys.SYNC_CODE] = next.syncAuthCode
            p[Keys.DL_ENABLED] = next.desktopLyric.enabled
            p[Keys.DL_LOCKED] = next.desktopLyric.locked
            p[Keys.DL_TRANS] = next.desktopLyric.showTranslation
            p[Keys.DL_ROMA] = next.desktopLyric.showRoma
            p[Keys.DL_SHOW_BG] = next.desktopLyric.showBackground
            p[Keys.DL_FONT] = next.desktopLyric.fontSizeSp.coerceIn(13f, 26f)
            p[Keys.DL_OPACITY] = next.desktopLyric.opacity
            p[Keys.DL_ACTIVE_COLOR] = next.desktopLyric.activeColorHex
            p[Keys.DL_INACTIVE_COLOR] = next.desktopLyric.inactiveColorHex
            p[Keys.DL_POS_Y] = next.desktopLyric.posYFraction
            p[Keys.AUDIO_EFFECT_JSON] = encodeAudioEffectSettings(next.audioEffect)
            p[Keys.TRANSITION_MODE] = next.transitionMode.name
            p[Keys.CROSSFADE_SECONDS] = next.crossfadeSeconds
            p[Keys.LIBRARY_PINS_JSON] = encodeLibraryPins(next.libraryPins)
            p[Keys.PLAYLIST_FOLDERS_JSON] = encodePlaylistFolders(next.playlistFolders)
            p[Keys.DOWNLOAD_DIR_URI] = next.downloadDirUri
            p[Keys.DOWNLOAD_DIR_LABEL] = next.downloadDirLabel
            p[Keys.DOWNLOAD_QUALITY] = next.downloadQuality.key
            p[Keys.PREFER_LOCAL_DOWNLOAD] = next.preferLocalDownload
        }
    }

    suspend fun getSyncKeyInfoJson(): String? = context.dataStore.data.map { it[Keys.SYNC_CLIENT_KEY_JSON] }
        .stateIn(scope).value

    suspend fun saveSyncKeyInfoJson(json: String) {
        context.dataStore.edit { it[Keys.SYNC_CLIENT_KEY_JSON] = json }
    }
}
