package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.CreateNewFolder
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.PushPin
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.LibraryPin
import cn.toside.music.liquid.data.model.LibraryPinType
import cn.toside.music.liquid.data.model.MAX_LIBRARY_PINS
import cn.toside.music.liquid.data.model.PinTapAction
import cn.toside.music.liquid.data.model.PlaylistFolder
import cn.toside.music.liquid.data.model.UserPlaylist
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.LiquidPopoverItem
import cn.toside.music.liquid.ui.components.LiquidPopoverMenu
import cn.toside.music.liquid.ui.components.liquidCardPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import cn.toside.music.liquid.ui.theme.tabularNums

private val LibraryPinRadius = 18.dp
private val LibraryPinBadgeInset = 8.dp
private val FolderHeaderRadius = 16.dp

@Composable
internal fun LibraryPinsSection(
    pins: List<LibraryPin>,
    columns: Int,
    onExecute: (LibraryPin) -> Unit,
    onActionChange: (String, PinTapAction) -> Unit,
    onUnpin: (String) -> Unit,
) {
    if (pins.isEmpty()) return
    val visiblePins = pins.take(MAX_LIBRARY_PINS)
    val colors = LocalLiquidColors.current
    Column(Modifier.fillMaxWidth().padding(top = 14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            "已置顶（${visiblePins.size}/$MAX_LIBRARY_PINS）", Modifier.semantics { heading() },
            color = colors.textPrimary, style = MaterialTheme.typography.titleLarge.tabularNums(),
        )
        visiblePins.chunked(columns).forEach { row ->
            PageGridRow(row, columns) { pin, modifier ->
                key(pin.id) { LibraryPinCard(pin, onExecute, onActionChange, onUnpin, modifier) }
            }
        }
    }
}

