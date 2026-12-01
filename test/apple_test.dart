import 'dart:io';

import 'package:cs_locale/cs_locale.dart';
import 'package:cs_locale/src/locale_name.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// A value of the system's preferences, as the `defaults` tool prints it.
String? _preference(String key) {
  final result = Process.runSync('defaults', ['read', '-g', key]);
  return result.exitCode == 0 ? (result.stdout as String).trim() : null;
}

// These run against the Mac the tests are on, and compare with what the
// system's own tool says is set.
void main() {
  if (!Platform.isMacOS) {
    test('macOS is read on a Mac', () {}, skip: 'This is not a Mac');
    return;
  }

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('macOS reports the region and first language that are set', () async {
    final settings = await const CsLocale().current();

    // Printed like `(\n    "en-CA",\n    "de-DE"\n)`.
    final languages = RegExp(
      '[A-Za-z][A-Za-z0-9-]*',
    ).allMatches(_preference('AppleLanguages')!).map((match) => match[0]!);
    expect(
      settings.systemLanguage,
      parseLocaleName(languages.first)!.languageCode,
    );
    expect(
      settings.region,
      parseLocaleName(_preference('AppleLocale')!)!.countryCode,
    );
    expect(settings.appLanguage, isNotEmpty);
    expect(settings.locale!.countryCode, settings.region);
  });

  test('macOS reports a number format set apart from the region', () async {
    final settings = await const CsLocale().current();

    expect(settings.decimalSeparator, hasLength(1));
    expect(settings.groupingSeparator, isNotNull);
    expect(settings.groupingSeparator, isNot(settings.decimalSeparator));

    // Printed like `{\n    0 = ",";\n    1 = ".";\n    10 = ",";\n}` when
    // one is set. Either symbol can be set without the other.
    final custom = _preference('AppleICUNumberSymbols');
    String? symbol(int index) => custom == null
        ? null
        : RegExp(
            '^\\s*$index = "?(.*?)"?;\$',
            multiLine: true,
          ).firstMatch(custom)?.group(1);
    final decimal = symbol(0);
    final grouping = symbol(1);
    if (decimal == null && grouping == null) {
      markTestSkipped('No number format is set apart from the region');
      return;
    }
    if (decimal != null) {
      expect(settings.decimalSeparator, decimal);
    }
    if (grouping != null) {
      expect(settings.groupingSeparator, grouping);
    }
  });

  test('macOS reports the digit it writes for zero', () async {
    final settings = await const CsLocale().current();

    expect(settings.zeroDigit?.runes, hasLength(1));
  });

  test('macOS answers whatever Flutter is told the platform is', () async {
    final settings = await const CsLocale().current();

    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;

      expect(await const CsLocale().current(), settings, reason: '$platform');
    }
  });
}
