package cn.toside.music.liquid.engine

import cn.toside.music.liquid.data.model.LyricData
import cn.toside.music.liquid.data.model.LyricLine
import cn.toside.music.liquid.data.model.LyricWord
import kotlin.math.abs

object LyricParser {
    private const val CLOCK_TIME = """(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?"""
    private val lineTag = Regex("""\[($CLOCK_TIME|\d+,\d+)]""")
    private val wordTag = Regex("""<($CLOCK_TIME|\d+,\d+(?:,\d+)?)>""")

    private data class TimedLine(val timeMs: Long, val endMs: Long?, val body: String, val text: String)
    private data class WordTiming(val startMs: Long, val durationMs: Long?)

    fun parse(data: LyricData): List<LyricLine> {
        val timed = parseLines(data.lxlyric)
        val timedStarts = timed.mapTo(hashSetOf()) { it.timeMs }
        val plain = parseLines(data.lyric).filterNot { candidate ->
            candidate.timeMs in timedStarts || timed.any { timedLine ->
                abs(timedLine.timeMs - candidate.timeMs) <= 200L &&
                    timedLine.text.trim().equals(candidate.text.trim(), ignoreCase = true)
            }
        }
        val primary = (timed + plain).sortedBy { it.timeMs }
        if (primary.isEmpty()) return emptyList()

        val translations = parseLines(data.tlyric).sortedBy { it.timeMs }
        val romaji = parseLines(data.rlyric).sortedBy { it.timeMs }
        return primary.mapIndexed { index, line ->
            LyricLine(
                timeMs = line.timeMs,
                text = line.text,
                translation = findNearestText(translations, line.timeMs)?.takeUnless { it == line.text },
                romaji = findNearestText(romaji, line.timeMs)?.takeUnless { it == line.text },
                words = parseWords(line, primary.getOrNull(index + 1)?.timeMs),
            )
        }
    }

    private fun parseLines(raw: String): List<TimedLine> = buildList {
        raw.lineSequence().forEach { rawLine ->
            val tags = lineTag.findAll(rawLine).toList()
            if (tags.isEmpty()) return@forEach
            val body = rawLine.replace(lineTag, "").trim()
            val text = body.replace(wordTag, "").trim()
            if (text.isEmpty()) return@forEach
            for (tag in tags) {
                val clockMs = tag.clockTimeMs()
                if (clockMs != null) {
                    add(TimedLine(clockMs, null, body, text))
                } else {
                    val (start, duration) = tag.groupValues[1].split(',')
                    val startMs = start.toLongOrNull() ?: continue
                    val durationMs = duration.toLongOrNull() ?: continue
                    if (durationMs <= Long.MAX_VALUE - startMs) add(TimedLine(startMs, startMs + durationMs, body, text))
                }
            }
        }
    }

    private fun parseWords(line: TimedLine, nextLineMs: Long?): List<LyricWord> {
        val tags = wordTag.findAll(line.body).toList()
        if (tags.isEmpty()) return emptyList()
        val timings = tags.map { it.wordTiming(line.timeMs) ?: return emptyList() }
        return buildList {
            val prefix = line.body.substring(0, tags.first().range.first).trimStart()
            if (prefix.isNotEmpty()) {
                add(LyricWord(line.timeMs, (timings.first().startMs - line.timeMs).coerceAtLeast(0), prefix))
            }
            tags.forEachIndexed { index, tag ->
                val nextTag = tags.getOrNull(index + 1)
                val end = nextTag?.range?.first ?: line.body.length
                val word = line.body.substring(tag.range.last + 1, end)
                if (word.isEmpty()) return@forEachIndexed
                val (startMs, durationMs) = timings[index]
                val inferredEnd = timings.getOrNull(index + 1)?.startMs ?: line.endMs ?: nextLineMs
                val duration = durationMs ?: ((inferredEnd ?: startMs) - startMs).coerceAtLeast(0)
                add(LyricWord(startMs, duration, word))
            }
        }
    }

    private fun MatchResult.wordTiming(lineStartMs: Long): WordTiming? {
        clockTimeMs()?.let { return WordTiming(it, null) }
        val parts = groupValues[1].split(',')
        val offsetMs = parts[0].toLongOrNull() ?: return null
        val durationMs = parts[1].toLongOrNull() ?: return null
        if (offsetMs > Long.MAX_VALUE - lineStartMs) return null
        return WordTiming(lineStartMs + offsetMs, durationMs)
    }

    private fun MatchResult.clockTimeMs(): Long? {
        val minutes = groupValues[2].toLongOrNull() ?: return null
        val seconds = groupValues[3].toLong()
        val millis = groupValues[4].padEnd(3, '0').toLong()
        return minutes * 60_000L + seconds * 1_000L + millis
    }

    private fun findNearestText(sorted: List<TimedLine>, targetMs: Long): String? {
        var best: String? = null
        var bestDiff = 600L
        for (line in sorted) {
            val diff = abs(line.timeMs - targetMs)
            if (diff <= bestDiff) {
                bestDiff = diff
                best = line.text
            }
            if (line.timeMs > targetMs && diff > 600L) break
        }
        return best
    }

    fun findActiveIndex(lines: List<LyricLine>, positionMs: Long): Int {
        if (lines.isEmpty()) return -1
        var lo = 0
        var hi = lines.lastIndex
        var ans = -1
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (lines[mid].timeMs <= positionMs + 120L) {
                ans = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return ans
    }
}
