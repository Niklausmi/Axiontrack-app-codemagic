# ─────────────────────────────────────────────────────────────────────────────
# R8 / ProGuard config for Axion Track (Flutter app)
# ─────────────────────────────────────────────────────────────────────────────
# Goal: maximize obfuscation of the minimal Java/Kotlin glue code while keeping
# the Flutter engine + generated plugin registrant functional.
# Dart code is compiled to native .so libs — not affected by R8.

# 1) Optimisation passes — more passes = smaller, more obfuscated DEX
-optimizationpasses 5
-allowaccessmodification
-overloadaggressively
-repackageclasses ''
-flattenpackagehierarchy ''

# 2) Suppress only the specific Play Core warnings we actually hit
-dontwarn com.google.android.play.core.splitcompat.**
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**

# 3) Keep only the specific deferred-component entry points Flutter may reflectively access
# (We do NOT use Play Feature Delivery, but Flutter's embedding references them.)
-keep class com.google.android.play.core.splitcompat.SplitCompatApplication { *; }
-keep class com.google.android.play.core.splitinstall.** { *; }
-keep class com.google.android.play.core.tasks.** { *; }
-keep class io.flutter.embedding.engine.deferredcomponents.** { *; }
-keep class io.flutter.app.FlutterPlayStoreSplitApplication { *; }

# 4) Keep the generated plugin registrant (Flutter auto-generates this)
-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }
-keep class io.flutter.plugins.** { public static void registerWith(io.flutter.plugin.common.PluginRegistry); }

# 5) Keep our MainActivity (package matches namespace/applicationId in build.gradle.kts)
-keep class com.axiontrack.technology.MainActivity { *; }

# 6) Firebase / FCM — keep only what's reflectively accessed
-keep class com.google.firebase.messaging.FirebaseMessagingService { *; }
-keep class com.google.firebase.messaging.RemoteMessage { *; }
-keep class com.google.firebase.FirebaseApp { *; }
-keep class com.google.firebase.FirebaseOptions { *; }

# 7) Local auth (biometric) — keep callback interfaces
-keep class androidx.biometric.** { *; }
-keep class androidx.credential.** { *; }

# 8) url_launcher — keep the generated Android intent handlers
-keep class io.flutter.plugins.urllauncher.** { *; }

# 9) shared_preferences — keep the generated delegate
-keep class io.flutter.plugins.sharedpreferences.** { *; }

# 10) Do NOT keep the entire io.flutter.** hierarchy — that defeats obfuscation.
#     The Flutter engine (C++) and Dart AOT snapshots don't need ProGuard rules.

# 11) Preserve annotations for any reflection we might add later
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# 12) flutter_secure_storage (JWT in the Android Keystore)
#     CRITICAL: this plugin depends on com.google.crypto.tink:tink-android and
#     ships NO consumer ProGuard rules of its own. Tink builds and verifies key
#     managers reflectively, and with isMinifyEnabled=true + -repackageclasses ''
#     R8 strips/renames exactly those classes. The result is a crash on the
#     first secure read/write that ONLY shows up in a release build - debug
#     builds are unminified and always work, which is why this survives to
#     production. Verified against flutter_secure_storage 9.2.x.
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.google.crypto.tink.** { *; }
-keepclassmembers class * extends com.google.crypto.tink.shaded.protobuf.GeneratedMessageLite {
    <fields>;
}
-keep class com.google.crypto.tink.shaded.protobuf.** { *; }
# androidx.security:security-crypto is pulled in transitively by the plugin and
# is also reflection-heavy.
-keep class androidx.security.crypto.** { *; }
-dontwarn androidx.security.crypto.**

# 13) flutter_local_notifications
#     The scheduled-notification paths use AlarmManager/WorkManager entry
#     points reached through the plugin's own dispatcher. Without these, R8
#     drops the receivers that surface a queued notification after a reboot.
-keep class com.dexterous.** { *; }
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-dontwarn com.dexterous.**

# 14) in_app_update (Play AppUpdateManager)
#     Distinct from the split-install classes in rule (3): the update API ships
#     under com.google.android.play.core.appupdate and is reached reflectively.
-keep class com.google.android.play.core.appupdate.** { *; }
-dontwarn com.google.android.play.core.**

# 15) firebase_crashlytics
#     The SDK matches obfuscated frames back to Dart symbols via the mapping
#     file. Keeping the marker/transport classes stops R8 from merging them
#     into something the native symbolizer can't walk.
-keep class com.google.firebase.crashlytics.** { *; }
-keep class com.google.firebase.crashlytics.uplaunch.** { *; }
-keep class com.google.firebase.crashlytics.**$$serializer { *; }
-keepclassmembers class com.google.firebase.crashlytics.** {
    void setCrashlyticsCollectionEnabled(boolean);
    void log(java.lang.String);
}
-dontwarn com.google.firebase.crashlytics.**

# 12) Strip debug info from the small Java/Kotlin layer
-renamesourcefileattribute SourceFile
-keepattributes SourceFile,LineNumberTable
