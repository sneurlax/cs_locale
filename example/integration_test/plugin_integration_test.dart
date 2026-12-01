// Runs on a device or desktop, where the answers come from the real
// operating system: `flutter test integration_test -d <device>`.

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:ui';

import 'package:cs_locale/cs_locale.dart';
import 'package:cs_locale/src/assemble.dart' show shortestGroupSizes;
import 'package:cs_locale/src/channel.dart';
import 'package:cs_locale/src/linux.dart' show numberLocaleOf;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Posts the notification iOS and macOS announce a changed locale with, to
/// this app alone.
void _announceLocaleChange() {
  final coreFoundation = DynamicLibrary.process();
  final localCenter = coreFoundation
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'CFNotificationCenterGetLocalCenter',
      );
  final post = coreFoundation
      .lookupFunction<
        Void Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Uint8,
        ),
        void Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          int,
        )
      >('CFNotificationCenterPostNotification');
  final localeChanged = coreFoundation
      .lookup<Pointer<Void>>('kCFLocaleCurrentLocaleDidChangeNotification')
      .value;
  post(localCenter(), localeChanged, nullptr, nullptr, 1);
}

/// Holds [settings] against what the rest of the desktop is told: the
/// languages GLib hands Flutter, and the separators glibc's own `locale`
/// program reports for the locale the environment names for numbers.
///
/// An alias like `LANG=german` would fail this: GLib resolves it, and the
/// package doesn't.
Future<void> _expectAsLinuxSays(
  LocaleSettings settings,
  List<Locale> flutterLocales,
) async {
  // Flutter is handed entries that name no language too, like C.
  final flutterLanguage = flutterLocales
      .map((locale) => locale.languageCode)
      .where((code) => code != 'C' && code != 'POSIX')
      .firstOrNull;
  expect(settings.appLanguage, flutterLanguage);
  // Linux has no language for the app alone.
  expect(settings.systemLanguage, settings.appLanguage);

  final numbers = numberLocaleOf(Platform.environment);
  if (numbers == null) {
    expect(settings.decimalSeparator, isNull);
    expect(settings.groupingSeparator, isNull);
    expect(settings.groupSizes, isNull);
    expect(settings.zeroDigit, isNull);
    return;
  }
  final answer = await Process.run(
    'sh',
    [
      '-c',
      'locale -k decimal_point thousands_sep grouping'
          ' | iconv -f "\$(locale charmap)" -t UTF-8',
    ],
    environment: {'LC_ALL': numbers},
    stdoutEncoding: utf8,
  );
  // glibc can't load a locale that isn't installed.
  if ((answer.stderr as String).isNotEmpty) {
    expect(settings.decimalSeparator, isNull);
    expect(settings.groupingSeparator, isNull);
    expect(settings.groupSizes, isNull);
    expect(settings.zeroDigit, isNull);
    return;
  }
  final values = {
    for (final line in LineSplitter.split(answer.stdout as String))
      line.substring(0, line.indexOf('=')): line
          .substring(line.indexOf('=') + 1)
          .replaceAll('"', ''),
  };
  // Like 3;3, where the last size repeats, or -1 where grouping stops.
  final sizes = <int>[];
  for (final size in values['grouping']!.split(';').map(int.parse)) {
    if (size <= 0) {
      if (sizes.isNotEmpty) {
        sizes.add(0);
      }
      break;
    }
    sizes.add(size);
  }
  expect(settings.decimalSeparator, values['decimal_point']);
  expect(
    settings.groupingSeparator,
    sizes.isNotEmpty ? values['thousands_sep'] : '',
  );
  expect(settings.groupSizes, shortestGroupSizes(sizes));
  // glibc's printf writes 0 to 9 in every locale.
  expect(settings.zeroDigit, '0');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const locale = CsLocale();

  testWidgets('the system answers', (tester) async {
    final settings = await locale.current();
    // ignore: avoid_print
    print('cs_locale on ${Platform.operatingSystem}: $settings');

    if (Platform.isLinux) {
      await _expectAsLinuxSays(
        settings,
        tester.binding.platformDispatcher.locales,
      );
    } else {
      expect(settings.appLanguage, isNotEmpty);
      expect(settings.systemLanguage, isNotEmpty);
      expect(settings.region, isNotEmpty);
      expect(settings.decimalSeparator, isNotEmpty);
      // Empty where numbers are written ungrouped, but never unknown.
      expect(settings.groupingSeparator, isNotNull);
      expect(settings.groupSizes, isNotNull);
      expect(settings.groupSizes!.isEmpty, settings.groupingSeparator == '');
      expect(settings.zeroDigit?.runes, hasLength(1));
    }
    expect(
      settings.decimalSeparator == null ||
          settings.decimalSeparator != settings.groupingSeparator,
      isTrue,
    );
  });

  testWidgets('the settings start as they are, with the system followed', (
    tester,
  ) async {
    // A system that can't be followed arrives here as an error.
    expect(await locale.settings.first, await locale.current());
  });

  testWidgets('the system\'s announcement reaches Dart until it is stopped', (
    tester,
  ) async {
    var announced = 0;
    void onChange() => announced++;
    Future<void> settle() => Future.delayed(const Duration(seconds: 1));

    await watch(onChange);
    _announceLocaleChange();
    await settle();
    expect(announced, 1);

    await unwatch(onChange);
    _announceLocaleChange();
    await settle();
    expect(announced, 1);
  }, skip: !Platform.isIOS && !Platform.isMacOS);
}
