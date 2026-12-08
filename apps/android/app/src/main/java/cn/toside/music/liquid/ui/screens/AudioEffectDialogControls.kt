package cn.toside.music.liquid.ui.screens

import android.view.WindowManager
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.error
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogWindowProvider
import cn.toside.music.liquid.ui.theme.LocalLiquidColors

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun LiquidEffectDialog(
    title: String,
    onDismiss: () -> Unit,
    actions: @Composable () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = LocalLiquidColors.current
    val shape = RoundedCornerShape(26.dp)
    Dialog(onDismissRequest = onDismiss) {
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        SideEffect { window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE) }
        Column(
            Modifier.widthIn(max = 420.dp).fillMaxWidth().clip(shape)
                .background(colors.surfaceElevated).border(0.5.dp, colors.separator, shape)
                .verticalScroll(rememberScrollState()).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(title, Modifier.semantics { heading() }, color = colors.textPrimary,
                style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            content()
            FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) { actions() }
        }
    }
}

@Composable
internal fun EffectTextInput(
    label: String,
    value: String,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    errorMessage: String? = null,
    onValueChange: (String) -> Unit,
) {
    val colors = LocalLiquidColors.current
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val borderColor = when {
        errorMessage != null -> colors.destructive
        focused -> colors.accent
        else -> colors.separator
    }
    BasicTextField(
        value = value,
        onValueChange = onValueChange,
        modifier = Modifier.fillMaxWidth().semantics {
            contentDescription = label
            if (errorMessage != null) error(errorMessage)
        },
        textStyle = MaterialTheme.typography.bodyLarge.copy(color = colors.textPrimary),
        keyboardOptions = keyboardOptions,
        singleLine = true,
        interactionSource = interaction,
        cursorBrush = SolidColor(if (errorMessage != null) colors.destructive else colors.accent),
        decorationBox = { innerTextField ->
            Column(Modifier.fillMaxWidth().heightIn(min = 54.dp)
                .background(colors.surface, EffectCardShape).border(1.dp, borderColor, EffectCardShape)
                .padding(horizontal = 12.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(label, Modifier.clearAndSetSemantics {},
                    color = if (errorMessage != null || focused) borderColor else colors.textSecondary,
                    style = MaterialTheme.typography.labelMedium)
                Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterStart) { innerTextField() }
            }
        },
    )
}