@Composable
private fun LibraryPinCard(
    pin: LibraryPin,
    onExecute: (LibraryPin) -> Unit,
    onActionChange: (String, PinTapAction) -> Unit,
    onUnpin: (String) -> Unit,
    modifier: Modifier,
) {
    val colors = LocalLiquidColors.current
    val menu = remember { mutableStateOf(false) }
    val isLocal = pin.type == LibraryPinType.LOCAL_PLAYLIST
    val actions = if (isLocal) PinTapAction.entries else listOf(PinTapAction.OPEN)
    val activeAction = if (isLocal) pin.tapAction else PinTapAction.OPEN
    val subtitle = pin.subtitle.ifBlank {
        when (pin.type) {
            LibraryPinType.LOCAL_PLAYLIST -> "本地歌单"
            LibraryPinType.ONLINE_PLAYLIST -> "在线歌单"
            LibraryPinType.LEADERBOARD -> "排行榜"
        }
    }
    val menuItems = actions.map { action ->
        LiquidPopoverItem(
            id = action.name,
            title = if (action == PinTapAction.PLAY) "立即播放" else action.label,
            selected = action == activeAction,
        ) { onActionChange(pin.id, action) }
    } + LiquidPopoverItem("unpin", "取消置顶", icon = Icons.Rounded.PushPin, showDividerAbove = true) { onUnpin(pin.id) }
    val shape = RoundedCornerShape(LibraryPinRadius)
    Column(
        modifier.clip(shape).background(colors.surfaceElevated)
            .liquidCardPress(shape = shape, onLongClick = { menu.value = true }) { onExecute(pin) },
    ) {
        Box(Modifier.fillMaxWidth().aspectRatio(1.6f)) {
            CoverArt(pin.coverUrl, Modifier.fillMaxSize(), cornerRadius = 0.dp, placeholderSeed = pin.id)
            Text(
                text = if (activeAction == PinTapAction.SHUFFLE) "随机" else activeAction.label,
                modifier = Modifier.align(Alignment.BottomStart).padding(LibraryPinBadgeInset)
                    .clip(concentricRoundedShape(LibraryPinRadius, LibraryPinBadgeInset))
                    .background(Color.Black.copy(alpha = 0.65f)).padding(horizontal = 8.dp, vertical = 3.dp),
                color = Color.White, style = MaterialTheme.typography.labelSmall,
            )
            LibraryMoreMenu(menuItems, "${pin.title}的置顶选项", Modifier.align(Alignment.TopEnd), onArtwork = true, expanded = menu)
        }
        Column(Modifier.padding(horizontal = 10.dp, vertical = 8.dp)) {
            Text(pin.title, color = colors.textPrimary, style = MaterialTheme.typography.titleSmall,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(subtitle, color = colors.textSecondary, style = MaterialTheme.typography.bodySmall,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

internal fun LazyListScope.PlaylistFoldersSection(
    folders: List<PlaylistFolder>,
    playlistsById: Map<String, UserPlaylist>,
    columns: Int,
    expandedIds: List<String>,
    onToggleFolder: (String) -> Unit,
    onRenameFolder: (PlaylistFolder) -> Unit,
    onDeleteFolder: (PlaylistFolder) -> Unit,
    playlistCard: @Composable (UserPlaylist, Modifier) -> Unit,
) {
    folders.forEach { folder ->
        val children = folder.playlistIds.mapNotNull(playlistsById::get)
        val expanded = folder.id in expandedIds
        item(key = "folder:${folder.id}") {
            PlaylistFolderHeader(folder, children.size, expanded, { onToggleFolder(folder.id) },
                { onRenameFolder(folder) }, { onDeleteFolder(folder) })
        }
        if (expanded) {
            itemsIndexed(children.chunked(columns), key = { index, _ -> "folder:${folder.id}:row:$index" }) { _, row ->
                PageGridRow(row, columns, Modifier.padding(top = 4.dp, bottom = 10.dp)) { playlist, modifier ->
                    key(playlist.id) { playlistCard(playlist, modifier) }
                }
            }
        }
    }
}

@Composable
private fun PlaylistFolderHeader(
    folder: PlaylistFolder,
    playlistCount: Int,
    expanded: Boolean,
    onToggle: () -> Unit,
    onRename: () -> Unit,
    onDelete: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val items = listOf(
        LiquidPopoverItem("rename-folder", "重命名", icon = Icons.Rounded.Edit, onClick = onRename),
        LiquidPopoverItem("delete-folder", "删除文件夹", subtitle = "歌单将移回根目录", icon = Icons.Rounded.DeleteOutline,
            destructive = true, showDividerAbove = true, onClick = onDelete),
    )
    Row(
        Modifier.fillMaxWidth().padding(vertical = 4.dp).clip(RoundedCornerShape(FolderHeaderRadius))
            .background(colors.surfaceElevated),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            Modifier.weight(1f).heightIn(min = 52.dp)
                .clickable(role = Role.Button, onClickLabel = if (expanded) "收起文件夹" else "展开文件夹", onClick = onToggle)
                .padding(start = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Rounded.Folder, null, tint = colors.accent, modifier = Modifier.size(22.dp))
            Text(folder.name, Modifier.weight(1f), color = colors.textPrimary,
                style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("$playlistCount 个歌单", color = colors.textSecondary, style = MaterialTheme.typography.labelSmall.tabularNums())
            Icon(if (expanded) Icons.Rounded.ExpandMore else Icons.Rounded.ChevronRight, null,
                tint = colors.textTertiary, modifier = Modifier.size(18.dp))
        }
        LibraryMoreMenu(items, "${folder.name}的文件夹选项")
    }
}

@Composable
internal fun LibraryMoreMenu(
    items: List<LiquidPopoverItem>,
    description: String,
    modifier: Modifier = Modifier,
    onArtwork: Boolean = false,
    expanded: MutableState<Boolean> = remember { mutableStateOf(false) },
) {
    val tint = if (onArtwork) Color.White else LocalLiquidColors.current.textSecondary
    Box(modifier) {
        IconButton(onClick = { expanded.value = true }, modifier = Modifier.size(48.dp)) {
            Box(
                Modifier.size(32.dp).clip(CircleShape)
                    .background(if (onArtwork) Color.Black.copy(alpha = 0.52f) else Color.Transparent),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Rounded.MoreHoriz, description, Modifier.size(20.dp), tint = tint)
            }
        }
        LiquidPopoverMenu(expanded.value, { expanded.value = false }, items)
    }
}

internal fun libraryPinAction(
    playlistId: String,
    title: String,
    playlist: UserPlaylist?,
    pins: List<LibraryPin>,
    onToggle: (LibraryPin) -> Unit,
): LiquidPopoverItem {
    val existing = pins.firstOrNull { it.type == LibraryPinType.LOCAL_PLAYLIST && it.targetId == playlistId }
    val pin = existing ?: LibraryPin(
        id = "local:$playlistId", title = title, subtitle = "${playlist?.trackCount ?: 0} 首歌曲",
        coverUrl = playlist?.coverUrl, type = LibraryPinType.LOCAL_PLAYLIST, targetId = playlistId,
    )
    return LiquidPopoverItem("toggle-pin", if (existing == null) "置顶到资料库" else "取消置顶", icon = Icons.Rounded.PushPin) {
        onToggle(pin)
    }
}

@Composable
internal fun MyPlaylistsHeading(onCreatePlaylist: () -> Unit, onCreateFolder: () -> Unit) {
    val colors = LocalLiquidColors.current
    Row(
        Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("我的歌单", Modifier.weight(1f).semantics { heading() },
            color = colors.textPrimary, style = MaterialTheme.typography.titleLarge)
        TextButton(onClick = onCreatePlaylist) {
            Icon(Icons.Rounded.Add, null, tint = colors.accent, modifier = Modifier.size(18.dp))
            Text("新建歌单", Modifier.padding(start = 4.dp), color = colors.accent)
        }
        IconButton(onClick = onCreateFolder) {
            Icon(Icons.Rounded.CreateNewFolder, "新建文件夹", tint = colors.accent)
        }
    }
}

@Composable
internal fun DeleteFolderDialog(folder: PlaylistFolder, onDismiss: () -> Unit, onDelete: () -> Unit) {
    val colors = LocalLiquidColors.current
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("删除文件夹") },
        text = { Text("删除「${folder.name}」后，里面的歌单会移回根目录。") },
        confirmButton = {
            TextButton(onClick = { onDelete(); onDismiss() }) { Text("删除文件夹", color = colors.destructive) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("取消") } },
    )
}

@Composable
internal fun CreateFolderDialog(onDismiss: () -> Unit, onCreate: (String) -> Unit) {
    LibraryNameDialog("新建文件夹", "创建", "输入文件夹名称", onDismiss = onDismiss, onConfirm = onCreate)
}

@Composable
internal fun RenameFolderDialog(folder: PlaylistFolder, onDismiss: () -> Unit, onRename: (String) -> Unit) {
    key(folder.id) {
        LibraryNameDialog("重命名文件夹", "保存", "输入文件夹名称", folder.name, onDismiss, onRename)
    }
}

@Composable
internal fun LibraryNameDialog(
    title: String,
    confirmLabel: String,
    placeholder: String,
    initialName: String = "",
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    val colors = LocalLiquidColors.current
    var name by rememberSaveable(initialName) { mutableStateOf(initialName) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title, fontWeight = FontWeight.Bold) },
        text = {
            OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), singleLine = true,
                placeholder = { Text(placeholder) })
        },
        confirmButton = {
            TextButton(enabled = name.isNotBlank(), onClick = { onConfirm(name.trim()); onDismiss() }) {
                Text(confirmLabel, color = if (name.isNotBlank()) colors.accent else colors.textTertiary, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("取消") } },
    )
}

@Composable
internal fun MovePlaylistToFolderDialog(
    playlist: UserPlaylist,
    folders: List<PlaylistFolder>,
    onDismiss: () -> Unit,
    onMove: (String?) -> Unit,
) {
    val currentFolderId = folders.firstOrNull { playlist.id in it.playlistIds }?.id
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("移动到文件夹", fontWeight = FontWeight.Bold) },
        text = {
            LazyColumn(Modifier.fillMaxWidth().heightIn(max = 320.dp).selectableGroup()) {
                item(key = "root") {
                    FolderChoice("移出文件夹（根目录）", currentFolderId == null) { onMove(null); onDismiss() }
                }
                items(folders, key = { "folder:${it.id}" }) { folder ->
                    FolderChoice(folder.name, currentFolderId == folder.id) { onMove(folder.id); onDismiss() }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("取消") } },
    )
}

@Composable
private fun FolderChoice(label: String, selected: Boolean, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp)
            .selectable(selected, role = Role.RadioButton, onClick = onClick).padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        RadioButton(selected, onClick = null)
        Text(label, color = colors.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}
