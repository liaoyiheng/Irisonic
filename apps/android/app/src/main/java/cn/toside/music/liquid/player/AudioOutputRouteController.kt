package cn.toside.music.liquid.player

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRoute2Info
import android.media.MediaRouter2
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner

enum class AudioOutputKind { BLUETOOTH, USB_AUDIO, WIRED_HEADSET, SPEAKER, OTHER }

@Immutable
data class AudioOutputDevice(
    val id: String,
    val name: String,
    val kind: AudioOutputKind,
    val isActive: Boolean = false,
)

@Immutable
data class AudioOutputState(
    val activeDevice: AudioOutputDevice,
    val connectedDevices: List<AudioOutputDevice>,
)

private const val TAG = "AudioOutputRoute"
private const val SPEAKER_ID = "builtin_speaker"
internal const val DEFAULT_SPEAKER_NAME = "本机扬声器"
private const val DEFAULT_BLUETOOTH_NAME = "蓝牙音频"
private const val DEFAULT_USB_NAME = "USB 音频"
private const val DEFAULT_WIRED_NAME = "有线耳机"
private const val DEFAULT_OTHER_NAME = "音频设备"

private fun AudioOutputKind.priorityRank(): Int = when (this) {
    AudioOutputKind.BLUETOOTH -> 0
    AudioOutputKind.USB_AUDIO -> 1
    AudioOutputKind.WIRED_HEADSET -> 2
    AudioOutputKind.OTHER -> 3
    AudioOutputKind.SPEAKER -> 4
}

internal fun sanitizeAudioOutputName(
    rawName: String?,
    kind: AudioOutputKind,
    deviceModel: String? = null,
): String {
    if (kind == AudioOutputKind.SPEAKER) return DEFAULT_SPEAKER_NAME
    val trimmed = rawName?.trim().orEmpty()
    val model = deviceModel?.trim().orEmpty()
    val matchesModel = model.isNotEmpty() && trimmed.equals(model, ignoreCase = true)
    if (kind == AudioOutputKind.WIRED_HEADSET && (trimmed.isEmpty() || matchesModel)) return DEFAULT_WIRED_NAME
    if (trimmed.isNotEmpty()) return trimmed
    return when (kind) {
        AudioOutputKind.BLUETOOTH -> DEFAULT_BLUETOOTH_NAME
        AudioOutputKind.USB_AUDIO -> DEFAULT_USB_NAME
        AudioOutputKind.WIRED_HEADSET -> DEFAULT_WIRED_NAME
        AudioOutputKind.SPEAKER -> DEFAULT_SPEAKER_NAME
        AudioOutputKind.OTHER -> DEFAULT_OTHER_NAME
    }
}

fun resolveAudioOutputState(candidates: List<AudioOutputDevice>): AudioOutputState {
    val deduped = LinkedHashMap<Pair<AudioOutputKind, String>, AudioOutputDevice>()
    for (raw in candidates) {
        val cleanName = sanitizeAudioOutputName(raw.name, raw.kind)
        val key = raw.kind to cleanName.lowercase()
        val existing = deduped[key]
        deduped[key] = existing?.copy(isActive = existing.isActive || raw.isActive) ?: raw.copy(name = cleanName)
    }
    if (deduped.values.none { it.kind == AudioOutputKind.SPEAKER }) {
        val speaker = AudioOutputDevice(SPEAKER_ID, DEFAULT_SPEAKER_NAME, AudioOutputKind.SPEAKER)
        deduped[AudioOutputKind.SPEAKER to DEFAULT_SPEAKER_NAME.lowercase()] = speaker
    }
    val sorted = deduped.values.sortedWith(compareBy<AudioOutputDevice>({ it.kind.priorityRank() }, { !it.isActive }))
    val chosen = sorted.firstOrNull { it.isActive } ?: sorted.first()
    val normalized = sorted.map { device ->
        device.copy(isActive = device.kind == chosen.kind && device.name.equals(chosen.name, ignoreCase = true))
    }
    return AudioOutputState(activeDevice = normalized.first { it.isActive }, connectedDevices = normalized)
}

