-keep class com.motoodo.app.** { *; }
-keep class io.flutter.** { *; }
-dontwarn io.flutter.embedding.**

# MapLibre GL Android SDK & Flutter Plugin
-keep class org.maplibre.** { *; }
-dontwarn org.maplibre.**

# Flutter Compass Plugin
-keep class com.hemanthraj.fluttercompass.** { *; }
-dontwarn com.hemanthraj.fluttercompass.**

# OkHttp / Kotlinx
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
