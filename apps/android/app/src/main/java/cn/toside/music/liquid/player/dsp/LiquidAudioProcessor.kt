package cn.toside.music.liquid.player.dsp

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import cn.toside.music.liquid.engine.AppLogger
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.roundToInt
import kotlin.math.roundToLong
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

object AudioEffectLiveBus {
    private val _live = MutableStateFlow<AudioEffectSettings?>(null)
    val live: StateFlow<AudioEffectSettings?> = _live.asStateFlow()

    fun publish(settings: AudioEffectSettings) {
        _live.value = settings.normalized()
    }
}

internal fun AudioEffectSettings.activeReplayGainMode(): ReplayGainMode? =
    if (mode == AudioEffectMode.IRISONIC) when (loudnessMode) {
        LoudnessMode.OFF -> null
        LoudnessMode.TRACK -> ReplayGainMode.Track
        LoudnessMode.ALBUM -> ReplayGainMode.Album
    } else null

@UnstableApi
class LiquidAudioProcessor : BaseAudioProcessor() {
    private val settings = AtomicReference(AudioEffectSettings())
    private val replayGainState = AtomicReference(ReplayGainState())

    // These fields are owned by Media3's audio thread.
    private var appliedSettings: AudioEffectSettings? = null
    private var appliedUserSettings: AudioEffectSettings? = null
    private var appliedReplayGainState = ReplayGainState()
    private var chain: StereoDspChain? = null
    private var drainingFrames = 0

    fun updateSettings(settings: AudioEffectSettings) {
        this.settings.set(settings.normalized())
    }

    internal fun updateReplayGainTags(tags: ReplayGainTags?, newMediaItem: Boolean = false) {
        replayGainState.updateAndGet { previous ->
            if (newMediaItem) ReplayGainState(tags, mediaItemSequence = previous.mediaItemSequence + 1L)
            else previous.copy(tags = tags)
        }
    }

    internal fun hasReplayGainTag(mode: ReplayGainMode): Boolean = replayGainState.get().tags?.select(mode) != null

    internal fun updateMeasuredTrackGain(gain: ReplayGainSelection?) {
        replayGainState.updateAndGet { previous -> previous.copy(measuredTrackGain = gain) }
    }

    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat {
        val rate = inputAudioFormat.sampleRate
        val channels = inputAudioFormat.channelCount
        val encoding = inputAudioFormat.encoding
        if (rate <= 0 || channels !in 1..2 || encoding !in SUPPORTED_ENCODINGS) return AudioFormat.NOT_SET
        val message = "AudioProcessor configured: ${rate}Hz ${channels}ch enc=$encoding"
        try {
            AppLogger.info("DSP", message)
        } catch (error: RuntimeException) {
            // The SDK's plain JVM android.jar throws when android.util.Log is called.
            if (error.message != "Stub!" && error.message?.contains("not mocked") != true) throw error
            java.util.logging.Logger.getLogger("DSP").fine(message)
        }
        return inputAudioFormat
    }

    override fun onFlush() {
        drainingFrames = 0
        chain = if (outputAudioFormat == AudioFormat.NOT_SET) null else {
            StereoDspChain(inputAudioFormat.sampleRate, inputAudioFormat.channelCount).also {
                applySettings(it, immediately = true)
            }
        }
    }

    override fun onReset() {
        chain = null
        appliedSettings = null
        appliedUserSettings = null
        appliedReplayGainState = ReplayGainState()
        drainingFrames = 0
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val dsp = chain
        val output = replaceOutputBuffer(inputBuffer.remaining()).order(ByteOrder.LITTLE_ENDIAN)
        if (dsp != null) {
            applySettings(dsp, immediately = false)
            if (!dsp.canBypass) {
                val inputOrder = inputBuffer.order()
                inputBuffer.order(ByteOrder.LITTLE_ENDIAN)
                processFrames(inputBuffer, output, dsp, inputAudioFormat.encoding)
                inputBuffer.order(inputOrder)
            }
        }
        // Media3 can recycle its input after consumption, so transfer bytes to processor-owned storage.
        output.put(inputBuffer)
        output.flip()
    }

    override fun onQueueEndOfStream() {
        drainingFrames = chain?.pendingFrames ?: 0
    }

    override fun isEnded(): Boolean = drainingFrames == 0 && super.isEnded()

