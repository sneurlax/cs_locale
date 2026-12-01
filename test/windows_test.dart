import 'dart:ui';

import 'package:cs_locale/cs_locale.dart';
import 'package:cs_locale/src/windows.dart';
import 'package:flutter_test/flutter_test.dart';

// What Windows answers can't be asked off Windows, so these cover how its
// answers are put together.
void main() {
  test('the language and the regional format are kept apart', () {
    final settings = settingsFrom(
      format: 'de-DE',
      appLanguages: ['en-US', 'en'],
      systemLanguages: ['en-US'],
      decimal: ',',
      grouping: '.',
    );

    expect(
      settings,
      const LocaleSettings(
        locale: Locale('en', 'DE'),
        systemLanguage: 'en',
        decimalSeparator: ',',
        groupingSeparator: '.',
      ),
    );
  });

  test('a language the app set for itself is told from the system\'s', () {
    final settings = settingsFrom(
      format: 'de-DE',
      appLanguages: ['fr-FR', 'fr', 'de-DE', 'de'],
      systemLanguages: ['de-DE'],
    );

    expect(settings.appLanguage, 'fr');
    expect(settings.systemLanguage, 'de');
    expect(settings.region, 'DE');
  });

  test('a script is kept', () {
    final settings = settingsFrom(
      format: 'sr-Latn-RS',
      appLanguages: ['sr-Latn-RS'],
      systemLanguages: ['sr-Latn-RS'],
    );

    expect(
      settings.locale,
      const Locale.fromSubtags(
        languageCode: 'sr',
        scriptCode: 'Latn',
        countryCode: 'RS',
      ),
    );
  });

  test('the system\'s language stands in for a missing app language', () {
    final settings = settingsFrom(format: 'de-DE', systemLanguages: ['en-GB']);

    expect(settings.locale, const Locale('en', 'DE'));
    expect(settings.systemLanguage, 'en');
  });

  test('the format\'s language is not taken for the user\'s', () {
    final settings = settingsFrom(format: 'de-DE', decimal: ',', grouping: '');

    expect(settings.locale, isNull);
    expect(settings.systemLanguage, isNull);
    expect(settings.region, 'DE');
    expect(settings.decimalSeparator, ',');
    expect(settings.groupingSeparator, '');
  });

  test('nothing answered leaves nothing known', () {
    expect(settingsFrom(), const LocaleSettings());
    expect(settingsFrom(decimal: '').decimalSeparator, isNull);
  });

  test('no separator is reported where numbers are written ungrouped', () {
    String? separatorWith(String? groupSizes) => settingsFrom(
      format: 'en-US',
      decimal: '.',
      grouping: ',',
      groupSizes: groupSizes,
    ).groupingSeparator;

    expect(separatorWith('3;0'), ',');
    expect(separatorWith('3;2;0'), ',');
    expect(separatorWith('3'), ',');
    expect(separatorWith('0;0'), '');
    expect(separatorWith('0'), '');
    expect(separatorWith(''), '');
    // Without an answer about the groups, the separator stands.
    expect(separatorWith(null), ',');
  });

  test('group sizes are read as Windows writes them', () {
    // A last 0 repeats the size before it.
    expect(groupSizesOf('3;0'), [3]);
    // What Windows 11 answers for English (India).
    expect(groupSizesOf('3;2;0'), [3, 2]);
    // Without one, the digits left over stay in one group.
    expect(groupSizesOf('3'), [3, 0]);
    expect(groupSizesOf('3;2'), [3, 2, 0]);
    // What the Region settings store for 123456,789.
    expect(groupSizesOf('3;0;0'), [3, 0]);
    // And for no digit grouping.
    expect(groupSizesOf('0'), isEmpty);
    expect(groupSizesOf('0;0'), isEmpty);
    expect(groupSizesOf(''), isEmpty);
    expect(groupSizesOf('three'), isNull);
    expect(groupSizesOf('3;-1'), isNull);
  });

  test('the settings have the group sizes', () {
    final indian = settingsFrom(
      format: 'en-IN',
      decimal: '.',
      grouping: ',',
      groupSizes: '3;2;0',
    );

    expect(indian.groupSizes, [3, 2]);
    expect(indian.groupingSeparator, ',');
    expect(settingsFrom(format: 'en-IN').groupSizes, isNull);
  });

  test('the zero digit is a native one only where Windows always shows it', () {
    const eastern =
        '\u06f0\u06f1\u06f2\u06f3\u06f4\u06f5\u06f6\u06f7\u06f8\u06f9';

    // What Windows 11 answers for Pashto (Afghanistan): native digits.
    expect(zeroDigitOf(eastern, '2'), '\u06f0');
    // And for Arabic (Egypt): native digits after Arabic text alone.
    expect(zeroDigitOf('\u0660\u0661\u0662', '0'), '0');
    // And for English (United States): never.
    expect(zeroDigitOf('0123456789', '1'), '0');
    expect(zeroDigitOf(null, '2'), isNull);
    expect(zeroDigitOf(eastern, null), isNull);
    expect(
      settingsFrom(
        format: 'ps-AF',
        nativeDigits: eastern,
        digitSubstitution: '2',
      ).zeroDigit,
      '\u06f0',
    );
  });

  test('a list of names is split at its nulls', () {
    List<int> units(String text) => text.codeUnits;

    expect(splitNames(units('de-DE\x00de\x00en-US\x00\x00')), [
      'de-DE',
      'de',
      'en-US',
    ]);
    expect(splitNames(units('de-DE\x00\x00left over\x00')), ['de-DE']);
    expect(splitNames(units('\x00\x00')), isEmpty);
    expect(splitNames([]), isEmpty);
    // A list cut short still gives the names it ends.
    expect(splitNames(units('de-DE\x00en')), ['de-DE']);
  });
}
