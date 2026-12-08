package cn.toside.music.liquid.player.dsp

import android.content.Context
import android.content.Intent
import android.media.audiofx.AudioEffect
import androidx.annotation.MainThread
import androidx.media3.common.C
import cn.toside.music.liquid.engine.AppLogger

// Upper edges between adjacent ISO centers. The top band is capped at 20 kHz.
internal val DYNAMICS_BAND_CUTOFF_HZ = floatArrayOf(44f, 88f, 177f, 354f, 707f, 1414f, 2828f, 5657f, 11314f, 20000f)

private val bassContour = floatArrayOf(5.5f, 4.5f, 2.0f, -0.8f, 0f, 0f, 0f, 0f, 0f, 0f)
private val vocalContour = floatArrayOf(0f, 0f, -1.0f, -1.8f, -0.5f, 0.8f, 2.5f, 3.0f, 1.5f, 0.5f)
private val airContour = floatArrayOf(0f, 0f, 0f, -0.6f, -0.4f, 0f, 0.4f, 0.8f, 1.6f, 2.0f)

internal data class DynamicsProcessingPlan(
    val enabled: Boolean,
    val inputGainDb: Float,
    val bandGainsDb: List<Float>,
    val limiterThresholdDb: Float = -1.0f,
    val limiterAttackMs: Float = 1.5f,
    val limiterReleaseMs: Float = 80f,
    val limiterRatio: Float = 10f,
)

internal fun computeDynamicsPlan(settings: AudioEffectSettings): DynamicsProcessingPlan {
    val normalized = settings.normalized()
    if (!normalized.enabled) {
        return DynamicsProcessingPlan(false, 0f, List(DYNAMICS_BAND_CUTOFF_HZ.size) { 0f })
    }
    val bandGainsDb = normalized.bandGainsDb.mapIndexed { index, gain ->
        (gain + bassContour[index] * normalized.bassBoost + vocalContour[index] * normalized.vocalClarity +
            airContour[index] * normalized.spatialWidth).coerceIn(EQ_MIN_DB, EQ_MAX_DB)
    }
    val maxBoost = bandGainsDb.maxOrNull()?.coerceAtLeast(0f) ?: 0f
    val headroomDb = -(maxBoost * 0.65f).coerceAtMost(9f)
    val inputGainDb = (normalized.preampDb + headroomDb).coerceIn(-15f, 3f)
    return DynamicsProcessingPlan(true, inputGainDb, bandGainsDb)
}

/** Manages the public Android effect control session; never instantiates an app-owned platform effect. */
@MainThread
class SystemDynamicsEffectController(private val context: Context) {
    private var currentSessionId = C.AUDIO_SESSION_ID_UNSET
    private var openedSessionId = C.AUDIO_SESSION_ID_UNSET
    private var mode = AudioEffectMode.OFF
    private var released = false

    fun onAudioSessionIdChanged(audioSessionId: Int) {
        val sessionId = if (audioSessionId > 0) audioSessionId else C.AUDIO_SESSION_ID_UNSET
        if (released || currentSessionId == sessionId) return
        currentSessionId = sessionId
        syncControlSession()
    }

    fun setMode(mode: AudioEffectMode) {
        if (released || this.mode == mode) return
        this.mode = mode
        syncControlSession()
    }

    fun release() {
        if (released) return
        released = true
        closeControlSession()
    }

    private fun syncControlSession() {
        val targetSession = if (mode == AudioEffectMode.SYSTEM) currentSessionId else C.AUDIO_SESSION_ID_UNSET
        if (targetSession == openedSessionId) return
        closeControlSession()
        if (targetSession > 0 && sendSessionBroadcast(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION, targetSession)) {
            openedSessionId = targetSession
        }
    }

    private fun closeControlSession() {
        if (openedSessionId <= 0) return
        sendSessionBroadcast(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION, openedSessionId)
        openedSessionId = C.AUDIO_SESSION_ID_UNSET
    }

    private fun sendSessionBroadcast(action: String, sessionId: Int): Boolean {
        val intent = Intent(action).apply {
            putExtra(AudioEffect.EXTRA_AUDIO_SESSION, sessionId)
            putExtra(AudioEffect.EXTRA_PACKAGE_NAME, context.packageName)
            putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
        }
        return try {
            context.sendBroadcast(intent)
            true
        } catch (error: RuntimeException) {
            AppLogger.warn("DSP", "Audio effect session broadcast $action failed: ${error.message ?: error.javaClass.simpleName}")
            false
        }
    }

}
