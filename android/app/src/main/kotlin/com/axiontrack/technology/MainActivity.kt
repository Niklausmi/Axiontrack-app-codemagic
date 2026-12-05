package com.axiontrack.technology

import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Bundle
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth (biometric login) requires a FragmentActivity host — plain
// FlutterActivity will crash with a ClassCastException when showing the
// biometric prompt.
class MainActivity : FlutterFragmentActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Lets Dart ask the platform whether this is an Android TV, so the UI
        // can switch to D-pad navigation, the on-screen keyboard and the
        // 10-foot layout. FEATURE_LEANBACK is the platform's own answer to
        // "is this a TV" — notably more reliable than sniffing screen size or
        // checking for the absence of a touchscreen, since plenty of TV boxes
        // and Fire TV devices advertise a touchscreen anyway.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.axiontrack.technology/tv"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isLeanback" -> result.success(
                    packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
                )
                else -> result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Lay the window out behind the system bars. WindowCompat is the
        // non-deprecated route and works on every API level; on Android 15+
        // (we target SDK 36) the platform enforces edge-to-edge regardless.
        //
        // The FLAG_LAYOUT_NO_LIMITS hack that used to live here is gone on
        // purpose: it stretches the window past the screen edges, which is
        // exactly what breaks inset handling under edge-to-edge.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        updateSystemBarAppearance()
    }

    override fun onResume() {
        super.onResume()
        updateSystemBarAppearance()
    }

    /**
     * Controls the system bar *icon* contrast only.
     *
     * Bar colours are deliberately left alone. Window.setStatusBarColor,
     * Window.setNavigationBarColor and Window.setNavigationBarDividerColor are
     * deprecated and no-ops once the app targets Android 15 (SDK 35). Under
     * edge-to-edge the bars are transparent by definition, so those calls
     * bought nothing visually — all they did was make Google Play report the
     * app as "using deprecated APIs or parameters for edge-to-edge".
     *
     * WindowInsetsControllerCompat also replaces the previous hand-rolled
     * API-level branching and the reflection call, and fixes an inverted flag:
     * SYSTEM_UI_FLAG_LIGHT_STATUS_BAR means "light bar background", i.e. *dark*
     * icons, so the old pre-API-30 branch was setting the wrong contrast.
     */
    private fun updateSystemBarAppearance() {
        val nightMask = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        val isDark = nightMask == Configuration.UI_MODE_NIGHT_YES

        val controller = WindowInsetsControllerCompat(window, window.decorView)
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.isAppearanceLightStatusBars = !isDark
        controller.isAppearanceLightNavigationBars = !isDark
    }
}
