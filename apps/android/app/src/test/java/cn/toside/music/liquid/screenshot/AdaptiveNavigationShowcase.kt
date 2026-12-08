package cn.toside.music.liquid.screenshot

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.ui.adaptive.LiquidAdaptiveShell
import cn.toside.music.liquid.ui.adaptive.LocalTopBarClearance
import cn.toside.music.liquid.ui.adaptive.rememberLiquidWindowClass
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.MainTab
import cn.toside.music.liquid.ui.screens.PageGridRow
import cn.toside.music.liquid.ui.screens.PageHeading
import cn.toside.music.liquid.ui.screens.StandardPage
import cn.toside.music.liquid.ui.screens.pageColumns
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import dev.chrisbanes.haze.HazeState

private data class ShowcaseCoverItem(val title: String, val subtitle: String, val url: String)

private val ShowcaseGridItems: List<ShowcaseCoverItem> = listOf(
    ShowcaseCoverItem("华语新声代", "空间音频 · 编辑精选", "offline://cover/tablet_01"),
    ShowcaseCoverItem("深夜霓虹 City Pop", "VinylClub", "offline://cover/tablet_02"),
    ShowcaseCoverItem("雨天咖啡馆爵士", "BlueNote 选集", "offline://cover/tablet_03"),
    ShowcaseCoverItem("周末公路民谣", "RoadTripFM", "offline://cover/tablet_04"),
    ShowcaseCoverItem("港乐黄金时代", "24bit 母带典藏", "offline://cover/tablet_05"),
    ShowcaseCoverItem("电子氛围脉冲", "Liquid Synth", "offline://cover/tablet_06"),
    ShowcaseCoverItem("独立流行电台", "Indie Pulse", "offline://cover/tablet_07"),
    ShowcaseCoverItem("古典钢琴晨曲", "Deutsche Grammophon", "offline://cover/tablet_08"),
    ShowcaseCoverItem("东京夜色 R&B", "Shibuya Soul", "offline://cover/tablet_09"),
    ShowcaseCoverItem("原声电影配乐", "Cinema Hi-Res", "offline://cover/tablet_10"),
    ShowcaseCoverItem("专注编码纯音", "Ambient Flow", "offline://cover/tablet_11"),
    ShowcaseCoverItem("夏日海风摇滚", "Coastal Live", "offline://cover/tablet_12"),
    ShowcaseCoverItem("律动节拍说唱", "Beat Lab", "offline://cover/tablet_13"),
    ShowcaseCoverItem("北欧极简器乐", "Nordic Echo", "offline://cover/tablet_14"),
    ShowcaseCoverItem("怀旧华语精选", "九十年代金曲", "offline://cover/tablet_15"),
    ShowcaseCoverItem("ACG 燃曲合集", "Anime Mix", "offline://cover/tablet_16"),
    ShowcaseCoverItem("黑胶蓝调之夜", "Analog Club", "offline://cover/tablet_17"),
    ShowcaseCoverItem("午夜灵魂女声", "Velvet Voice", "offline://cover/tablet_18"),
)

@Composable
internal fun AdaptiveNavigationShowcase(hazeState: HazeState) {
    LiquidAdaptiveShell(
        window = rememberLiquidWindowClass(),
        hazeState = hazeState,
        activeTab = MainTab.DISCOVER,
        detailRoute = null,
        playlists = LiquidMockFixtures.sampleUserPlaylists,
        playerState = LiquidMockFixtures.samplePlayerState,
        playerExpanded = false,
        onSelectTab = {},
        onOpenPlaylist = {},
        onOpenPlayer = {},
        onTogglePlay = {},
        onSkipNext = {},
        onSkipPrevious = {},
        content = { bottomClearance -> AdaptiveShowcaseContent(bottomClearance) },
        onOpenQueue = {},
        onOpenAudioEffect = {},
        onToggleShuffle = {},
        onCyclePlayMode = {},
        onOpenLyrics = {},
    )
}

@Composable
private fun AdaptiveShowcaseContent(bottomClearanceDp: Float) {
    val colors = LocalLiquidColors.current
    StandardPage { availableWidth, window ->
        val columns = window.pageColumns(availableWidth)
        val orientationLabel = if (window.isLandscape) "横屏" else "竖屏"
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(top = LocalTopBarClearance.current + 8.dp, bottom = bottomClearanceDp.dp + 16.dp),
        ) {
            item("heading") { PageHeading("发现 · $orientationLabel (${columns}列)") }
            itemsIndexed(ShowcaseGridItems.chunked(columns), key = { idx, _ -> "row_$idx" }) { _, rowItems ->
                PageGridRow(rowItems, columns, Modifier.padding(vertical = 8.dp)) { item, cellModifier ->
                    Column(cellModifier) {
                        CoverArt(
                            url = item.url,
                            modifier = Modifier.fillMaxWidth().aspectRatio(1f),
                            cornerRadius = 16.dp,
                            placeholderSeed = item.title,
                        )
                        Spacer(Modifier.height(6.dp))
                        Text(
                            text = item.title,
                            style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.SemiBold),
                            color = colors.textPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = item.subtitle,
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}
