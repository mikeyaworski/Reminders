package com.mikeyaworski.reminders

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager

/**
 * Gives the app the icon in the accent color. Android can't change an icon, but
 * the manifest has an entry for each, of which only one is enabled.
 */
object LauncherIcon {
    private const val DEFAULT = "blue"

    private val entries = mapOf(
        DEFAULT to "MainActivity",
        "purple" to "PurpleIcon",
        "green" to "GreenIcon",
        "red" to "RedIcon",
    )

    /** The accent color to show from the next [apply] on. */
    var color: String? = null

    fun apply(context: Context) {
        val wanted = color?.takeIf { it in entries } ?: return
        // The new one first, so that the app is never without an icon.
        for (name in entries.keys.sortedByDescending { it == wanted }) {
            val entry = ComponentName(context, "com.mikeyaworski.reminders.${entries[name]}")
            val state = stateFor(name == wanted)
            val now = context.packageManager.getComponentEnabledSetting(entry).let {
                // As in the manifest.
                if (it == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT) stateFor(name == DEFAULT) else it
            }
            if (now != state) {
                context.packageManager.setComponentEnabledSetting(entry, state, PackageManager.DONT_KILL_APP)
            }
        }
    }

    private fun stateFor(enabled: Boolean) =
        if (enabled) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
}
