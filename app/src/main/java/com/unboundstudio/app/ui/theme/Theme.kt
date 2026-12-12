package com.unboundstudio.app.ui.theme

import androidx.compose.foundation.Image
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.unboundstudio.app.R

/**
 * Paleta oficial de VertilRealms: obsidiana profunda + ámbar de forja.
 */
private val VertilObsidianBg = Color(0xFF0B0E14)
private val VertilObsidianSurface = Color(0xFF141923)
private val VertilObsidianSurfaceElevated = Color(0xFF1C2331)
private val VertilAmberPrimary = Color(0xFFFF7A00)
private val VertilAmberBright = Color(0xFFFFA726)
private val VertilAmberContainer = Color(0xFF3A2108)
private val VertilSilverText = Color(0xFFF4F6FA)
private val VertilMutedText = Color(0xFF9BA6B8)
private val VertilOutline = Color(0xFF2D3748)
private val VertilErrorRed = Color(0xFFFF5252)
private val VertilSuccessGreen = Color(0xFF38D399)

val SpaceGroteskFontFamily = FontFamily(
    Font(R.font.space_grotesk, FontWeight.Normal),
    Font(R.font.space_grotesk, FontWeight.SemiBold),
    Font(R.font.space_grotesk, FontWeight.Bold),
)

val PlusJakartaFontFamily = FontFamily(
    Font(R.font.plus_jakarta_sans, FontWeight.Normal),
    Font(R.font.plus_jakarta_sans, FontWeight.Medium),
    Font(R.font.plus_jakarta_sans, FontWeight.SemiBold),
)

val JetBrainsMonoFontFamily = FontFamily(
    Font(R.font.jetbrains_mono, FontWeight.Normal),
    Font(R.font.jetbrains_mono, FontWeight.Medium),
)

val VertilRealmsColorScheme = darkColorScheme(
    primary = VertilAmberPrimary,
    onPrimary = VertilObsidianBg,
    primaryContainer = VertilAmberContainer,
    onPrimaryContainer = VertilAmberBright,
    secondary = VertilAmberBright,
    onSecondary = VertilObsidianBg,
    secondaryContainer = VertilObsidianSurfaceElevated,
    onSecondaryContainer = VertilSilverText,
    tertiary = VertilSuccessGreen,
    onTertiary = VertilObsidianBg,
    background = VertilObsidianBg,
    onBackground = VertilSilverText,
    surface = VertilObsidianSurface,
    onSurface = VertilSilverText,
    surfaceVariant = VertilObsidianSurfaceElevated,
    onSurfaceVariant = VertilMutedText,
    outline = VertilOutline,
    outlineVariant = VertilAmberPrimary.copy(alpha = 0.28f),
    error = VertilErrorRed,
    onError = VertilObsidianBg,
)

val VertilRealmsTypography = Typography(
    headlineSmall = TextStyle(
        fontFamily = SpaceGroteskFontFamily,
        fontWeight = FontWeight.Bold,
        fontSize = 18.sp,
        lineHeight = 23.sp,
    ),
    titleLarge = TextStyle(
        fontFamily = SpaceGroteskFontFamily,
        fontWeight = FontWeight.Bold,
        fontSize = 16.sp,
        lineHeight = 21.sp,
    ),
    titleMedium = TextStyle(
        fontFamily = SpaceGroteskFontFamily,
        fontWeight = FontWeight.SemiBold,
        fontSize = 14.sp,
        lineHeight = 19.sp,
    ),
    bodyLarge = TextStyle(
        fontFamily = PlusJakartaFontFamily,
        fontWeight = FontWeight.Normal,
        fontSize = 14.sp,
        lineHeight = 19.sp,
    ),
    bodyMedium = TextStyle(
        fontFamily = PlusJakartaFontFamily,
        fontWeight = FontWeight.Normal,
        fontSize = 13.sp,
        lineHeight = 18.sp,
    ),
    bodySmall = TextStyle(
        fontFamily = PlusJakartaFontFamily,
        fontWeight = FontWeight.Normal,
        fontSize = 11.5.sp,
        lineHeight = 15.sp,
    ),
    labelMedium = TextStyle(
        fontFamily = PlusJakartaFontFamily,
        fontWeight = FontWeight.Medium,
        fontSize = 11.sp,
        lineHeight = 14.sp,
    ),
)

val VertilRealmsShapes = Shapes(
    small = RoundedCornerShape(8.dp),
    medium = RoundedCornerShape(12.dp),
    large = RoundedCornerShape(16.dp),
)

@Composable
fun VertilRealmsTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = VertilRealmsColorScheme,
        typography = VertilRealmsTypography,
        shapes = VertilRealmsShapes,
        content = content,
    )
}

/**
 * Emblema oficial de VertilRealms (ciudadela flotante + ocaso + V bimetálica + anillo orbital).
 */
@Composable
fun VertilRealmsMark(
    modifier: Modifier = Modifier,
    contentDescription: String? = null,
) {
    Image(
        painter = painterResource(id = R.drawable.vertil_logo_mark),
        contentDescription = contentDescription,
        contentScale = ContentScale.Fit,
        modifier = modifier,
    )
}

/**
 * Logotipo completo oficial de VertilRealms con isotipo y palabra clave.
 */
@Composable
fun VertilRealmsFullLogo(
    modifier: Modifier = Modifier,
    contentDescription: String? = null,
) {
    Image(
        painter = painterResource(id = R.drawable.vertil_logo_full),
        contentDescription = contentDescription,
        contentScale = ContentScale.Fit,
        modifier = modifier,
    )
}
