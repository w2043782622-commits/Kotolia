package com.siulyn.kotolia.shared

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp

// Keep every elevation and selection on the same palette as the grouped settings pages.
private val day = lightColorScheme(
    primary = Color(0xFF0669D6), onPrimary = Color.White,
    primaryContainer = Color(0xFFDFEDFF), onPrimaryContainer = Color(0xFF103D7E),
    inversePrimary = Color(0xFF96C3FF), surfaceTint = Color(0xFF0669D6),
    secondary = Color(0xFF375F93), onSecondary = Color.White,
    secondaryContainer = Color(0xFFE4EFFF), onSecondaryContainer = Color(0xFF114EA5),
    tertiary = Color(0xFF226879), onTertiary = Color.White,
    tertiaryContainer = Color(0xFFD9F1F7), onTertiaryContainer = Color(0xFF144958),
    background = Color(0xFFF4F6FA), onBackground = Color(0xFF14243A),
    surface = Color.White, onSurface = Color(0xFF14243A),
    surfaceDim = Color(0xFFDBE2EC), surfaceBright = Color.White,
    surfaceVariant = Color(0xFFE7EDF6), onSurfaceVariant = Color(0xFF536175),
    surfaceContainerLowest = Color.White, surfaceContainerLow = Color(0xFFFAFCFF),
    surfaceContainer = Color.White, surfaceContainerHigh = Color(0xFFF7FAFF),
    surfaceContainerHighest = Color(0xFFE8EFF9),
    inverseSurface = Color(0xFF203147), inverseOnSurface = Color(0xFFF4F7FC),
    outline = Color(0xFF718299), outlineVariant = Color(0xFFC5CFDD), scrim = Color(0xFF081526),
)

private val night = darkColorScheme(
    primary = Color(0xFF96C3FF), onPrimary = Color(0xFF092654),
    primaryContainer = Color(0xFF1E4273), onPrimaryContainer = Color(0xFFD8E7FF),
    inversePrimary = Color(0xFF0669D6), surfaceTint = Color(0xFF96C3FF),
    secondary = Color(0xFFADC9EE), onSecondary = Color(0xFF102D50),
    secondaryContainer = Color(0xFF233D66), onSecondaryContainer = Color(0xFFD8E7FF),
    tertiary = Color(0xFF98D4E3), onTertiary = Color(0xFF003641),
    tertiaryContainer = Color(0xFF1C4956), onTertiaryContainer = Color(0xFFC3F0FC),
    background = Color(0xFF10141B), onBackground = Color(0xFFEAF0F9),
    surface = Color(0xFF1B222E), onSurface = Color(0xFFEAF0F9),
    surfaceDim = Color(0xFF10141B), surfaceBright = Color(0xFF354459),
    surfaceVariant = Color(0xFF2D3C50), onSurfaceVariant = Color(0xFFADB9CA),
    surfaceContainerLowest = Color(0xFF0B1017), surfaceContainerLow = Color(0xFF171E29),
    surfaceContainer = Color(0xFF202A38), surfaceContainerHigh = Color(0xFF263345),
    surfaceContainerHighest = Color(0xFF2D3C50),
    inverseSurface = Color(0xFFEAF0F9), inverseOnSurface = Color(0xFF172538),
    outline = Color(0xFF8495AD), outlineVariant = Color(0xFF435064), scrim = Color.Black,
)

private val shapes = Shapes(
    extraSmall = RoundedCornerShape(10.dp), small = RoundedCornerShape(16.dp),
    medium = RoundedCornerShape(20.dp), large = RoundedCornerShape(24.dp),
    extraLarge = RoundedCornerShape(30.dp),
)

@Composable
internal fun KotoliaTheme(dark: Boolean, content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (dark) night else day, shapes = shapes, content = content)
}