    override fun getOutput(): ByteBuffer {
        val output = super.getOutput()
        val dsp = chain
        if (output.hasRemaining() || drainingFrames == 0 || dsp == null) return output
        val tail = replaceOutputBuffer(drainingFrames * outputAudioFormat.bytesPerFrame).order(ByteOrder.LITTLE_ENDIAN)
        repeat(drainingFrames) {
            dsp.processFrame(0f, 0f)
            writeFrame(tail, dsp, outputAudioFormat.encoding)
        }
        drainingFrames = 0
        tail.flip()
        return super.getOutput()
    }

    private fun applySettings(dsp: StereoDspChain, immediately: Boolean) {
        val current = settings.get()
        val replayGain = replayGainState.get()
        if (!immediately && appliedUserSettings === current && appliedReplayGainState === replayGain) return
        val selection = current.activeReplayGainMode()?.let { mode ->
            replayGain.tags?.select(mode) ?: replayGain.measuredTrackGain
        }
        val previous = appliedSettings
        val snapshot = current.copy(replayGain = selection)
        val itemChanged = appliedReplayGainState.mediaItemSequence != replayGain.mediaItemSequence
        // Don't let the DSP's normal parameter fade carry a previous item's gain into the next one.
        val snap = immediately || itemChanged
        if (snap || previous != snapshot) {
            dsp.setSettings(snapshot, snap)
            appliedSettings = snapshot
        }
        appliedUserSettings = current
        appliedReplayGainState = replayGain
    }

    private data class ReplayGainState(
        val tags: ReplayGainTags? = null,
        val measuredTrackGain: ReplayGainSelection? = null,
        val mediaItemSequence: Long = 0L,
    )

    private fun processFrames(input: ByteBuffer, output: ByteBuffer, dsp: StereoDspChain, encoding: Int) {
        val stereo = dsp.channelCount == 2
        val bytesPerFrame = inputAudioFormat.bytesPerFrame
        while (input.remaining() >= bytesPerFrame && !dsp.canBypass) {
            val left = readSample(input, encoding)
            val right = if (stereo) readSample(input, encoding) else 0f
            dsp.processFrame(left, right)
            writeFrame(output, dsp, encoding)
        }
    }

    private fun readSample(input: ByteBuffer, encoding: Int): Float = when (encoding) {
        C.ENCODING_PCM_16BIT -> input.short / PCM_16_FULL_SCALE
        C.ENCODING_PCM_24BIT -> {
            val low = input.get().toInt() and 0xff
            val mid = input.get().toInt() and 0xff
            (low or (mid shl 8) or (input.get().toInt() shl 16)) / PCM_24_FULL_SCALE
        }
        C.ENCODING_PCM_32BIT -> (input.int / PCM_32_FULL_SCALE).toFloat()
        else -> input.float
    }

    private fun writeFrame(output: ByteBuffer, dsp: StereoDspChain, encoding: Int) {
        writeSample(output, dsp.outputLeft, encoding)
        if (dsp.channelCount == 2) writeSample(output, dsp.outputRight, encoding)
    }

    private fun writeSample(output: ByteBuffer, sample: Float, encoding: Int) {
        when (encoding) {
            C.ENCODING_PCM_16BIT -> {
                val pcm = (sample * PCM_16_FULL_SCALE).roundToInt().coerceIn(-32_768, 32_767)
                output.putShort(pcm.toShort())
            }
            C.ENCODING_PCM_24BIT -> {
                val pcm = (sample * PCM_24_FULL_SCALE).roundToInt().coerceIn(-8_388_608, 8_388_607)
                output.put(pcm.toByte()).put((pcm shr 8).toByte()).put((pcm shr 16).toByte())
            }
            C.ENCODING_PCM_32BIT -> {
                val pcm = (sample * PCM_32_FULL_SCALE).roundToLong().coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong())
                output.putInt(pcm.toInt())
            }
            else -> output.putFloat(sample)
        }
    }

    private companion object {
        val SUPPORTED_ENCODINGS = setOf(C.ENCODING_PCM_16BIT, C.ENCODING_PCM_24BIT, C.ENCODING_PCM_32BIT, C.ENCODING_PCM_FLOAT)
        const val PCM_16_FULL_SCALE = 32_768f
        const val PCM_24_FULL_SCALE = 8_388_608f
        const val PCM_32_FULL_SCALE = 2_147_483_648.0
    }
}
