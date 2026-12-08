package cn.toside.music.liquid.player.dsp

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/**
 * Measures the first audio track of a local file. Supports RIFF/WAVE PCM16 and IEEE float32
 * directly; compressed formats depend on the installed Android extractor and decoder. Returns
 * null for unsupported input, detected damage, or PCM with no measurable loudness. Cancellation
 * propagates rather than returning null. Do not modify the file during analysis.
 *
 * The WAV reader verifies declared RIFF/chunk extents and frame boundaries. Android may report
 * ordinary EOS for a shortened compressed stream; successful codec EOS is not a guarantee of
 * physical file integrity. Container duration is not exact enough to detect all truncation.
 */
internal suspend fun analyzeLocalLoudness(file: File): IntegratedLoudnessMeter.Result? =
    withContext(Dispatchers.IO) {
        val result = try {
            require(file.isFile)
            val pcm = RandomAccessFile(file, "r").use { source ->
                val length = source.length()
                val output = PcmMeter(coroutineContext)
                if (source.isRiffWave()) {
                    readWave(source, output, coroutineContext)
                } else {
                    decodeTrack(source, length, output, coroutineContext)
                }
                require(source.length() == length)
                output
            }
            coroutineContext.ensureActive()
            pcm.finish()
        } catch (error: CancellationException) {
            throw error
        } catch (error: IOException) {
            null
        } catch (error: IllegalArgumentException) {
            null
        } catch (error: IllegalStateException) {
            null
        } catch (error: SecurityException) {
            null
        }
        coroutineContext.ensureActive()
        result
    }

private fun decodeTrack(source: RandomAccessFile, length: Long, pcm: PcmMeter, context: CoroutineContext) {
    val extractor = MediaExtractor()
    try {
        extractor.setDataSource(source.fd, 0, length)
        val track = (0 until extractor.trackCount).firstOrNull { index ->
            context.ensureActive()
            extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
        } ?: throw IllegalArgumentException("No audio track")
        val format = extractor.getTrackFormat(track)
        val mime = requireNotNull(format.getString(MediaFormat.KEY_MIME))
        require(mime != MediaFormat.MIMETYPE_AUDIO_RAW) // Only the validated WAV path accepts raw PCM.
        extractor.selectTrack(track)
        val decoder = MediaCodec.createDecoderByType(mime)
        try {
            decoder.configure(format, null, null, 0)
            decoder.start()
            drainDecoder(extractor, decoder, pcm, context)
        } finally {
            decoder.release()
        }
    } finally {
        extractor.release()
    }
}

private fun drainDecoder(
    extractor: MediaExtractor,
    decoder: MediaCodec,
    pcm: PcmMeter,
    context: CoroutineContext,
) {
    val info = MediaCodec.BufferInfo()
    var inputEnded = false
    var lastProgress = System.nanoTime()
    while (true) {
        context.ensureActive()
        if (!inputEnded) {
            val input = decoder.dequeueInputBuffer(0)
            if (input >= 0) {
                inputEnded = queueInput(extractor, decoder, input)
                lastProgress = System.nanoTime()
            }
        }
        when (val output = decoder.dequeueOutputBuffer(info, PCM_POLL_US)) {
            MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> configurePcm(pcm, decoder.outputFormat)
            MediaCodec.INFO_OUTPUT_BUFFERS_CHANGED -> Unit // Buffers are obtained by index each time.
            MediaCodec.INFO_TRY_AGAIN_LATER -> {
                check(System.nanoTime() - lastProgress < DECODER_IDLE_LIMIT_NS) { "Audio decoder stalled" }
                continue
            }
            else -> {
                check(output >= 0)
                if (readOutput(decoder, output, info, pcm)) {
                    check(inputEnded) { "Decoder reached EOS before the extractor" }
                    return
                }
            }
        }
        lastProgress = System.nanoTime()
    }
}

private fun queueInput(extractor: MediaExtractor, decoder: MediaCodec, index: Int): Boolean {
    val time = extractor.sampleTime
    if (extractor.sampleTrackIndex < 0) {
        decoder.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        return true
    }
    require(extractor.sampleFlags and (MediaExtractor.SAMPLE_FLAG_ENCRYPTED or MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME) == 0)
    val input = checkNotNull(decoder.getInputBuffer(index)).apply { clear() }
    val expected = if (Build.VERSION.SDK_INT >= 28) extractor.sampleSize else -1L
    require(expected <= input.remaining())
    val count = extractor.readSampleData(input, 0)
    require(count in 1..input.capacity() && (expected < 0 || count.toLong() == expected))
    decoder.queueInputBuffer(index, 0, count, time, 0)
    extractor.advance()
    return false
}

private fun readOutput(decoder: MediaCodec, index: Int, info: MediaCodec.BufferInfo, pcm: PcmMeter): Boolean {
    try {
        require(info.size >= 0 && info.offset >= 0)
        if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
            configurePcm(pcm, decoder.getOutputFormat(index))
            val buffer = checkNotNull(decoder.getOutputBuffer(index)).order(ByteOrder.nativeOrder())
            require(info.offset <= buffer.limit() && info.size <= buffer.limit() - info.offset)
            buffer.position(info.offset)
            buffer.limit(info.offset + info.size)
            pcm.append(buffer)
        }
        return info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
    } finally {
        decoder.releaseOutputBuffer(index, false)
    }
}

