package com.cypherstack.cs_locale

import android.app.Application
import android.app.LocaleManager
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.res.Configuration
import android.content.res.Resources
import android.os.Build
import android.os.LocaleList
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.ArgumentCaptor
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.eq
import org.mockito.Mockito
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowLooper
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter

/*
 * Run with `./gradlew :cs_locale:testDebugUnitTest` in `example/android/`
 * once the example app has been built.
 *
 * Robolectric runs these against Android's own framework classes, on Android
 * 12L and on Android 13: before and after Android kept a language per app.
 * Android's system services are Robolectric's stand-ins, so the tests show
 * what the plugin makes of what Android answers, not what a device answers.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.S_V2, Build.VERSION_CODES.TIRAMISU])
internal class CsLocalePluginTest {
    private val messenger = Mockito.mock(BinaryMessenger::class.java)
    private val binding = Mockito.mock(FlutterPlugin.FlutterPluginBinding::class.java)
    private val plugin = CsLocalePlugin()
    private val app: Application
        get() = RuntimeEnvironment.getApplication()

    private val german: Map<String, Any> =
        mapOf(
            "languageCode" to "de",
            "scriptCode" to "",
            "countryCode" to "DE",
            "systemLanguageCode" to "it",
            "decimalSeparator" to ",",
            "groupingSeparator" to ".",
            "groupSizes" to listOf(3),
            "zeroDigit" to "0",
        )

    @Before
    fun italianUserWithAGermanApp() {
        // The user's languages are Italian, then German. The app has
        // resources for German alone, so Android gives it German, the second
        // of them, as it does with this call when it applies the languages.
        ReflectionHelpers.callStaticMethod<Any?>(
            LocaleList::class.java,
            "setDefault",
            ClassParameter.from(LocaleList::class.java, LocaleList(Locale.ITALY, Locale.GERMANY)),
            ClassParameter.from(Int::class.javaPrimitiveType, 1),
        )
        // Where Android 13 and later keep the user's own languages.
        systemLanguages(Locale.ITALY, Locale.GERMANY)
    }

    private fun systemLanguages(vararg locales: Locale) {
        Resources.getSystem().configuration.setLocales(LocaleList(*locales))
    }

    private fun sendLocaleChanged() {
        app.sendBroadcast(Intent(Intent.ACTION_LOCALE_CHANGED))
        ShadowLooper.idleMainLooper()
    }

    private fun attach(context: Context = app) {
        Mockito.`when`(binding.binaryMessenger).thenReturn(messenger)
        Mockito.`when`(binding.applicationContext).thenReturn(context)
        plugin.onAttachedToEngine(binding)
    }

    private fun answerTo(method: String): MethodChannel.Result {
        val result = Mockito.mock(MethodChannel.Result::class.java)
        plugin.onMethodCall(MethodCall(method, null), result)
        return result
    }

    /** Android applying new languages to the app, and then telling it. */
    private fun languagesChangeTo(vararg locales: Locale) {
        LocaleList.setDefault(LocaleList(*locales))
        app.onConfigurationChanged(
            Configuration(app.resources.configuration).apply { setLocales(LocaleList(*locales)) }
        )
    }

    /** A configuration change that leaves the languages alone. */
    private fun screenTurns() {
        app.onConfigurationChanged(
            Configuration(app.resources.configuration).apply {
                orientation =
                    if (orientation == Configuration.ORIENTATION_LANDSCAPE) {
                        Configuration.ORIENTATION_PORTRAIT
                    } else {
                        Configuration.ORIENTATION_LANDSCAPE
                    }
            }
        )
    }

    /** The methods the plugin called on the Dart side. */
    private fun announced(): List<String> {
        val messages = ArgumentCaptor.forClass(ByteBuffer::class.java)
        Mockito.verify(messenger, Mockito.atLeast(0))
            .send(eq("cs_locale"), messages.capture(), any())
        return messages.allValues.map {
            it.flip()
            StandardMethodCodec.INSTANCE.decodeMethodCall(it).method
        }
    }

    @Test
    fun read_reportsTheAppsLocaleTheUsersFirstLanguageAndTheSeparators() {
        attach()

        Mockito.verify(answerTo("read")).success(german)
    }

    /** What the plugin answered a read with. */
    private fun read(): Map<*, *> {
        val settings = ArgumentCaptor.forClass(Any::class.java)
        Mockito.verify(answerTo("read")).success(settings.capture())
        return settings.value as Map<*, *>
    }

    @Test
    fun read_reportsIndianGroupsOfThreeThenTwo() {
        attach()
        LocaleList.setDefault(LocaleList(Locale("en", "IN")))

        val settings = read()

        assertEquals(listOf(3, 2), settings["groupSizes"])
        assertEquals(".", settings["decimalSeparator"])
        assertEquals(",", settings["groupingSeparator"])
    }

    @Test
    fun read_reportsTheDigitsTheSeparatorsGoWith() {
        attach()
        Locale.setDefault(Locale.Category.FORMAT, Locale.forLanguageTag("ar-EG-u-nu-arab"))

        val settings = read()

        assertEquals("\u0660", settings["zeroDigit"])
        assertEquals("\u066b", settings["decimalSeparator"])
    }

    @Test
    fun read_reportsTheGroupsOfTheNumberFormatsLocale() {
        attach()
        // Java lets the formats follow a locale of their own.
        Locale.setDefault(Locale.Category.FORMAT, Locale("hi", "IN"))

        val settings = read()

        assertEquals(listOf(3, 2), settings["groupSizes"])
        assertEquals("de", settings["languageCode"])
    }

    @Test
    @Config(sdk = [Build.VERSION_CODES.TIRAMISU])
    fun aLanguageSetForTheAppAlone_isNotTakenForTheSystems() {
        attach()
        // Android 13 gives the app the language set for it, and keeps the
        // user's own list apart.
        systemLanguages(Locale.ITALY)
        LocaleList.setDefault(LocaleList(Locale.GERMANY))

        Mockito.verify(answerTo("read")).success(german)
    }

    @Test
    @Config(sdk = [Build.VERSION_CODES.S_V2])
    fun beforeAndroid13_aLanguageTheAppSetsForItself_isTakenForTheSystems() {
        attach()
        // As AndroidX sets the language an app offers its users.
        LocaleList.setDefault(LocaleList(Locale.GERMANY))

        Mockito.verify(answerTo("read")).success(german + ("systemLanguageCode" to "de"))
    }

    @Test
    fun otherMethods_areNotImplemented() {
        attach()

        Mockito.verify(answerTo("unknown")).notImplemented()
    }

    @Test
    fun nothingIsAnnounced_untilDartAsksForIt() {
        attach()

        languagesChangeTo(Locale.US)

        assertEquals(emptyList<String>(), announced())
    }

    @Test
    fun newLanguages_areAnnouncedOnce_whileDartAsks() {
        attach()
        Mockito.verify(answerTo("watch")).success(null)
        answerTo("watch")

        languagesChangeTo(Locale.US)
        languagesChangeTo(Locale.US)
        assertEquals(listOf("changed"), announced())

        Mockito.verify(answerTo("unwatch")).success(null)
        answerTo("unwatch")
        languagesChangeTo(Locale.FRANCE)
        assertEquals(listOf("changed"), announced())
    }

    @Test
    fun aChangeDartHasReadAlready_isStillAnnounced() {
        attach()
        answerTo("watch")

        LocaleList.setDefault(LocaleList(Locale.US))
        answerTo("read")
        languagesChangeTo(Locale.US)

        assertEquals(listOf("changed"), announced())
    }

    @Test
    @Config(sdk = [Build.VERSION_CODES.TIRAMISU])
    fun aSystemLanguageChangeWithTheSameAppLocale_isAnnouncedOnceWhileWatching() {
        attach()
        answerTo("watch")

        systemLanguages(Locale.FRANCE)
        sendLocaleChanged()
        sendLocaleChanged()

        Mockito.verify(answerTo("read")).success(german + ("systemLanguageCode" to "fr"))
        assertEquals(listOf("changed"), announced())

        answerTo("unwatch")
        systemLanguages(Locale.US)
        sendLocaleChanged()
        assertEquals(listOf("changed"), announced())
    }

    @Test
    fun aChangeThatLeavesTheLanguagesAlone_isNotAnnounced() {
        attach()
        answerTo("watch")

        screenTurns()

        assertEquals(emptyList<String>(), announced())
    }

    @Test
    fun watching_endsWithTheEngine() {
        attach()
        answerTo("watch")

        plugin.onDetachedFromEngine(binding)
        languagesChangeTo(Locale.US)

        assertEquals(emptyList<String>(), announced())
    }

    @Test
    @Config(sdk = [Build.VERSION_CODES.TIRAMISU])
    fun settingsThatCantBeRead_areAnnouncedForDartToFindOut() {
        val failing = Mockito.mock(LocaleManager::class.java)
        Mockito.`when`(failing.systemLocales)
            .thenThrow(IllegalStateException("The system is not answering"))
        attach(
            object : ContextWrapper(app) {
                override fun getSystemService(name: String): Any? =
                    if (name == Context.LOCALE_SERVICE) failing else super.getSystemService(name)
            }
        )
        answerTo("watch")

        languagesChangeTo(Locale.US)

        assertEquals(listOf("changed"), announced())
    }
}
