package cn.toside.music.liquid.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.MaterialStyle
import cn.toside.music.liquid.data.model.ThemeMode
import dev.chrisbanes.haze.HazeState

@Immutable
data class LiquidColors(
    val isDark: Boolean,
    val background: Color,
    val surface: Color,
    val surfaceElevated: Color,
    val accent: Color,
    val accentSoft: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val textTertiary: Color,
    val divider: Color,
    val glassTint: Color,
    val glassTintDense: Color,
    val glassRimTop: Color,
    val glassRimBottom: Color,
    val glassShadow: Color,
    val glassPillActive: Color,
    val badgeBg: Color,
    val chipBackground: Color,
    val glassBorder: Color,
    val destructive: Color,
    val success: Color,
    // v2 Liquid Glass & Immersive Semantic Tokens
    val glassBlurRadius: Dp = 30.dp,
    val glassDenseBlurRadius: Dp = 34.dp,
    val glassInnerGlow: Color = Color(0x66FFFFFF),
    val glassFallbackTint: Color = Color(0xEEFFFFFF),
    val rowHighlight: Color = Color(0x0F000000),
    val immersiveTextPrimary: Color = Color(0xFFFDFDFF),
    val immersiveTextSecondary: Color = Color(0xB8FFFFFF),
    val immersiveTextTertiary: Color = Color(0x94FFFFFF),
    val immersiveDivider: Color = Color(0x24FFFFFF),
    val immersiveRowHighlight: Color = Color(0x1AFFFFFF),
    val immersiveGlassTint: Color = Color(0x57141418),
    val immersiveGlassBorder: Color = Color(0x38FFFFFF),
    val immersiveControlTint: Color = Color(0x29FFFFFF),
    val immersiveControlBorder: Color = Color(0x33FFFFFF),
    val groupedBackground: Color = Color(0xFFF2F2F7),
    val separatorOpaque: Color = Color(0xFFC6C6C8),
    val tertiaryBackground: Color = if (isDark) Color(0xFF2C2C2E) else Color(0xFFFFFFFF),
    val separator: Color = if (isDark) Color(0x52545458) else Color(0x2E3C3C43),
)

val LightLiquidColors = LiquidColors(
    isDark = false,
    background = Color(0xFFFFFFFF),
    surface = Color(0xFFF2F2F7),
    surfaceElevated = Color(0xFFFFFFFF),
    accent = Color(0xFFFA2D48),
    accentSoft = Color(0x1AFA2D48),
    textPrimary = Color(0xFF000000),
    textSecondary = Color(0x993C3C43),
    textTertiary = Color(0x4D3C3C43),
    divider = Color(0x4A3C3C43),
    // Elevated milky translucency prevents scrolling list text from bleeding gray
    glassTint = Color(0xD6FFFFFF),
    glassTintDense = Color(0xEBFFFFFF),
    glassRimTop = Color(0xFAFFFFFF),
    glassRimBottom = Color(0x4AD4D8E4),
    glassShadow = Color(0x1F0A0E1A),
    glassPillActive = Color(0x11000000),
    badgeBg = Color(0x10000000),
    chipBackground = Color(0x10000000),
    glassBorder = Color(0x1E000000),
    destructive = Color(0xFFFF3B30),
    success = Color(0xFF34C759),
    glassBlurRadius = 30.dp,
    glassDenseBlurRadius = 34.dp,
    glassInnerGlow = Color(0x66FFFFFF),
    glassFallbackTint = Color(0xEEFFFFFF),
    rowHighlight = Color(0x0F000000),
    immersiveTextPrimary = Color(0xFFFDFDFF),
    immersiveTextSecondary = Color(0xB8FFFFFF),
    immersiveTextTertiary = Color(0x94FFFFFF),
    immersiveDivider = Color(0x24FFFFFF),
    immersiveRowHighlight = Color(0x1AFFFFFF),
    immersiveGlassTint = Color(0x57141418),
    immersiveGlassBorder = Color(0x38FFFFFF),
    immersiveControlTint = Color(0x29FFFFFF),
    immersiveControlBorder = Color(0x33FFFFFF),
)

