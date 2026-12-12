package com.flipside.flipside

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Launcher icon variants (channel `com.flipside/icon`). Each variant is an
 * `<activity-alias>` in the manifest and exactly one is enabled. Launchers
 * often close an app whose launcher component changes, so the switch waits
 * until the app leaves the foreground ([applyPending], from `MainActivity.onStop`).
 */
class AppIcons(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        val variants = listOf("Classic", "Flat", "Night", "Periwinkle", "Mono", "SideB")

        @Volatile
        private var pending: String? = null

        private fun component(context: Context, variant: String) =
            ComponentName(context.packageName, "${context.packageName}.Icon$variant")

        fun current(context: Context): String {
            val pm = context.packageManager
            // Only Classic is enabled in the manifest; any other variant is
            // current once it has been switched on.
            return variants.drop(1).firstOrNull {
                pm.getComponentEnabledSetting(component(context, it)) ==
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } ?: "Classic"
        }

        fun applyPending(context: Context) {
            val target = pending ?: return
            pending = null
            if (target == current(context)) return
            val pm = context.packageManager
            // Enable the new one first, so there is never a moment without a
            // launcher entry.
            pm.setComponentEnabledSetting(
                component(context, target),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            for (v in variants) {
                if (v == target) continue
                pm.setComponentEnabledSetting(
                    component(context, v),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "current" -> result.success(pending ?: current(context))
            "set" -> {
                val v = call.argument<String>("variant")
                if (v == null || v !in variants) {
                    result.error("bad_variant", "Unknown icon variant $v", null)
                    return
                }
                pending = if (v == current(context)) null else v
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
