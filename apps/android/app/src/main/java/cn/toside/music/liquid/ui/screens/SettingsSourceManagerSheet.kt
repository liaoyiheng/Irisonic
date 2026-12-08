package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.cloud.CloudSourceItem
import cn.toside.music.liquid.data.model.*
import cn.toside.music.liquid.ui.components.*
import cn.toside.music.liquid.ui.theme.LocalLiquidColors

private val SourceSheetShape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)
private val SourceBannerShape = RoundedCornerShape(14.dp)
private val SourceTagShape = RoundedCornerShape(7.dp)
private val SourceSearchShape = RoundedCornerShape(12.dp)
private val SourceGroupCorner = 16.dp

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SettingsSourceManagerSheet(
    scripts: List<UserApiScript>,
    status: UserApiStatus,
    activeScriptId: String?,
    onActivate: (String?) -> Unit,
    onDelete: (UserApiScript) -> Unit,
    onImportFile: () -> Unit,
    onImportUrl: () -> Unit,
    onImportText: () -> Unit,
    onDismiss: () -> Unit,
    cloudLoggedIn: Boolean = false,
    cloudSources: List<CloudSourceItem> = emptyList(),
    onRefreshCloudSources: () -> Unit = {},
    onActivateCloudSource: (String) -> Unit = {},
) {
    val colors = LocalLiquidColors.current
    val maxHeight = (LocalConfiguration.current.screenHeightDp * 0.82f).dp
    var searchQuery by remember { mutableStateOf("") }
    var expandedScriptId by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(cloudLoggedIn) {
        if (cloudLoggedIn) onRefreshCloudSources()
    }
    val showSearch = scripts.size >= 5
    LaunchedEffect(showSearch) { if (!showSearch && searchQuery.isNotEmpty()) searchQuery = "" }
    val effectiveQuery = if (showSearch) searchQuery.trim() else ""
    val filteredScripts = remember(scripts, effectiveQuery) {
        if (effectiveQuery.isEmpty()) scripts else scripts.filter { s ->
            s.name.contains(effectiveQuery, ignoreCase = true) ||
                s.author.contains(effectiveQuery, ignoreCase = true) ||
                s.description.contains(effectiveQuery, ignoreCase = true)
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.surfaceElevated,
        shape = SourceSheetShape,
        dragHandle = { BottomSheetDefaults.DragHandle(color = colors.textTertiary.copy(alpha = 0.45f)) },
        contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
    ) {
        SyncModalSheetSystemBars(darkSheetSurface = colors.isDark)
        Column(Modifier.fillMaxWidth().heightIn(max = maxHeight).navigationBarsPadding().imePadding().padding(horizontal = 16.dp)) {
            SourceManagerHeader(scripts.size, onImportFile, onImportUrl, onImportText, onDismiss)
            if (showSearch) {
                SourceSearchField(searchQuery) { searchQuery = it }
                Spacer(Modifier.height(10.dp))
            }
            LazyColumn(Modifier.fillMaxWidth().weight(1f, fill = false), contentPadding = PaddingValues(bottom = 20.dp)) {
                if (cloudLoggedIn) {
                    item("cloud_sources_header") {
                        CloudSourcesSectionHeader(count = cloudSources.size, onRefresh = onRefreshCloudSources)
                    }
                    if (cloudSources.isEmpty()) {
                        item("cloud_sources_empty") { CloudSourcesEmptyBanner() }
                    } else {
                        itemsIndexed(cloudSources, key = { _, src -> "cloud_${src.id}" }) { index, src ->
                            CloudSourceRow(
                                source = src,
                                isFirst = index == 0,
                                isLast = index == cloudSources.lastIndex,
                                onActivate = { onActivateCloudSource(src.id) },
                            )
                        }
                    }
                    item("local_sources_label") {
                        Text(
                            text = "本地自定义音源",
                            style = MaterialTheme.typography.labelMedium,
                            fontSize = 12.5.sp,
                            color = colors.textSecondary,
                            modifier = Modifier.padding(top = 14.dp, bottom = 8.dp, start = 4.dp),
                        )
                    }
                }
                when {
                    scripts.isEmpty() -> item("empty") { SourceEmptyState(onImportFile, onImportUrl, onImportText) }
                    filteredScripts.isEmpty() -> item("no_match") { SourceNoMatchState { searchQuery = "" } }
                    else -> {
                        if (status.activeScriptId != null) {
                            item("engine_status") {
                                SourceEngineOverview(status)
                                Spacer(Modifier.height(12.dp))
                            }
                        }
                        itemsIndexed(filteredScripts, key = { _, script -> "installed_${script.id}" }) { index, script ->
                            val isActive = isScriptActive(script, status, activeScriptId)
                            SourceScriptRow(
                                script = script, isActive = isActive, isFirst = index == 0, isLast = index == filteredScripts.lastIndex,
                                expanded = expandedScriptId == script.id,
                                onToggle = { onActivate(if (isActive) null else script.id) },
                                onToggleExpand = { expandedScriptId = if (expandedScriptId == script.id) null else script.id },
                                onDelete = { onDelete(script) },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SourceManagerHeader(
    count: Int, onImportFile: () -> Unit, onImportUrl: () -> Unit, onImportText: () -> Unit, onDismiss: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val density = LocalDensity.current
    var menuExpanded by remember { mutableStateOf(false) }
    val menuOffsetY = remember(density) { with(density) { 40.dp.roundToPx() } }

    Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("自定义音源", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Box(Modifier.clip(CircleShape).background(colors.badgeBg).padding(horizontal = 8.dp, vertical = 2.dp)) {
                Text("$count 个", style = MaterialTheme.typography.labelSmall, fontSize = 11.5.sp, color = colors.textSecondary)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box {
                Row(
                    modifier = Modifier.height(34.dp).clip(CircleShape).background(colors.accentSoft)
                        .liquidPress(shape = CircleShape, pressedScale = 0.96f) { menuExpanded = true }
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    Icon(Icons.Rounded.Add, null, tint = colors.accent, modifier = Modifier.size(16.dp))
                    Text("导入", style = MaterialTheme.typography.labelMedium, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = colors.accent)
                }
                LiquidPopoverMenu(
                    expanded = menuExpanded, onDismissRequest = { menuExpanded = false },
                    alignment = Alignment.TopEnd, offset = IntOffset(0, menuOffsetY), width = 188.dp,
                    items = listOf(
                        LiquidPopoverItem("file", "导入本地文件", icon = Icons.Rounded.FolderOpen, onClick = onImportFile),
                        LiquidPopoverItem("url", "在线 URL 导入", icon = Icons.Rounded.CloudDownload, onClick = onImportUrl),
                        LiquidPopoverItem("text", "粘贴脚本代码", icon = Icons.Rounded.ContentPaste, onClick = onImportText),
                    ),
                )
            }
            Box(
                modifier = Modifier.size(34.dp).clip(CircleShape).background(colors.badgeBg).liquidPress(shape = CircleShape, onClick = onDismiss),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Rounded.Close, contentDescription = "关闭", tint = colors.textSecondary, modifier = Modifier.size(18.dp))
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SourceEngineOverview(status: UserApiStatus) {
    val colors = LocalLiquidColors.current
    val state = resolveUserApiState(status)
    val tint = userApiStateTint(state)
    Column(
        modifier = Modifier.fillMaxWidth().clip(SourceBannerShape)
            .background(tint.copy(alpha = if (colors.isDark) 0.14f else 0.08f))
            .border(0.6.dp, tint.copy(alpha = 0.28f), SourceBannerShape)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (state == UserApiEngineState.INITIALIZING) CircularProgressIndicator(Modifier.size(14.dp), strokeWidth = 1.8.dp, color = tint)
            else Box(Modifier.size(8.dp).clip(CircleShape).background(tint))
            Text(
                text = status.activeScriptName?.takeIf { it.isNotBlank() } ?: "自定义音源引擎",
                style = MaterialTheme.typography.labelLarge, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
            )
            Text(state.label, style = MaterialTheme.typography.labelSmall, fontSize = 11.5.sp, fontWeight = FontWeight.Medium, color = tint)
        }
        when (state) {
            UserApiEngineState.ERROR -> Text(
                text = status.errorMessage?.takeIf { it.isNotBlank() } ?: "自定义音源初始化异常",
                style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.destructive, maxLines = 3, overflow = TextOverflow.Ellipsis,
            )
            UserApiEngineState.INITIALIZING -> Text(
                text = status.errorMessage?.takeIf { it.isNotBlank() } ?: "正在加载 QuickJS 运行环境...",
                style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
            UserApiEngineState.READY -> if (status.supportedSources.isNotEmpty()) {
                SourceSupportedTags(status.supportedSources)
            }
            UserApiEngineState.INACTIVE -> Unit
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SourceSupportedTags(supportedSources: Map<String, List<String>>) {
    val colors = LocalLiquidColors.current
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
        supportedSources.forEach { (sourceId, qualities) ->
            val suffix = if (qualities.isNotEmpty()) " · ${qualities.last()}" else ""
            Box(
                Modifier.clip(SourceTagShape)
                    .background(colors.surfaceElevated.copy(alpha = if (colors.isDark) 0.72f else 0.88f))
                    .border(0.5.dp, colors.separator, SourceTagShape)
                    .padding(horizontal = 7.dp, vertical = 2.5.dp),
            ) {
                Text("${MusicSources.displayName(sourceId)}$suffix", style = MaterialTheme.typography.labelSmall, fontSize = 11.sp, color = colors.textPrimary)
            }
        }
    }
}

@Composable
private fun SourceSearchField(query: String, onQueryChange: (String) -> Unit) {
    val colors = LocalLiquidColors.current
    Row(
        modifier = Modifier.fillMaxWidth().height(40.dp).clip(SourceSearchShape).background(colors.badgeBg).padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(Icons.Rounded.Search, null, tint = colors.textSecondary, modifier = Modifier.size(18.dp))
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
            if (query.isEmpty()) {
                Text("搜索名称、作者或简介", style = MaterialTheme.typography.bodyMedium, fontSize = 13.5.sp, color = colors.textTertiary, maxLines = 1)
            }
            BasicTextField(
                value = query, onValueChange = onQueryChange, singleLine = true,
                textStyle = MaterialTheme.typography.bodyMedium.copy(fontSize = 13.5.sp, color = colors.textPrimary),
                cursorBrush = SolidColor(colors.accent), modifier = Modifier.fillMaxWidth(),
            )
        }
        if (query.isNotEmpty()) {
            Box(
                modifier = Modifier.size(24.dp).clip(CircleShape).background(colors.textTertiary.copy(alpha = 0.25f)).bouncyClick { onQueryChange("") },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Rounded.Close, contentDescription = "清除搜索", tint = colors.textPrimary, modifier = Modifier.size(14.dp))
            }
        }
    }
}

@Composable
private fun SourceScriptRow(
    script: UserApiScript, isActive: Boolean, isFirst: Boolean, isLast: Boolean, expanded: Boolean,
    onToggle: () -> Unit, onToggleExpand: () -> Unit, onDelete: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val itemShape = when {
        isFirst && isLast -> RoundedCornerShape(SourceGroupCorner)
        isFirst -> RoundedCornerShape(topStart = SourceGroupCorner, topEnd = SourceGroupCorner)
        isLast -> RoundedCornerShape(bottomStart = SourceGroupCorner, bottomEnd = SourceGroupCorner)
        else -> RectangleShape
    }
    val rowBg = if (colors.isDark) colors.surface else colors.groupedBackground
    val metaLine = remember(script.author, script.description) {
        listOf(script.author.trim(), script.description.trim()).filter { it.isNotEmpty() }.joinToString(" · ")
    }
    var hasOverflow by remember(script.id, metaLine) { mutableStateOf(false) }
    val canExpand = hasOverflow || expanded

    Column(Modifier.fillMaxWidth().clip(itemShape).background(rowBg).animateContentSize()) {
        Row(
            modifier = Modifier.fillMaxWidth().heightIn(min = 58.dp)
                .semantics { role = Role.RadioButton; selected = isActive }
                .bouncyClick(pressedScale = 0.99f, onClick = onToggle)
                .padding(start = 14.dp, end = 4.dp, top = 10.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            val checkModifier = if (isActive) Modifier.background(colors.accent) else Modifier.border(1.5.dp, colors.textTertiary, CircleShape)
            Box(Modifier.size(22.dp).clip(CircleShape).then(checkModifier), contentAlignment = Alignment.Center) {
                if (isActive) Icon(Icons.Rounded.Check, null, tint = Color.White, modifier = Modifier.size(14.dp))
            }
            Spacer(Modifier.width(12.dp))
            SourceScriptInfo(
                script = script, isActive = isActive, metaLine = metaLine, expanded = expanded,
                onOverflowChange = { hasOverflow = it }, modifier = Modifier.weight(1f),
            )
            if (canExpand) {
                IconButton(onClick = onToggleExpand, modifier = Modifier.size(36.dp)) {
                    Icon(
                        if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                        contentDescription = if (expanded) "收起简介" else "展开简介",
                        tint = colors.textTertiary, modifier = Modifier.size(18.dp),
                    )
                }
            }
            IconButton(onClick = onDelete, modifier = Modifier.size(40.dp)) {
                Icon(Icons.Rounded.DeleteOutline, contentDescription = "删除音源", tint = colors.destructive.copy(alpha = 0.85f), modifier = Modifier.size(19.dp))
            }
        }
        if (!isLast) HorizontalDivider(Modifier.padding(start = 48.dp, end = 14.dp), thickness = 0.5.dp, color = colors.separator)
    }
}

@Composable
private fun SourceScriptInfo(
    script: UserApiScript, isActive: Boolean, metaLine: String, expanded: Boolean,
    onOverflowChange: (Boolean) -> Unit, modifier: Modifier,
) {
    val colors = LocalLiquidColors.current
    Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                text = script.name, style = MaterialTheme.typography.titleMedium, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                color = if (isActive) colors.accent else colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (script.version.isNotBlank()) {
                Box(Modifier.clip(SourceTagShape).background(colors.badgeBg).padding(horizontal = 5.dp, vertical = 1.dp)) {
                    Text("v${script.version.removePrefix("v")}", style = MaterialTheme.typography.labelSmall, fontSize = 10.5.sp, color = colors.textSecondary)
                }
            }
            if (isActive) {
                Box(Modifier.clip(SourceTagShape).background(colors.accentSoft).padding(horizontal = 5.dp, vertical = 1.dp)) {
                    Text("已启用", style = MaterialTheme.typography.labelSmall, fontSize = 10.5.sp, fontWeight = FontWeight.Medium, color = colors.accent)
                }
            }
        }
        if (metaLine.isNotBlank()) {
            Text(
                text = metaLine, style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.textSecondary,
                maxLines = if (expanded) Int.MAX_VALUE else 1, overflow = TextOverflow.Ellipsis,
                onTextLayout = { if (!expanded) onOverflowChange(it.hasVisualOverflow) },
            )
        }
    }
}

@Composable
private fun SourceEmptyState(onImportFile: () -> Unit, onImportUrl: () -> Unit, onImportText: () -> Unit) {
    val colors = LocalLiquidColors.current
    Column(Modifier.fillMaxWidth().padding(vertical = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.size(52.dp).clip(CircleShape).background(colors.badgeBg), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.Code, null, tint = colors.textSecondary, modifier = Modifier.size(26.dp))
        }
        Text("暂未导入自定义音源", style = MaterialTheme.typography.titleMedium, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = colors.textPrimary)
        Text("支持标准洛雪音乐 .js 音源脚本，导入后将自动启用", style = MaterialTheme.typography.bodySmall, fontSize = 12.5.sp, color = colors.textSecondary, textAlign = TextAlign.Center)
        Spacer(Modifier.height(4.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            QuickImportChip(Icons.Rounded.FolderOpen, "导入文件", onImportFile, Modifier.weight(1f))
            QuickImportChip(Icons.Rounded.CloudDownload, "在线导入", onImportUrl, Modifier.weight(1f))
            QuickImportChip(Icons.Rounded.ContentPaste, "粘贴脚本", onImportText, Modifier.weight(1f))
        }
    }
}

@Composable
private fun SourceNoMatchState(onClear: () -> Unit) {
    val colors = LocalLiquidColors.current
    Column(Modifier.fillMaxWidth().padding(vertical = 32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Rounded.SearchOff, null, tint = colors.textTertiary, modifier = Modifier.size(28.dp))
        Text("没有匹配的音源脚本", style = MaterialTheme.typography.bodyMedium, fontSize = 14.sp, color = colors.textSecondary)
        Box(
            Modifier.semantics { role = Role.Button }
                .liquidPress(shape = CircleShape, pressedScale = 0.96f, onClick = onClear)
                .clip(CircleShape)
                .background(colors.accentSoft)
                .padding(horizontal = 14.dp, vertical = 7.dp),
        ) {
            Text("清空筛选", style = MaterialTheme.typography.labelMedium, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = colors.accent)
        }
    }
}

@Composable
private fun CloudSourcesSectionHeader(count: Int, onRefresh: () -> Unit) {
    val colors = LocalLiquidColors.current
    Row(Modifier.fillMaxWidth().padding(start = 4.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("云端音源（服务端下发）", style = MaterialTheme.typography.labelMedium, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = colors.textSecondary, modifier = Modifier.weight(1f))
        if (count > 0) {
            Box(Modifier.clip(CircleShape).background(colors.badgeBg).padding(horizontal = 7.dp, vertical = 1.dp)) {
                Text("$count", style = MaterialTheme.typography.labelSmall, fontSize = 10.5.sp, color = colors.textSecondary)
            }
            Spacer(Modifier.width(4.dp))
        }
        IconButton(onClick = onRefresh, modifier = Modifier.size(30.dp)) {
            Icon(Icons.Rounded.Refresh, contentDescription = "刷新云端音源", tint = colors.textSecondary, modifier = Modifier.size(17.dp))
        }
    }
}

@Composable
private fun CloudSourcesEmptyBanner() {
    val colors = LocalLiquidColors.current
    Box(Modifier.fillMaxWidth().clip(SourceBannerShape).background(colors.badgeBg).padding(horizontal = 12.dp, vertical = 12.dp)) {
        Text("暂无服务端下发的云端音源，可点击右上角刷新", style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.textSecondary)
    }
}

@Composable
private fun CloudSourceRow(source: CloudSourceItem, isFirst: Boolean, isLast: Boolean, onActivate: () -> Unit) {
    val colors = LocalLiquidColors.current
    val itemShape = when {
        isFirst && isLast -> RoundedCornerShape(SourceGroupCorner)
        isFirst -> RoundedCornerShape(topStart = SourceGroupCorner, topEnd = SourceGroupCorner)
        isLast -> RoundedCornerShape(bottomStart = SourceGroupCorner, bottomEnd = SourceGroupCorner)
        else -> RectangleShape
    }
    val rowBg = if (colors.isDark) colors.surface else colors.groupedBackground
    val scopeLabel = when (source.scope.lowercase()) {
        "all", "global", "public" -> "全员"
        "group", "groups" -> "分组"
        else -> source.scope.ifBlank { "云端" }
    }
    val metaLine = remember(source.author, source.description) {
        listOf(source.author.trim(), source.description.trim()).filter { it.isNotEmpty() }.joinToString(" · ")
    }
    Column(Modifier.fillMaxWidth().clip(itemShape).background(rowBg)) {
        Row(
            modifier = Modifier.fillMaxWidth().heightIn(min = 58.dp)
                .bouncyClick(pressedScale = 0.99f, enabled = !source.downloading, onClick = onActivate)
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                modifier = Modifier.size(24.dp).clip(CircleShape).background(if (source.active) colors.accent else colors.accentSoft),
                contentAlignment = Alignment.Center,
            ) {
                when {
                    source.downloading -> CircularProgressIndicator(Modifier.size(14.dp), strokeWidth = 1.8.dp, color = if (source.active) Color.White else colors.accent)
                    source.active -> Icon(Icons.Rounded.Check, null, tint = Color.White, modifier = Modifier.size(14.dp))
                    else -> Icon(Icons.Rounded.CloudDownload, null, tint = colors.accent, modifier = Modifier.size(14.dp))
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    Text(source.name, style = MaterialTheme.typography.titleMedium, fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = if (source.active) colors.accent else colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                    if (source.version.isNotBlank()) {
                        Box(Modifier.clip(SourceTagShape).background(colors.badgeBg).padding(horizontal = 5.dp, vertical = 1.dp)) {
                            Text("v${source.version.removePrefix("v")}", style = MaterialTheme.typography.labelSmall, fontSize = 10.sp, color = colors.textSecondary)
                        }
                    }
                    Box(Modifier.clip(SourceTagShape).background(colors.badgeBg).padding(horizontal = 5.dp, vertical = 1.dp)) {
                        Text(scopeLabel, style = MaterialTheme.typography.labelSmall, fontSize = 10.sp, color = colors.textSecondary)
                    }
                    if (source.active) {
                        Box(Modifier.clip(SourceTagShape).background(colors.accentSoft).padding(horizontal = 5.dp, vertical = 1.dp)) {
                            Text("已启用", style = MaterialTheme.typography.labelSmall, fontSize = 10.sp, fontWeight = FontWeight.Medium, color = colors.accent)
                        }
                    }
                }
                if (metaLine.isNotBlank()) {
                    Text(metaLine, style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        if (!isLast) HorizontalDivider(Modifier.padding(start = 50.dp, end = 14.dp), thickness = 0.5.dp, color = colors.separator)
    }
}
