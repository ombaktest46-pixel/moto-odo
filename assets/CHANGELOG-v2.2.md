# MOTO-ODO Assets v2.2

## Tambahan Baru (Diselaraskan dengan Design Tokens v2.1)
- **Font & Tipografi:**
  - `design-tokens/OdoTypography.kt` (Jetpack Compose Typography: Inter UI + Manrope Numeric `tnum`).
  - `android/res/font/inter_*.xml` & `manrope_*.xml` (Downloadable Google Fonts Android).
  - `typography/download-fonts.sh` (skrip unduh TTF resmi SIL OFL untuk bundling offline).
- **Branding & Splash Screen:**
  - `branding/wordmark_horizontal.svg`
  - `android/res/drawable/odo_splash_logo.xml`
  - `android/res/values/odo_splash_theme.xml`
- **10 Ikon Baru (SVG + Android VectorDrawable XML, stroke 1.8dp, #F1F5F4):**
  - `general/sun`, `general/export`
  - `maintenance/tire_pressure`, `maintenance/spark_plug`, `maintenance/cvt_belt`, `maintenance/helmet`
  - `tracking/odometer`, `tracking/weather`
  - `fuel/efficiency`, `map/gpx`
- **3 Empty States Baru + Copy Bahasa Indonesia:**
  - `empty-states/no_fuel_logs.svg`, `no_maintenance.svg`, `offline_map.svg`
  - Pembaruan `empty-states/copy-id.json`
- **5 Animasi Jetpack Compose Baru (mendukung `reduceMotion`):**
  - `animations/splash/SplashLogoSequence.kt`
  - `animations/odometer/OdometerRollAnim.kt`
  - `animations/speed/SpeedGaugeAnim.kt`
  - `animations/maintenance/ServiceAlertPulse.kt`
  - `animations/fuel/FuelLevelAnim.kt`
