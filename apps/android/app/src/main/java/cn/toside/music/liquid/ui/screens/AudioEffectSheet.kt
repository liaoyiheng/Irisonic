package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Equalizer
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import cn.toside.music.liquid.player.dsp.AudioEffectLiveBus
import cn.toside.music.liquid.player.dsp.AudioEffectMode
import cn.toside.music.liquid.player.dsp.AudioEffectPreset
import cn.toside.music.liquid.player.dsp.AudioEffectSettings
import cn.toside.music.liquid.player.dsp.ListeningEffectPreset
import cn.toside.music.liquid.player.dsp.ORIGINAL_LISTENING_EFFECT_ID
import cn.toside.music.liquid.player.dsp.loadListeningEffects
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.LiquidSegmentedControl
import cn.toside.music.liquid.ui.components.SyncModalSheetSystemBars
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private val effectModeLabels = listOf("关闭", "系统", "Irisonic")
private val effectTabs = listOf("音效", "均衡器", "播放工具")
private val SheetHorizontalInset = 16.dp
internal val EffectCardShape = RoundedCornerShape(18.dp)
private val SheetShape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)

@Composable
fun AudioEffectSheet(
    settings: AudioEffectSettings,
    onTransformSettings: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit,
    onSelectPreset: (AudioEffectPreset) -> Unit,
    onSaveCustomPreset: (String) -> Unit,
    onDeleteCustomPreset: (String) -> Unit,
    onReset: () -> Unit,
    onOpenSystemAudioEffect: () -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val liveSettings by AudioEffectLiveBus.live.collectAsState()
    val comparison = remember { ListeningComparison() }
    val audition = comparison.active?.takeIf { it.preview == liveSettings }
    val controls = remember(settings, liveSettings, audition) { (audition?.baseline ?: liveSettings ?: settings).normalized() }
    DisposableEffect(comparison) { onDispose { comparison.restore() } }
    val assets = LocalContext.current.assets
    val effects by produceState<List<ListeningEffectPreset>?>(null, assets) {
        value = withContext(Dispatchers.IO) { loadListeningEffects(assets) }
    }
    val sharedPresets by produceState(emptyList<SharedAudioPreset>(), assets) {
        value = withContext(Dispatchers.IO) { loadSharedAudioPresets(assets) }
    }
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val scrollStates = listOf(rememberScrollState(), rememberScrollState(), rememberScrollState())
    val pageState = rememberSaveableStateHolder()
    val editSettings: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit = { transform ->
        comparison.restore()
        onTransformSettings(transform)
    }
    // The pickers and their IO scopes outlive the animated tab content.
    val autoEqImport = rememberAutoEqImport(editSettings)
    val portableEqPreset = rememberPortableEqPresetUi(controls, editSettings)
    val dismiss = {
        comparison.restore()
        onDismiss()
    }
    LiquidAudioEffectPanel(modifier, dismiss) {
        AudioEffectHeader(controls.mode, tab, { nextTab ->
            if (nextTab != tab) comparison.restore()
            tab = nextTab
        }, { mode ->
            editSettings { it.withMode(mode) }
        }, {
            comparison.restore()
            onReset()
        }, dismiss)
        AnimatedContent(tab, Modifier.fillMaxWidth().weight(1f),
            transitionSpec = { LiquidMotion.tabSwitchTransition().using(null) },
            label = "AudioEffectPage",
        ) { page ->
            Column(Modifier.fillMaxSize().verticalScroll(scrollStates[page])
                .padding(start = SheetHorizontalInset, end = SheetHorizontalInset, top = 10.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (page != 0) EffectModeNotice(controls.mode, onOpenSystemAudioEffect)
                pageState.SaveableStateProvider(page) {
                    when (page) {
                        0 -> ListeningEffectsPage(
                            effects = effects,
                            settings = controls,
                            comparingOriginal = audition != null,
                            onCompareOriginal = { original ->
                                if (!original) comparison.restore()
                                else if (tab == 0) comparison.previewOriginal(settings)
                            },
                            onOpenSystem = onOpenSystemAudioEffect,
                            onSelect = { id ->
                                editSettings { it.withMode(AudioEffectMode.IRISONIC).copy(listeningEffectId = id) }
                            },
                        )
                        1 -> ManualEqualizerPage(controls, sharedPresets, portableEqPreset, editSettings,
                            { preset -> comparison.restore(); onSelectPreset(preset) },
                            { name -> comparison.restore(); onSaveCustomPreset(name) },
                            { id -> comparison.restore(); onDeleteCustomPreset(id) })
                        else -> PlaybackToolsPage(controls, autoEqImport, editSettings)
                    }
                }
            }
        }
    }
}

/** A/B writes only to the live playback state. A newer live edit takes precedence over restoration. */
private class ListeningComparison {
    data class Audition(val baseline: AudioEffectSettings, val preview: AudioEffectSettings)

    var active by mutableStateOf<Audition?>(null)
        private set

    fun previewOriginal(saved: AudioEffectSettings) {
        val baseline = AudioEffectLiveBus.live.value ?: saved.normalized()
        if (baseline.mode != AudioEffectMode.IRISONIC || baseline.listeningEffectId == ORIGINAL_LISTENING_EFFECT_ID) return
        val preview = baseline.copy(listeningEffectId = ORIGINAL_LISTENING_EFFECT_ID).normalized()
        active = Audition(baseline, preview)
        AudioEffectLiveBus.publish(preview)
    }

    fun restore() {
        val audition = active ?: return
        active = null
        if (AudioEffectLiveBus.live.value == audition.preview) AudioEffectLiveBus.publish(audition.baseline)
    }
}

@Composable
private fun LiquidAudioEffectPanel(
    modifier: Modifier,
    onDismiss: () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = LocalLiquidColors.current
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(
        usePlatformDefaultWidth = false,
        decorFitsSystemWindows = false,
    )) {
        val dialogWindow = (LocalView.current.parent as? DialogWindowProvider)?.window
        SideEffect { dialogWindow?.setDimAmount(0f) }
        SyncModalSheetSystemBars(darkSheetSurface = colors.isDark)
        BoxWithConstraints(Modifier.fillMaxSize()
            .background(Color.Black.copy(alpha = if (colors.isDark) 0.56f else 0.36f))
            .statusBarsPadding().imePadding()) {
            val comfortableHeight = maxHeight * 0.90f
            Column(Modifier.fillMaxSize()) {
                Spacer(Modifier.fillMaxWidth().weight(1f)
                    .semantics { contentDescription = "关闭音效面板" }
                    .clickable(interactionSource = null, indication = null, role = Role.Button, onClick = onDismiss))
                Column(modifier.fillMaxWidth().height(comfortableHeight).clip(SheetShape).background(colors.surface)
                    .navigationBarsPadding().semantics { paneTitle = "音效与调音" }, content = content)
            }
        }
    }
}

