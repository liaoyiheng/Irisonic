package cn.toside.music.liquid.player.dsp

import androidx.annotation.OptIn
import androidx.media3.common.Metadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.metadata.id3.TextInformationFrame
import androidx.media3.extractor.metadata.vorbis.VorbisComment

internal object Media3ReplayGainReader {
    /** Pass the selected audio Format's metadata, or null when no audio track is selected. */
    @OptIn(UnstableApi::class)
    fun read(metadata: Metadata?): ReplayGainTags? {
        if (metadata == null) return null

        val rawTags = buildList {
            for (index in 0 until metadata.length()) {
                when (val entry = metadata[index]) {
                    is TextInformationFrame -> {
                        val key = entry.description
                        if (entry.id == "TXXX" && key != null) {
                            entry.values.forEach { add(key to it) }
                        }
                    }
                    is VorbisComment -> add(entry.key to entry.value)
                }
            }
        }
        return ReplayGainTags.parse(rawTags).takeIf {
            it.trackGainDb != null || it.albumGainDb != null
        }
    }
}
