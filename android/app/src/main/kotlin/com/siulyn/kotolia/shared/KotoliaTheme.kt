package com.siulyn.kotolia.shared

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// Colours come from the mascot: navy ink, sky blue for actions and coral for "where you are" in a film.
// Keep Palette.swift on iOS in step with these values.
private val day = lightColorScheme(
    primary = Color(0xFF0F5CB0), onPrimary = Color.White,
    primaryContainer = Color(0xFFD3E9FF), onPrimaryContainer = Color(0xFF083870),
    inversePrimary = Color(0xFF8CCBFF), surfaceTint = Color(0xFF0F5CB0),
    secondary = Color(0xFF3A5F8A), onSecondary = Color.White,
    secondaryContainer = Color(0xFFDCEBFA), onSecondaryContainer = Color(0xFF083870),
    tertiary = Color(0xFFC9402C), onTertiary = Color.White,
    tertiaryContainer = Color(0xFFFFE1D8), onTertiaryContainer = Color(0xFF6B1D10),
    background = Color(0xFFF3F6FB), onBackground = Color(0xFF0B1F38),
    surface = Color.White, onSurface = Color(0xFF0B1F38),
    surfaceDim = Color(0xFFDBE2EC), surfaceBright = Color.White,
    surfaceVariant = Color(0xFFE7EDF6), onSurfaceVariant = Color(0xFF536175),
    surfaceContainerLowest = Color.White, surfaceContainerLow = Color(0xFFFAFCFF),
    surfaceContainer = Color.White, surfaceContainerHigh = Color(0xFFF7FAFF),
    surfaceContainerHighest = Color(0xFFE8EFF9),
    inverseSurface = Color(0xFF203147), inverseOnSurface = Color(0xFFF4F7FC),
    outline = Color(0xFF718299), outlineVariant = Color(0xFFC5CFDD), scrim = Color(0xFF081526),
)

private val night = darkColorScheme(
    primary = Color(0xFF8CCBFF), onPrimary = Color(0xFF06284F),
    primaryContainer = Color(0xFF123F70), onPrimaryContainer = Color(0xFFD3E9FF),
    inversePrimary = Color(0xFF0F5CB0), surfaceTint = Color(0xFF8CCBFF),
    secondary = Color(0xFFADC9EE), onSecondary = Color(0xFF102D50),
    secondaryContainer = Color(0xFF233D66), onSecondaryContainer = Color(0xFFD8E7FF),
    tertiary = Color(0xFFFF9A85), onTertiary = Color(0xFF55150A),
    tertiaryContainer = Color(0xFF6F2618), onTertiaryContainer = Color(0xFFFFDDD4),
    background = Color(0xFF080E18), onBackground = Color(0xFFEAF0F9),
    surface = Color(0xFF131C2A), onSurface = Color(0xFFEAF0F9),
    surfaceDim = Color(0xFF080E18), surfaceBright = Color(0xFF354459),
    surfaceVariant = Color(0xFF2D3C50), onSurfaceVariant = Color(0xFFADB9CA),
    surfaceContainerLowest = Color(0xFF060A12), surfaceContainerLow = Color(0xFF101825),
    surfaceContainer = Color(0xFF182334), surfaceContainerHigh = Color(0xFF1F2C40),
    surfaceContainerHighest = Color(0xFF293950),
    inverseSurface = Color(0xFFEAF0F9), inverseOnSurface = Color(0xFF172538),
    outline = Color(0xFF8495AD), outlineVariant = Color(0xFF435064), scrim = Color.Black,
)

private val shapes = Shapes(
    extraSmall = RoundedCornerShape(10.dp), small = RoundedCornerShape(16.dp),
    medium = RoundedCornerShape(20.dp), large = RoundedCornerShape(24.dp),
    extraLarge = RoundedCornerShape(30.dp),
)

private val type = Typography().run {
    copy(
        displaySmall = displaySmall.copy(fontWeight = FontWeight.Black, fontSize = 38.sp, lineHeight = 44.sp, letterSpacing = (-.5).sp),
        headlineLarge = headlineLarge.copy(fontWeight = FontWeight.Black, letterSpacing = (-.4).sp),
        headlineMedium = headlineMedium.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = (-.3).sp),
        titleLarge = titleLarge.copy(fontWeight = FontWeight.Bold, fontSize = 21.sp),
        titleMedium = titleMedium.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.sp),
        titleSmall = titleSmall.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.sp),
        labelLarge = labelLarge.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.sp),
    )
}

@Composable
internal fun KotoliaTheme(dark: Boolean, content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (dark) night else day, shapes = shapes, typography = type) {
        CompositionLocalProvider(LocalIndication provides PressDim, content = content)
    }
}
