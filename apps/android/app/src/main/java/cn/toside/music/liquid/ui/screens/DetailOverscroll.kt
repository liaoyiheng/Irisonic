package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

@Composable
internal fun rememberDetailOverscroll(list: LazyListState, enabled: Boolean, maxPullDp: Dp = 80.dp): DetailOverscroll {
    val maxPull = with(LocalDensity.current) { maxPullDp.toPx() }
    val scope = rememberCoroutineScope()
    val overscroll = remember(list, maxPull, scope) { DetailOverscroll(list, maxPull, scope) }
    LaunchedEffect(overscroll, enabled) { if (!enabled) overscroll.reset() }
    return overscroll
}

internal class DetailOverscroll(
    private val list: LazyListState,
    private val limit: Float,
    private val scope: CoroutineScope,
) : NestedScrollConnection {
    var pull by mutableFloatStateOf(0f)
        private set
    private var settleJob: Job? = null

    fun reset() {
        settleJob?.cancel()
        settleJob = null
        pull = 0f
    }

    override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
        if (source != NestedScrollSource.UserInput || available.y >= 0f || pull <= 0f) return Offset.Zero
        settleJob?.cancel()
        val consumed = available.y.coerceAtLeast(-pull / DragDamping)
        pull = (pull + consumed * DragDamping).coerceAtLeast(0f)
        return Offset(0f, consumed)
    }

    override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
        if (source != NestedScrollSource.UserInput || available.y <= 0f || list.canScrollBackward) return Offset.Zero
        settleJob?.cancel()
        pull = (pull + available.y * DragDamping).coerceAtMost(limit)
        return Offset(0f, available.y)
    }

    override suspend fun onPreFling(available: Velocity): Velocity {
        val start = pull
        if (start > 0f) {
            settleJob?.cancel()
            settleJob = scope.launch {
                animate(start, 0f, animationSpec = spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow)) { v, _ ->
                    pull = v.coerceAtLeast(0f)
                }
            }
        }
        return Velocity.Zero
    }

    private companion object { const val DragDamping = 0.55f }
}
