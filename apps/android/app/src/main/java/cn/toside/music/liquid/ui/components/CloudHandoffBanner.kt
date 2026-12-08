package cn.toside.music.liquid.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.*
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.cloud.CloudHandoffState
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.adaptive.LiquidWidthSizeClass
import cn.toside.music.liquid.ui.adaptive.LiquidWindowClass
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Locale
import kotlin.math.abs

private fun formatHandoffPos(ms: Long): String {
    val totalSec = (ms / 1000L).coerceAtLeast(0L)
    return String.format(Locale.US, "%02d:%02d", totalSec / 60L, totalSec % 60L)
}

@Composable
fun CloudHandoffBannerOverlay(
    vm: MainViewModel, visible: Boolean, hasTrack: Boolean, windowClass: LiquidWindowClass, modifier: Modifier = Modifier,
) {
    val handoff by vm.cloudHandoff.collectAsState()
    val compact = windowClass.widthSizeClass == LiquidWidthSizeClass.Compact
    val bottomPadding = when { compact && hasTrack -> 150.dp; compact -> 84.dp; hasTrack -> 76.dp; else -> 16.dp }
    AnimatedVisibility(
        visible = visible && handoff != null,
        enter = slideInVertically(LiquidMotion.springGentle()) { it / 2 } + fadeIn(tween(200)),
        exit = slideOutVertically(LiquidMotion.springGentle()) { it / 2 } + fadeOut(tween(160)),
        modifier = modifier.navigationBarsPadding().padding(bottom = bottomPadding, start = 14.dp, end = 14.dp),
    ) { handoff?.let { CloudHandoffBanner(it, vm::cloudResumeHandoff, vm::cloudDismissHandoff) } }
}

@Composable
fun CloudHandoffBanner(handoff: CloudHandoffState, onResume: () -> Unit, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    val scope = rememberCoroutineScope()
    val offsetX = remember(handoff.deviceId, handoff.track.id) { Animatable(0f) }
    val dismissThresholdPx = with(LocalDensity.current) { 108.dp.toPx() }
    val pulseAlpha by rememberInfiniteTransition(label = "handoff_pulse").animateFloat(
        initialValue = 0.52f, targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(1300, easing = FastOutSlowInEasing), RepeatMode.Reverse),
        label = "handoff_icon_alpha",
    )
    val icon = remember(handoff.platform) {
        val p = handoff.platform.lowercase(Locale.ROOT)
        when {
            "android" in p -> Icons.Rounded.PhoneAndroid
            "ios" in p || "iphone" in p -> Icons.Rounded.PhoneIphone
            "win" in p || "mac" in p || "linux" in p || "desktop" in p -> Icons.Rounded.Computer
            else -> Icons.Rounded.Devices
        }
    }
    val deviceLabel = handoff.deviceName.ifBlank { "另一台设备" }

    LiquidGlassSurface(
        shape = RoundedCornerShape(20.dp), dense = true, blurRadius = 28.dp,
        modifier = modifier.widthIn(max = 560.dp).fillMaxWidth()
            .graphicsLayer {
                translationX = offsetX.value
                alpha = (1f - abs(offsetX.value) / (dismissThresholdPx * 2.1f)).coerceIn(0.25f, 1f)
            }
            .pointerInput(handoff.deviceId, handoff.track.id) {
                detectHorizontalDragGestures(
                    onHorizontalDrag = { _, dragAmount -> scope.launch { offsetX.snapTo(offsetX.value + dragAmount) } },
                    onDragEnd = {
                        scope.launch {
                            if (abs(offsetX.value) >= dismissThresholdPx) {
                                offsetX.animateTo(if (offsetX.value > 0f) dismissThresholdPx * 3f else -dismissThresholdPx * 3f, LiquidMotion.SpringSnappy)
                                onDismiss()
                            } else offsetX.animateTo(0f, LiquidMotion.SpringBouncy)
                        }
                    },
                    onDragCancel = { scope.launch { offsetX.animateTo(0f, LiquidMotion.SpringBouncy) } },
                )
            },
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Box(Modifier.size(34.dp).clip(CircleShape).background(colors.accentSoft), contentAlignment = Alignment.Center) {
                Icon(icon, null, tint = colors.accent, modifier = Modifier.size(18.dp).graphicsLayer { alpha = pulseAlpha })
            }
            Column(Modifier.weight(1f)) {
                Text(
                    text = "来自「$deviceLabel」· ${handoff.track.name} ${formatHandoffPos(handoff.positionMs)}",
                    style = MaterialTheme.typography.bodyMedium.tabularNums(), fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
                if (handoff.track.singer.isNotBlank()) {
                    Text(handoff.track.singer, style = MaterialTheme.typography.labelSmall, fontSize = 11.sp, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            Box(
                modifier = Modifier.clip(CircleShape).background(colors.accent)
                    .liquidPress(shape = CircleShape, pressedScale = 0.94f, onClick = onResume).padding(horizontal = 12.dp, vertical = 6.dp),
            ) {
                Text("接着听", style = MaterialTheme.typography.labelMedium, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = Color.White)
            }
            Box(Modifier.size(28.dp).clip(CircleShape).background(colors.badgeBg).bouncyClick(onClick = onDismiss), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Close, "关闭接力", tint = colors.textSecondary, modifier = Modifier.size(15.dp))
            }
        }
    }
}

@Composable
fun CloudIncomingShareToastOverlay(vm: MainViewModel, forceDark: Boolean, modifier: Modifier = Modifier) {
    val incoming by vm.cloudIncomingShareToast.collectAsState()
    LaunchedEffect(incoming) { if (incoming != null) { delay(4500L); vm.cloudDismissIncomingToast() } }
    AnimatedVisibility(
        visible = incoming != null,
        enter = slideInVertically(LiquidMotion.springGentle()) { -it } + fadeIn(tween(180)),
        exit = slideOutVertically(tween(180)) { -it } + fadeOut(tween(150)),
        modifier = modifier.statusBarsPadding().padding(top = 12.dp, start = 18.dp, end = 18.dp),
    ) {
        incoming?.let { share ->
            val colors = LocalLiquidColors.current
            val sender = share.sender.nickname.ifBlank { share.sender.username }
            val group = share.groupName?.takeIf { it.isNotBlank() }?.let { "[$it] " } ?: ""
            val title = "$group$sender 分享了「${share.title.ifBlank { share.trackPreview?.name.orEmpty() }}」"
            LiquidGlassSurface(
                shape = CircleShape, dense = true, darkOverride = if (forceDark) true else null, blurRadius = 28.dp,
                modifier = Modifier.widthIn(max = 420.dp).bouncyClick { vm.cloudDismissIncomingToast(); vm.openCloudShareInbox() },
            ) {
                Row(Modifier.padding(horizontal = 14.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.CardGiftcard, null, tint = colors.accent, modifier = Modifier.size(17.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(title, style = MaterialTheme.typography.bodyMedium, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = if (forceDark) Color.White else colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                    Spacer(Modifier.width(10.dp))
                    Text("查看", style = MaterialTheme.typography.labelMedium, fontSize = 12.5.sp, fontWeight = FontWeight.Bold, color = colors.accent)
                }
            }
        }
    }
}