@Composable
fun rememberAudioOutputState(): AudioOutputState {
    if (LocalInspectionMode.current) return remember { resolveAudioOutputState(emptyList()) }
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val audioManager = remember(context) {
        runCatching { context.getSystemService(AudioManager::class.java) }
            .onFailure { Log.w(TAG, "Unable to obtain AudioManager", it) }.getOrNull()
    }
    var state by remember(context, audioManager) { mutableStateOf(queryAudioOutputState(context, audioManager)) }

    DisposableEffect(context, audioManager, lifecycleOwner) {
        val refresh = { state = queryAudioOutputState(context, audioManager) }
        val deviceCallback = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) = refresh()
            override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) = refresh()
        }
        val audioRegistered = audioManager != null && runCatching {
            audioManager.registerAudioDeviceCallback(deviceCallback, Handler(Looper.getMainLooper()))
        }.onFailure { Log.w(TAG, "Failed to register AudioDeviceCallback", it) }.isSuccess
        val routerCleanup = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            registerMediaRouter2TransferListener(context, refresh)
        } else null
        val lifecycleObserver = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_RESUME) refresh() }
        lifecycleOwner.lifecycle.addObserver(lifecycleObserver)
        refresh()
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(lifecycleObserver)
            routerCleanup?.invoke()
            if (audioRegistered) {
                runCatching { audioManager?.unregisterAudioDeviceCallback(deviceCallback) }
                    .onFailure { Log.w(TAG, "Failed to unregister AudioDeviceCallback", it) }
            }
        }
    }
    return state
}

fun openAudioOutputSwitcher(context: Context): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return false
    return runCatching { MediaRouter2.getInstance(context).showSystemOutputSwitcher() }
        .onFailure { Log.w(TAG, "Unable to show system output switcher", it) }
        .getOrDefault(false)
}

fun openSystemVolumePanel(context: Context): Boolean {
    val primary = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) Intent(Settings.Panel.ACTION_VOLUME)
    else Intent(Settings.ACTION_SOUND_SETTINGS)
    return launchSettingsIntent(context, primary) || launchSettingsIntent(context, Intent(Settings.ACTION_SOUND_SETTINGS))
}

fun openBluetoothOutputSettings(context: Context): Boolean =
    launchSettingsIntent(context, Intent(Settings.ACTION_BLUETOOTH_SETTINGS)) ||
        launchSettingsIntent(context, Intent(Settings.ACTION_SOUND_SETTINGS))

private fun launchSettingsIntent(context: Context, intent: Intent): Boolean = runCatching {
    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    context.startActivity(intent)
}.onFailure { Log.w(TAG, "Unable to launch settings intent: ${intent.action}", it) }.isSuccess

private fun queryAudioOutputState(context: Context, audioManager: AudioManager?): AudioOutputState {
    val deviceModel = Build.MODEL
    val candidates = mutableListOf<AudioOutputDevice>()
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) readSelectedMediaRoute(context, deviceModel)?.let(candidates::add)
    val outputDevices = runCatching { audioManager?.getDevices(AudioManager.GET_DEVICES_OUTPUTS).orEmpty() }
        .onFailure { Log.w(TAG, "Unable to query audio output devices", it) }.getOrDefault(emptyArray())
    for (info in outputDevices) {
        val kind = mapAudioDeviceType(info.type) ?: continue
        val name = sanitizeAudioOutputName(info.productName?.toString(), kind, deviceModel)
        candidates += AudioOutputDevice(id = "audio:${info.id}", name = name, kind = kind)
    }
    return resolveAudioOutputState(candidates)
}

