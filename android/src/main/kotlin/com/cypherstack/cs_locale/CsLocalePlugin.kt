package com.cypherstack.cs_locale

import android.app.LocaleManager
import android.content.BroadcastReceiver
import android.content.ComponentCallbacks
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.os.Build
import android.os.LocaleList
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.text.DecimalFormatSymbols
import java.util.Locale

/**
 * Answers cs_locale from the Java framework's locale data, and announces
 * changes to it while the Dart side asks for that.
 *
 * TODO: This has run in Android 17 and Android 12L emulators, and in unit
 * tests on a desktop JVM. It has not run on a device.
 */
class CsLocalePlugin : FlutterPlugin, MethodCallHandler, ComponentCallbacks {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var watching = false

    /**
     * The locales the next configuration change is compared with: the default
     * one and the configuration's list.
     */
    private var seen: Pair<Locale, LocaleList>? = null

    /** The settings at the last announcement, or when watching began. */
    private var announced: Map<String, Any>? = null

    // The system language can change while an app language override keeps
    // the app's locale configuration the same.
    private val localeChangedReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (watching) announceIfChanged()
        }
    }

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        channel =
            MethodChannel(flutterPluginBinding.binaryMessenger, "cs_locale").also {
                it.setMethodCallHandler(this)
            }
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "read" -> result.success(settings())
            "watch" -> {
                watch()
                result.success(null)
            }
            "unwatch" -> {
                unwatch()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun settings(): Map<String, Any> {
        // The default locale is the one Android gives the app: the first of
        // the user's languages the app has resources for, or the language
        // the user set for this app. Its region and number format come with
        // it, as Android has no setting for either.
        val locale = Locale.getDefault()
        val numbers = Locale.getDefault(Locale.Category.FORMAT)
        val symbols = DecimalFormatSymbols.getInstance(numbers)
        val settings =
            mutableMapOf<String, Any>(
                "languageCode" to locale.language,
                "scriptCode" to locale.script,
                "countryCode" to locale.country,
                "systemLanguageCode" to systemLocale().language,
                "decimalSeparator" to symbols.decimalSeparator.toString(),
                "groupingSeparator" to symbols.groupingSeparator.toString(),
                // The separators are the ones written between these digits.
                // In an Android 16 emulator: U+0660 with U+066B and U+066C
                // for Arabic (Egypt), 0 with . and , once Latin digits were
                // chosen for it, U+06F0 for Persian, and U+0966 for Hindi
                // with Devanagari digits, whose separators are . and ,.
                "zeroDigit" to symbols.zeroDigit.toString(),
            )
        groupSizes(numbers)?.let { settings["groupSizes"] = it }
        return settings
    }

    /**
     * The sizes of the groups of digits in the numbers [locale] writes,
     * nearest the decimal separator first, with the last repeating: `[3]`,
     * or `[3, 2]` for India. Empty where numbers are written ungrouped. Null
     * where ICU has no pattern to tell.
     *
     * java.text knows only the first size, so ICU is asked.
     */
    private fun groupSizes(locale: Locale): List<Int>? {
        val format = android.icu.text.NumberFormat.getInstance(locale)
        if (!format.isGroupingUsed) return emptyList()
        val pattern = format as? android.icu.text.DecimalFormat ?: return null
        val first = pattern.groupingSize
        // Zero or below where the groups after the first are as large.
        val next = pattern.secondaryGroupingSize
        return when {
            first <= 0 -> emptyList()
            next <= 0 || next == first -> listOf(first)
            else -> listOf(first, next)
        }
    }

    /**
     * The user's first language in the system settings, whatever language
     * the app is given.
     *
     * In an Android 17 emulator it reports the system's language while a
     * language is set for the app alone.
     */
    private fun systemLocale(): Locale {
        val system =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                // Leaves out a language set for this app alone.
                context?.getSystemService(LocaleManager::class.java)?.systemLocales
            } else {
                null
            }
        // Before Android 13 the system keeps no language per app. Its
        // default list is in the user's own order, even when the default
        // locale is a later entry of it. A language an app sets for itself
        // there, as AndroidX does, takes this list's place and is reported
        // as the system's.
        val locales = system ?: LocaleList.getDefault()
        return if (locales.isEmpty) Locale.getDefault() else locales[0]
    }

    private fun watch() {
        if (watching) return
        val app = context ?: return
        seen = Locale.getDefault() to app.resources.configuration.locales
        // Settings that can't be read leave nothing to compare with, so the
        // next change of languages is announced, whatever it brings.
        announced = settingsOrNull()
        app.registerComponentCallbacks(this)
        try {
            app.registerReceiver(localeChangedReceiver, IntentFilter(Intent.ACTION_LOCALE_CHANGED))
        } catch (e: RuntimeException) {
            app.unregisterComponentCallbacks(this)
            throw e
        }
        watching = true
    }

    /**
     * The settings, or null where Android fails to give them, as when asking
     * for the system's languages fails. Dart learns of that when it reads.
     */
    private fun settingsOrNull(): Map<String, Any>? =
        try {
            settings()
        } catch (e: RuntimeException) {
            null
        }

    private fun unwatch() {
        if (!watching) return
        watching = false
        val app = context ?: return
        try {
            app.unregisterReceiver(localeChangedReceiver)
        } finally {
            app.unregisterComponentCallbacks(this)
        }
    }

    // Configuration changes also report changes to the app's effective locales.
    override fun onConfigurationChanged(newConfig: Configuration) {
        if (!watching) return
        val look = Locale.getDefault() to newConfig.locales
        if (look == seen) return
        seen = look
        announceIfChanged()
    }

    private fun announceIfChanged() {
        val now = settingsOrNull()
        if (now == null || now != announced) {
            announced = now
            channel?.invokeMethod("changed", null)
        }
    }

    @Deprecated("Required by ComponentCallbacks")
    override fun onLowMemory() {}

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        unwatch()
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }
}