val DarkLiquidColors = LiquidColors(
    isDark = true,
    background = Color(0xFF000000),
    surface = Color(0xFF1C1C1E),
    surfaceElevated = Color(0xFF2C2C2E),
    accent = Color(0xFFFF375F),
    accentSoft = Color(0x28FF375F),
    textPrimary = Color(0xFFFFFFFF),
    textSecondary = Color(0x99EBEBF5),
    textTertiary = Color(0x4DEBEBF5),
    divider = Color(0x99545458),
    groupedBackground = Color(0xFF000000),
    separatorOpaque = Color(0xFF38383A),
    // Layered obsidian glass with crisp top edge highlight
    glassTint = Color(0xB416161F),
    glassTintDense = Color(0xDC1A1A24),
    glassRimTop = Color(0x5CFFFFFF),
    glassRimBottom = Color(0x1AFFFFFF),
    glassShadow = Color(0x73000000),
    glassPillActive = Color(0x28FFFFFF),
    badgeBg = Color(0x1AFFFFFF),
    chipBackground = Color(0x1AFFFFFF),
    glassBorder = Color(0x2EFFFFFF),
    destructive = Color(0xFFFF453A),
    success = Color(0xFF30D158),
    glassBlurRadius = 30.dp,
    glassDenseBlurRadius = 34.dp,
    glassInnerGlow = Color(0x24FFFFFF),
    glassFallbackTint = Color(0xE0181822),
    rowHighlight = Color(0x1AFFFFFF),
    immersiveTextPrimary = Color(0xFFFDFDFF),
    immersiveTextSecondary = Color(0xB8FFFFFF),
    immersiveTextTertiary = Color(0x94FFFFFF),
    immersiveDivider = Color(0x24FFFFFF),
    immersiveRowHighlight = Color(0x1AFFFFFF),
    immersiveGlassTint = Color(0x57141418),
    immersiveGlassBorder = Color(0x38FFFFFF),
    immersiveControlTint = Color(0x29FFFFFF),
    immersiveControlBorder = Color(0x33FFFFFF),
)

val LocalLiquidColors = staticCompositionLocalOf { LightLiquidColors }
val LocalMaterialStyle = staticCompositionLocalOf { MaterialStyle.LIQUID_GLASS }
val LocalHazeState = staticCompositionLocalOf<HazeState?> { null }

object LiquidTypeScale {
    val largeTitle = style(34, 41, FontWeight.Bold)
    val title1 = style(28, 34, FontWeight.Bold)
    val title2 = style(22, 28, FontWeight.Bold)
    val title3 = style(20, 25, FontWeight.SemiBold)
    val headline = style(17, 22, FontWeight.SemiBold)
    val body = style(17, 22, FontWeight.Normal)
    val callout = style(16, 21, FontWeight.Normal)
    val subhead = style(15, 20, FontWeight.Normal)
    val footnote = style(13, 18, FontWeight.Normal)
    val caption1 = style(12, 16, FontWeight.Normal)
    val caption2 = style(11, 13, FontWeight.Normal)

    private fun style(size: Int, lineHeight: Int, weight: FontWeight): TextStyle = TextStyle(
        fontSize = size.sp,
        lineHeight = lineHeight.sp,
        fontWeight = weight,
    )
}

fun TextStyle.tabularNums(): TextStyle = copy(fontFeatureSettings = "tnum")

fun concentricCornerRadius(outerRadius: Dp, padding: Dp, minimum: Dp = 8.dp): Dp =
    (outerRadius - padding).coerceAtLeast(minimum)

fun concentricRoundedShape(outerRadius: Dp, padding: Dp, minimum: Dp = 8.dp): RoundedCornerShape =
    RoundedCornerShape(concentricCornerRadius(outerRadius, padding, minimum))

private val LiquidTypography = Typography(
    displaySmall = LiquidTypeScale.largeTitle.copy(letterSpacing = (-0.6).sp),
    headlineMedium = LiquidTypeScale.title2.copy(letterSpacing = (-0.4).sp),
    titleLarge = LiquidTypeScale.title3.copy(letterSpacing = (-0.3).sp),
    titleMedium = LiquidTypeScale.headline.copy(letterSpacing = (-0.15).sp),
    bodyLarge = LiquidTypeScale.body,
    bodyMedium = LiquidTypeScale.footnote,
    labelMedium = LiquidTypeScale.caption1.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.2.sp),
    labelSmall = LiquidTypeScale.caption2.copy(fontWeight = FontWeight.Bold, letterSpacing = 0.4.sp),
)

@Composable
fun LxLiquidTheme(
    themeMode: ThemeMode,
    materialStyle: MaterialStyle,
    hazeState: HazeState?,
    content: @Composable () -> Unit,
) {
    val systemDark = isSystemInDarkTheme()
    val isDark = when (themeMode) {
        ThemeMode.LIGHT -> false
        ThemeMode.DARK -> true
        ThemeMode.SYSTEM -> systemDark
    }
    val colors = if (isDark) DarkLiquidColors else LightLiquidColors

    val materialScheme = if (isDark) {
        darkColorScheme(
            primary = colors.accent,
            background = colors.background,
            surface = colors.surface,
            onPrimary = Color.White,
            onBackground = colors.textPrimary,
            onSurface = colors.textPrimary,
            surfaceVariant = colors.surfaceElevated,
            onSurfaceVariant = colors.textSecondary,
        )
    } else {
        lightColorScheme(
            primary = colors.accent,
            background = colors.background,
            surface = colors.surface,
            onPrimary = Color.White,
            onBackground = colors.textPrimary,
            onSurface = colors.textPrimary,
            surfaceVariant = colors.surfaceElevated,
            onSurfaceVariant = colors.textSecondary,
        )
    }

    CompositionLocalProvider(
        LocalLiquidColors provides colors,
        LocalMaterialStyle provides materialStyle,
        LocalHazeState provides hazeState,
    ) {
        MaterialTheme(
            colorScheme = materialScheme,
            typography = LiquidTypography,
            content = content,
        )
    }
}
