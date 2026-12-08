package cn.toside.music.liquid.ui.components

import android.content.Context
import android.os.SystemClock
import android.util.Log
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.toBitmap
import cn.toside.music.liquid.R
import cn.toside.music.liquid.data.model.SongListItem
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import coil.imageLoader
import coil.request.ImageRequest
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first

private const val SPLASH_TAG = "LaunchSplash"
private const val COVER_PREFETCH_COUNT = 6
private const val COVER_PREFETCH_SIZE_PX = 420
private const val ICON_BITMAP_SIZE_PX = 288
private const val EXIT_DURATION_MS = 340
private val PrismCoral = Color(0xFFFA2D48)
private val PrismViolet = Color(0xFF6C63FF)
private val PrismSky = Color(0xFF38BDF8)

@Composable
fun LaunchSplashOverlay(
    visible: Boolean,
    discoverItems: List<SongListItem>,
    discoverLoading: Boolean,
    discoverError: String?,
    onFinish: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val latestItems by rememberUpdatedState(discoverItems)
    val latestLoading by rememberUpdatedState(discoverLoading)
    val latestError by rememberUpdatedState(discoverError)
    val latestOnFinish by rememberUpdatedState(onFinish)
    var coversWarmed by remember { mutableStateOf(false) }
    var prefetchStarted by remember { mutableStateOf(false) }

    LaunchedEffect(visible, discoverItems.isNotEmpty()) {
        if (!visible || discoverItems.isEmpty() || prefetchStarted) return@LaunchedEffect
        prefetchStarted = true
        prefetchDiscoverCovers(context, discoverItems)
        coversWarmed = true
    }

    LaunchedEffect(visible) {
        if (!visible) return@LaunchedEffect
        val startMs = SystemClock.elapsedRealtime()
        delay(MIN_SPLASH_MS)
        val shortfall = MIN_SPLASH_MS - (SystemClock.elapsedRealtime() - startMs)
        if (shortfall > 0L) delay(shortfall)

        val remaining = (MAX_SPLASH_MS - (SystemClock.elapsedRealtime() - startMs)).coerceAtLeast(0L)
        if (remaining > 0L) {
            withTimeoutOrNull(remaining) {
                snapshotFlow {
                    val hasContent = latestItems.isNotEmpty()
                    LaunchSplashReadiness(hasContent, !latestLoading && !latestError.isNullOrBlank() && !hasContent, coversWarmed)
                }.first { shouldDismissLaunchSplash(SystemClock.elapsedRealtime() - startMs, it) }
            }
        }
        LaunchSplashSession.markCompleted()
        latestOnFinish()
    }

    AnimatedVisibility(
        visible = visible,
        enter = EnterTransition.None,
        exit = fadeOut(tween(EXIT_DURATION_MS)) + scaleOut(targetScale = 1.045f, animationSpec = tween(EXIT_DURATION_MS)),
        modifier = modifier.fillMaxSize(),
    ) { LaunchSplashContent() }
}

private suspend fun prefetchDiscoverCovers(context: Context, items: List<SongListItem>) {
    val urls = items.take(COVER_PREFETCH_COUNT).mapNotNull { it.img?.takeIf(String::isNotBlank) }
    if (urls.isEmpty()) return
    withTimeoutOrNull(COVER_PREFETCH_BUDGET_MS) {
        coroutineScope { urls.map { async(Dispatchers.IO) { executeCoverRequest(context, it) } }.awaitAll() }
    }
}

private suspend fun executeCoverRequest(context: Context, url: String) {
    try {
        context.imageLoader.execute(ImageRequest.Builder(context).data(url).size(COVER_PREFETCH_SIZE_PX).build())
    } catch (e: CancellationException) {
        throw e
    } catch (e: Throwable) {
        Log.d(SPLASH_TAG, "Cover warm-up skipped: ${e.message}")
    }
}

