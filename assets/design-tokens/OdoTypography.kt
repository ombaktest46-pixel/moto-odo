package com.motoodo.design

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/**
 * Typography system matching MOTO-ODO v2.2 specification.
 * UI: Inter | Numeric / Odometer: Manrope (with tabular numerals `tnum`).
 * Pair with android/res/font/inter_*.xml & manrope_*.xml (or bundled TTFs).
 */
object OdoFonts {
    // Replace with R.font.inter_* / R.font.manrope_* in your app module
    val Ui: FontFamily = FontFamily.SansSerif
    val Numeric: FontFamily = FontFamily.SansSerif
}

val OdoTypography = Typography(
    // Odometer primary readout (36/40sp medium, tabular)
    displayMedium = TextStyle(
        fontFamily = OdoFonts.Numeric,
        fontWeight = FontWeight.Medium,
        fontSize = 36.sp,
        lineHeight = 40.sp,
        fontFeatureSettings = "tnum"
    ),
    // Secondary numeric readout (28/34sp, tabular)
    headlineMedium = TextStyle(
        fontFamily = OdoFonts.Numeric,
        fontWeight = FontWeight.SemiBold,
        fontSize = 28.sp,
        lineHeight = 34.sp,
        fontFeatureSettings = "tnum"
    ),
    // Screen title (22/28sp semibold)
    titleLarge = TextStyle(
        fontFamily = OdoFonts.Ui,
        fontWeight = FontWeight.SemiBold,
        fontSize = 22.sp,
        lineHeight = 28.sp
    ),
    // Body copy (14/20sp)
    bodyMedium = TextStyle(
        fontFamily = OdoFonts.Ui,
        fontWeight = FontWeight.Normal,
        fontSize = 14.sp,
        lineHeight = 20.sp
    ),
    // Label (12/16sp medium)
    labelMedium = TextStyle(
        fontFamily = OdoFonts.Ui,
        fontWeight = FontWeight.Medium,
        fontSize = 12.sp,
        lineHeight = 16.sp
    ),
    // Caption (11/16sp)
    labelSmall = TextStyle(
        fontFamily = OdoFonts.Ui,
        fontWeight = FontWeight.Normal,
        fontSize = 11.sp,
        lineHeight = 16.sp
    )
)
