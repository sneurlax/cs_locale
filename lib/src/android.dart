import 'assemble.dart';
import 'channel.dart';
import 'locale_settings.dart';

/// Android keeps its locale data in the Java framework, out of reach of
/// dart:ffi, so the plugin's Kotlin side answers.
Future<LocaleSettings> read() async {
  final answer = await channel.invokeMapMethod<String, Object?>('read');
  String? text(String key) => answer?[key] as String?;
  final groupSizes = answer?['groupSizes'] as List<Object?>?;
  return settingsOf(
    language: text('languageCode'),
    script: text('scriptCode'),
    region: text('countryCode'),
    systemLanguage: text('systemLanguageCode'),
    decimalSeparator: text('decimalSeparator'),
    groupingSeparator: text('groupingSeparator'),
    groupSizes: groupSizes?.cast<int>(),
    zeroDigit: text('zeroDigit'),
  );
}
