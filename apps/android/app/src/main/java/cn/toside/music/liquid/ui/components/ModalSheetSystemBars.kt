package cn.toside.music.liquid.ui.components

import android.view.ViewParent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat

/**
 * True when the underlying screen behind a modal sheet is a full-screen dark surface
 * (such as the expanded fluid PlayerOverlay), so the modal Dialog window keeps white
 * status bar icons even while the app itself is in Light theme.
 */
val LocalDarkBackdrop = compositionLocalOf { false }

/**
 * Synchronizes status/navigation bar icon contrast on a ModalBottomSheet's Dialog window.
 * - Status bar icons follow [darkStatusBarBackdrop] (white icons when true, dark when false).
 * - Navigation bar icons follow [darkSheetSurface] so gesture/nav buttons stay legible on the sheet.
 */
@Composable
fun SyncModalSheetSystemBars(
    darkSheetSurface: Boolean,
    darkStatusBarBackdrop: Boolean = darkSheetSurface || LocalDarkBackdrop.current,
) {
    val view = LocalView.current
    SideEffect {
        val dialogWindow = findDialogWindow(view.parent) ?: return@SideEffect
        WindowCompat.getInsetsController(dialogWindow, view).apply {
            isAppearanceLightStatusBars = !darkStatusBarBackdrop
            isAppearanceLightNavigationBars = !darkSheetSurface
        }
    }
}

private fun findDialogWindow(start: ViewParent?): android.view.Window? {
    var current = start
    while (current != null) {
        if (current is DialogWindowProvider) return current.window
        current = current.parent
    }
    return null
}