@Composable
private fun LaunchSplashContent() {
    val colors = LocalLiquidColors.current
    val entrance = remember { Animatable(0f) }
    LaunchedEffect(Unit) { entrance.animateTo(1f, tween(420, easing = FastOutSlowInEasing)) }

    val infinite = rememberInfiniteTransition(label = "splash_prism")
    val breath by infinite.animateFloat(
        0f, 1f, infiniteRepeatable(tween(2600, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "splash_breath",
    )
    val shimmer by infinite.animateFloat(
        -0.35f, 1.35f, infiniteRepeatable(tween(1500, easing = LinearEasing), RepeatMode.Restart), label = "splash_shimmer",
    )

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .pointerInput(Unit) { awaitPointerEventScope { while (true) awaitPointerEvent().changes.forEach { it.consume() } } },
    ) {
        PrismCausticBackdrop(isDark = colors.isDark, breath = breath)
        LaunchBrandCenter(progress = entrance.value, modifier = Modifier.align(Alignment.Center))
        LaunchShimmerCapsule(
            progress = shimmer,
            modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 36.dp),
        )
    }
}

@Composable
private fun PrismCausticBackdrop(isDark: Boolean, breath: Float) {
    val coralAlpha = (if (isDark) 0.16f else 0.09f) + 0.04f * breath
    val prismAlpha = (if (isDark) 0.14f else 0.08f) + 0.03f * (1f - breath)
    Canvas(modifier = Modifier.fillMaxSize()) {
        val minDim = size.minDimension
        val coralCenter = Offset(size.width * (0.34f + 0.04f * breath), size.height * (0.36f - 0.02f * breath))
        val coralColors = listOf(PrismCoral.copy(alpha = coralAlpha), Color.Transparent)
        drawCircle(Brush.radialGradient(coralColors, coralCenter, minDim * 0.72f), minDim * 0.72f, coralCenter)

        val prismCenter = Offset(size.width * (0.68f - 0.04f * breath), size.height * (0.56f + 0.02f * breath))
        val prismColors = listOf(PrismViolet.copy(alpha = prismAlpha), PrismSky.copy(alpha = prismAlpha * 0.65f), Color.Transparent)
        drawCircle(Brush.radialGradient(prismColors, prismCenter, minDim * 0.78f), minDim * 0.78f, prismCenter)
    }
}

@Composable
private fun LaunchBrandCenter(progress: Float, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    val context = LocalContext.current
    val iconBitmap = remember(context) {
        try {
            ContextCompat.getDrawable(context, R.mipmap.ic_launcher)
                ?.toBitmap(ICON_BITMAP_SIZE_PX, ICON_BITMAP_SIZE_PX)?.asImageBitmap()
        } catch (e: Throwable) {
            Log.w(SPLASH_TAG, "Launcher icon fallback: ${e.message}")
            null
        }
    }
    val pedestalShape = RoundedCornerShape(28.dp)
    val rimBrush = Brush.linearGradient(listOf(colors.glassRimTop, colors.glassRimBottom))

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
        modifier = modifier.graphicsLayer {
            val s = 0.92f + 0.08f * progress
            scaleX = s; scaleY = s; alpha = progress
        },
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(104.dp)
                .shadow(if (colors.isDark) 22.dp else 16.dp, pedestalShape, ambientColor = colors.glassShadow, spotColor = colors.glassShadow)
                .clip(pedestalShape).background(colors.glassTintDense).border(0.75.dp, rimBrush, pedestalShape),
        ) {
            if (iconBitmap != null) {
                Image(iconBitmap, contentDescription = "Irisonic", modifier = Modifier.size(84.dp).clip(RoundedCornerShape(18.dp)))
            } else {
                Icon(Icons.Rounded.GraphicEq, contentDescription = "Irisonic", tint = colors.accent, modifier = Modifier.size(44.dp))
            }
        }
        Spacer(Modifier.height(22.dp))
        Text("Irisonic", fontSize = 28.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.6.sp, color = colors.textPrimary)
        Spacer(Modifier.height(6.dp))
        Text("聆听纯粹之声", fontSize = 13.sp, letterSpacing = 1.sp, color = colors.textSecondary)
    }
}

@Composable
private fun LaunchShimmerCapsule(progress: Float, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    Canvas(modifier = modifier.width(56.dp).height(3.dp).clip(CircleShape)) {
        val radius = CornerRadius(size.height / 2f, size.height / 2f)
        drawRoundRect(color = colors.textTertiary.copy(alpha = 0.28f), cornerRadius = radius)
        val center = size.width * progress
        val bandHalf = size.width * 0.34f
        val sheen = Brush.horizontalGradient(
            listOf(Color.Transparent, colors.accent.copy(alpha = 0.85f), Color.Transparent), center - bandHalf, center + bandHalf,
        )
        drawRoundRect(brush = sheen, cornerRadius = radius)
    }
}