private fun configurePcm(pcm: PcmMeter, format: MediaFormat) {
    // MediaCodec raw audio defaults to signed PCM16 when no PCM encoding is advertised.
    val encoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
        format.getInteger(MediaFormat.KEY_PCM_ENCODING)
    } else {
        AudioFormat.ENCODING_PCM_16BIT
    }
    val sampleBytes = when (encoding) {
        AudioFormat.ENCODING_PCM_16BIT -> 2
        AudioFormat.ENCODING_PCM_FLOAT -> 4
        else -> throw IllegalArgumentException("Unsupported decoder PCM encoding: $encoding")
    }
    pcm.configure(format.getInteger(MediaFormat.KEY_SAMPLE_RATE), format.getInteger(MediaFormat.KEY_CHANNEL_COUNT), sampleBytes)
}

private class PcmMeter(private val context: CoroutineContext) {
    private val samples = FloatArray(PCM_BATCH_SAMPLES)
    private var meter: IntegratedLoudnessMeter? = null
    private var rate = 0
    private var channels = 0
    private var sampleBytes = 0

    fun configure(rate: Int, channels: Int, sampleBytes: Int) {
        require(rate >= 4_000 && channels in 1..2)
        require(meter == null || (rate == this.rate && channels == this.channels)) {
            "Cannot meter a midstream sample-rate or channel-count change"
        }
        this.rate = rate
        this.channels = channels
        this.sampleBytes = sampleBytes
    }

    fun frameBytes(): Int = channels * sampleBytes

    fun append(pcm: ByteBuffer) {
        val frameBytes = frameBytes()
        require(frameBytes > 0 && pcm.remaining() % frameBytes == 0)
        if (!pcm.hasRemaining()) return
        val target = meter ?: IntegratedLoudnessMeter(rate, channels).also { meter = it }
        while (pcm.hasRemaining()) {
            context.ensureActive()
            val count = minOf(samples.size, pcm.remaining() / sampleBytes)
            for (i in 0 until count) {
                samples[i] = if (sampleBytes == 2) pcm.short / 32768f else pcm.float
            }
            target.append(samples, sampleCount = count)
        }
    }

    fun finish(): IntegratedLoudnessMeter.Result? = meter?.finish()
}

private fun RandomAccessFile.isRiffWave(): Boolean {
    if (length() < 12L || readInt() != RIFF_ID) return false
    seek(8)
    return readInt() == WAVE_ID
}

private fun readWave(source: RandomAccessFile, pcm: PcmMeter, context: CoroutineContext) {
    source.seek(4)
    val end = 8L + source.readWaveSize()
    require(end in 12L..source.length())
    var nextChunk = 12L
    var hasFormat = false
    var dataOffset = -1L
    var dataLength = 0L
    while (nextChunk < end) {
        context.ensureActive()
        require(end - nextChunk >= 8L)
        source.seek(nextChunk)
        val id = source.readInt()
        val size = source.readWaveSize()
        val start = source.filePointer
        nextChunk = start + size + (size and 1L)
        require(nextChunk <= end)
        when (id) {
            FMT_ID -> {
                require(!hasFormat && size >= 16L)
                readWaveFormat(source, pcm)
                hasFormat = true
            }
            DATA_ID -> {
                require(dataOffset < 0)
                dataOffset = start
                dataLength = size
            }
        }
    }
    require(hasFormat && dataOffset >= 0 && dataLength % pcm.frameBytes() == 0L)
    source.seek(dataOffset)
    val bytes = ByteArray(PCM_BATCH_SAMPLES * 4)
    val buffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    var remaining = dataLength
    while (remaining > 0) {
        context.ensureActive()
        val count = minOf(remaining, bytes.size.toLong()).toInt()
        source.readFully(bytes, 0, count)
        buffer.position(0)
        buffer.limit(count)
        pcm.append(buffer)
        remaining -= count
    }
}

private fun readWaveFormat(source: RandomAccessFile, pcm: PcmMeter) {
    val format = ByteBuffer.allocate(16).order(ByteOrder.LITTLE_ENDIAN)
    source.readFully(format.array())
    val encoding = format.short.toInt()
    val channels = format.short.toInt()
    val rate = format.int
    val byteRate = format.int.toLong() and 0xFFFFFFFFL
    val alignment = format.short.toInt()
    val bits = format.short.toInt()
    require((encoding == 1 && bits == 16) || (encoding == 3 && bits == 32))
    pcm.configure(rate, channels, bits / 8)
    require(alignment == pcm.frameBytes() && byteRate == rate.toLong() * alignment)
}

private fun RandomAccessFile.readWaveSize(): Long = Integer.reverseBytes(readInt()).toLong() and 0xFFFFFFFFL

private const val PCM_BATCH_SAMPLES = 4096 // Divisible by both supported channel counts.
private const val PCM_POLL_US = 10_000L
private const val DECODER_IDLE_LIMIT_NS = 15_000_000_000L
private const val RIFF_ID = 0x52494646
private const val WAVE_ID = 0x57415645
private const val FMT_ID = 0x666D7420
private const val DATA_ID = 0x64617461
