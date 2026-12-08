package cn.toside.music.liquid.data

private val CoverUrlParts = Regex("^((?:https?:)?//([\\w.-]+)(?::\\d+)?)([^?#]*)([^#]*)(#.*)?$", RegexOption.IGNORE_CASE)
private val KuwoSize = Regex("_(\\d{2,3})(\\.(?:jpg|jpeg|png|webp))$", RegexOption.IGNORE_CASE)
private val NeteaseSize = Regex("([?&]param=)(\\d+)y(\\d+)(?=&|$)")
private val QqSquare = Regex("T002R(\\d+)x\\1(?!\\d)")
private val QqPathSize = Regex("/(\\d+)$")
private val KugouSize = Regex("/(\\{size\\}|\\d+)/")
private val MiguSize = Regex("_(\\d+)x\\1(?!\\d)")

fun upgradeCoverUrl(url: String?, targetSize: Int = 800): String? {
    val cover = url?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    val (origin, host, path, query, fragment) = CoverUrlParts.matchEntire(cover)?.destructured ?: return cover
    val upgradedPath = when {
        host.isKuwoHost() -> KuwoSize.replace(path) {
            if (it.groupValues[1].toInt() < 500) "_500${it.groupValues[2]}" else it.value
        }
        host.isQqHost() -> {
            val square = QqSquare.replace(path) {
                if (it.groupValues[1] in listOf("150", "300")) "T002R800x800" else it.value
            }
            if (query.isEmpty()) square else square.replace(Regex("/(150|300)$"), "/600")
        }
        host.isCoverDomain("kugou.com") -> KugouSize.replace(path) {
            if (it.groupValues[1] in listOf("{size}", "150", "200", "240", "300")) "/480/" else it.value
        }
        host.isCoverDomain("migu.cn") -> MiguSize.replace(path) {
            if (it.groupValues[1] in listOf("150", "200", "300")) "_600x600" else it.value
        }
        else -> path
    }
    val upgradedQuery = if (host.isCoverDomain("music.126.net")) {
        NeteaseSize.replace(query) {
            if (it.squareSize(2, 3) in 1..<500) "${it.groupValues[1]}${targetSize}y$targetSize" else it.value
        }
    } else query
    return "$origin$upgradedPath$upgradedQuery$fragment"
}

fun pickBestCoverUrl(vararg candidates: String?): String? = candidates.asSequence()
    .mapNotNull { upgradeCoverUrl(it) }
    .maxByOrNull(::estimatedCoverSize)

private fun estimatedCoverSize(url: String): Int {
    val (_, host, path, query) = CoverUrlParts.matchEntire(url)?.destructured ?: return 0
    return when {
        host.isKuwoHost() -> KuwoSize.find(path)?.sizeAt(1)
        host.isCoverDomain("music.126.net") -> NeteaseSize.find(query)?.squareSize(2, 3)
        host.isQqHost() -> QqSquare.find(path)?.sizeAt(1) ?: QqPathSize.find(path)?.sizeAt(1)
        host.isCoverDomain("kugou.com") -> KugouSize.find(path)?.sizeAt(1)
        host.isCoverDomain("migu.cn") -> MiguSize.find(path)?.sizeAt(1)
        else -> null
    } ?: 1000
}

private fun MatchResult.sizeAt(index: Int): Int? = groupValues[index].toIntOrNull()
private fun MatchResult.squareSize(width: Int, height: Int): Int = minOf(sizeAt(width) ?: 0, sizeAt(height) ?: 0)
private fun String.isCoverDomain(domain: String): Boolean = equals(domain, true) || endsWith(".$domain", true)
private fun String.isKuwoHost(): Boolean = isCoverDomain("kuwo.cn") || contains("kwcdn", ignoreCase = true)
private fun String.isQqHost(): Boolean = isCoverDomain("y.gtimg.cn") || isCoverDomain("y.qq.com")
