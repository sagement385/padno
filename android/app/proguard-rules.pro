# SkyNote Android R8 / ProGuard Keep Rules (Google Play Release)
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.android.billingclient.api.** { *; }
-dontwarn com.google.android.play.core.**