@RequiresApi(Build.VERSION_CODES.R)
private fun registerMediaRouter2TransferListener(context: Context, onChanged: () -> Unit): (() -> Unit)? {
    val router = runCatching { MediaRouter2.getInstance(context) }
        .onFailure { Log.w(TAG, "MediaRouter2 unavailable", it) }.getOrNull() ?: return null
    val callback = object : MediaRouter2.TransferCallback() {
        override fun onTransfer(oldController: MediaRouter2.RoutingController, newController: MediaRouter2.RoutingController) = onChanged()
        override fun onStop(controller: MediaRouter2.RoutingController) = onChanged()
    }
    val registered = runCatching { router.registerTransferCallback(ContextCompat.getMainExecutor(context), callback) }
        .onFailure { Log.w(TAG, "Failed to register MediaRouter2 TransferCallback", it) }.isSuccess
    if (!registered) return null
    return {
        runCatching { router.unregisterTransferCallback(callback) }
            .onFailure { Log.w(TAG, "Failed to unregister MediaRouter2 TransferCallback", it) }
    }
}

@RequiresApi(Build.VERSION_CODES.R)
private fun readSelectedMediaRoute(context: Context, deviceModel: String?): AudioOutputDevice? = runCatching {
    val route = MediaRouter2.getInstance(context).systemController.selectedRoutes.firstOrNull() ?: return@runCatching null
    val kind = mapMediaRouteType(route.type) ?: return@runCatching null
    val name = sanitizeAudioOutputName(route.name?.toString(), kind, deviceModel)
    AudioOutputDevice(id = "mr2:${route.id}", name = name, kind = kind, isActive = true)
}.onFailure { Log.w(TAG, "Unable to read MediaRouter2 selected route", it) }.getOrNull()

private fun mapAudioDeviceType(type: Int): AudioOutputKind? = when (type) {
    AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET,
    AudioDeviceInfo.TYPE_BLE_SPEAKER, AudioDeviceInfo.TYPE_HEARING_AID -> AudioOutputKind.BLUETOOTH
    AudioDeviceInfo.TYPE_USB_HEADSET, AudioDeviceInfo.TYPE_USB_DEVICE,
    AudioDeviceInfo.TYPE_USB_ACCESSORY -> AudioOutputKind.USB_AUDIO
    AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> AudioOutputKind.WIRED_HEADSET
    AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> AudioOutputKind.SPEAKER
    AudioDeviceInfo.TYPE_HDMI, AudioDeviceInfo.TYPE_HDMI_ARC, AudioDeviceInfo.TYPE_HDMI_EARC,
    AudioDeviceInfo.TYPE_LINE_ANALOG, AudioDeviceInfo.TYPE_LINE_DIGITAL, AudioDeviceInfo.TYPE_AUX_LINE -> AudioOutputKind.OTHER
    else -> null
}

@RequiresApi(Build.VERSION_CODES.R)
private fun mapMediaRouteType(type: Int): AudioOutputKind? = when (type) {
    MediaRoute2Info.TYPE_BLUETOOTH_A2DP, MediaRoute2Info.TYPE_BLE_HEADSET,
    MediaRoute2Info.TYPE_HEARING_AID -> AudioOutputKind.BLUETOOTH
    MediaRoute2Info.TYPE_USB_HEADSET, MediaRoute2Info.TYPE_USB_DEVICE,
    MediaRoute2Info.TYPE_USB_ACCESSORY -> AudioOutputKind.USB_AUDIO
    MediaRoute2Info.TYPE_WIRED_HEADSET, MediaRoute2Info.TYPE_WIRED_HEADPHONES -> AudioOutputKind.WIRED_HEADSET
    MediaRoute2Info.TYPE_BUILTIN_SPEAKER -> AudioOutputKind.SPEAKER
    MediaRoute2Info.TYPE_HDMI, MediaRoute2Info.TYPE_HDMI_ARC, MediaRoute2Info.TYPE_HDMI_EARC,
    MediaRoute2Info.TYPE_REMOTE_SPEAKER, MediaRoute2Info.TYPE_REMOTE_TV,
    MediaRoute2Info.TYPE_REMOTE_AUDIO_VIDEO_RECEIVER -> AudioOutputKind.OTHER
    else -> null
}