@Composable
private fun AudioEffectHeader(
    mode: AudioEffectMode, tab: Int, onTabChange: (Int) -> Unit,
    onModeChange: (AudioEffectMode) -> Unit, onReset: () -> Unit, onDismiss: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    Column(Modifier.fillMaxWidth().padding(horizontal = SheetHorizontalInset)) {
        Spacer(Modifier.height(8.dp))
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("音效与调音", Modifier.weight(1f).semantics { heading() }, color = colors.textPrimary,
                style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            EffectAction("重置", onClick = onReset)
            Box(Modifier.size(48.dp).semantics { role = Role.Button }.liquidPress(onClick = onDismiss),
                contentAlignment = Alignment.Center) {
                Box(Modifier.size(30.dp).background(colors.chipBackground, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Icons.Rounded.Close, "关闭音效面板", Modifier.size(17.dp), tint = colors.textPrimary)
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("音效模式", color = colors.textSecondary, style = MaterialTheme.typography.labelMedium)
            LiquidSegmentedControl(effectModeLabels, mode.ordinal, { onModeChange(AudioEffectMode.entries[it]) },
                Modifier.weight(1f).selectableGroup())
        }
        Spacer(Modifier.height(10.dp))
        LiquidSegmentedControl(effectTabs, tab, onTabChange, Modifier.fillMaxWidth().selectableGroup())
    }
}

@Composable
internal fun EffectModeNotice(mode: AudioEffectMode, onOpenSystem: () -> Unit) {
    val colors = LocalLiquidColors.current
    if (mode == AudioEffectMode.IRISONIC) return
    if (mode == AudioEffectMode.OFF) {
        Text("应用内音效已旁路；设置仍会保留。选择 Irisonic 后才会处理音频。",
            color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
        return
    }
    EffectGroupedCard {
        Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).semantics { role = Role.Button }
            .liquidPress(shape = EffectCardShape, onClick = onOpenSystem).padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.Equalizer, null, Modifier.size(22.dp), tint = colors.accent)
            Column(Modifier.weight(1f)) {
                Text("打开系统音效设置", color = colors.textPrimary, style = MaterialTheme.typography.titleSmall)
                Text("Irisonic 已旁路；系统音效取决于设备。", color = colors.textSecondary,
                    style = MaterialTheme.typography.bodySmall)
            }
            Icon(Icons.Rounded.ChevronRight, null, Modifier.size(20.dp), tint = colors.textTertiary)
        }
    }
}

@Composable
internal fun EffectSectionHeader(title: String, trailing: (@Composable () -> Unit)? = null) {
    val colors = LocalLiquidColors.current
    Row(Modifier.fillMaxWidth().padding(start = 6.dp, end = 2.dp, bottom = 7.dp),
        horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.semantics { heading() }, color = colors.textSecondary,
            style = MaterialTheme.typography.labelLarge)
        trailing?.invoke()
    }
}

@Composable
internal fun EffectGroupedCard(contentModifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    val colors = LocalLiquidColors.current
    val strokeColor = colors.separator.copy(alpha = if (colors.isDark) 0.40f else 0.22f)
    Column(Modifier.fillMaxWidth().clip(EffectCardShape).background(colors.surfaceElevated)
        .border(0.5.dp, strokeColor, EffectCardShape).then(contentModifier), content = content)
}

internal fun AudioEffectSettings.asCustom() = copy(activePresetId = "custom")
