import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:ui';

import 'package:cs_locale/cs_locale.dart';
import 'package:cs_locale/src/assemble.dart' show shortestGroupSizes;
import 'package:cs_locale/src/linux.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';

const Separators _german = (decimal: ',', grouping: '.', groupSizes: [3]);

/// [separators] in a form `expect` compares by value, which a record
/// holding a list isn't.
Map<String, Object?>? _fields(Separators? separators) => separators == null
    ? null
    : {
        'decimal': separators.decimal,
        'grouping': separators.grouping,
        'groupSizes': separators.groupSizes,
      };

void main() {
  group('the language', () {
    test('is the first of the LANGUAGE list', () {
      expect(
        languageOf({'LANG': 'en_CA.UTF-8', 'LANGUAGE': 'de:en_CA:en'}),
        const Locale('de'),
      );
    });

    test('passes over entries that name no language', () {
      expect(
        languageOf({'LANG': 'en_CA.UTF-8', 'LANGUAGE': ':C:de_DE:en'}),
        const Locale('de', 'DE'),
      );
    });

    test('comes from the locale when LANGUAGE is empty', () {
      expect(
        languageOf({'LANG': 'en_CA.UTF-8', 'LANGUAGE': ''}),
        const Locale('en', 'CA'),
      );
    });

    test('follows LANGUAGE in the C locale too, as Flutter does', () {
      expect(languageOf({'LANG': 'C', 'LANGUAGE': 'de'}), const Locale('de'));
    });

    test('comes from LC_ALL, then LC_MESSAGES, then LANG', () {
      expect(
        languageOf({
          'LANG': 'de_DE.UTF-8',
          'LC_MESSAGES': 'en_GB.UTF-8',
          'LC_ALL': 'fr_FR.UTF-8',
        }),
        const Locale('fr', 'FR'),
      );
      expect(
        languageOf({'LANG': 'de_DE.UTF-8', 'LC_MESSAGES': 'en_GB.UTF-8'}),
        const Locale('en', 'GB'),
      );
      expect(languageOf({'LANG': 'de_DE.UTF-8'}), const Locale('de', 'DE'));
    });

    test('is unknown where none is configured', () {
      expect(languageOf({}), isNull);
      expect(languageOf({'LANG': 'C'}), isNull);
      expect(languageOf({'LANG': 'de_DE.UTF-8', 'LC_MESSAGES': 'C'}), isNull);
      expect(languageOf({'LANG': 'de_DE.UTF-8', 'LANGUAGE': 'C'}), isNull);
    });
  });

  group('the locale for numbers', () {
    test('is the one LC_ALL, then LC_NUMERIC, then LANG names', () {
      expect(
        numberLocaleOf({
          'LANG': 'en_US.UTF-8',
          'LC_NUMERIC': 'de_DE.UTF-8',
          'LC_ALL': 'fr_FR.UTF-8',
        }),
        'fr_FR.UTF-8',
      );
      expect(
        numberLocaleOf({'LANG': 'en_US.UTF-8', 'LC_NUMERIC': 'de_DE.UTF-8'}),
        'de_DE.UTF-8',
      );
      expect(numberLocaleOf({'LANG': 'en_US.UTF-8'}), 'en_US.UTF-8');
    });

    test('is unknown where the environment sets none', () {
      expect(numberLocaleOf({}), isNull);
      expect(numberLocaleOf({'LANG': '', 'LANGUAGE': 'de'}), isNull);
    });

    test('has the C locale\'s separators without asking for them', () {
      for (final name in ['C', 'POSIX', 'C.UTF-8']) {
        expect(
          _fields(separatorsOf(name)),
          _fields((decimal: '.', grouping: '', groupSizes: [])),
          reason: name,
        );
      }
    });
  });

  group('the settings', () {
    test('take the region and the separators from the formats', () {
      final settings = settingsFrom({
        'LANG': 'en_US.UTF-8',
        'LC_NUMERIC': 'de_DE.UTF-8',
      }, _german);

      expect(
        settings,
        const LocaleSettings(
          locale: Locale('en', 'DE'),
          systemLanguage: 'en',
          decimalSeparator: ',',
          groupingSeparator: '.',
          groupSizes: [3],
          zeroDigit: '0',
        ),
      );
      expect(settings.appLanguage, 'en');
    });

    test('write numbers the C way where that is set for them', () {
      // What every program on this desktop writes, whatever its language.
      for (final environment in [
        {'LANG': 'de_DE.UTF-8', 'LC_NUMERIC': 'C'},
        {'LANG': 'de_DE.UTF-8', 'LC_ALL': 'C', 'LANGUAGE': 'de'},
      ]) {
        final settings = read(environment);

        expect(settings.appLanguage, 'de', reason: '$environment');
        expect(settings.decimalSeparator, '.', reason: '$environment');
        expect(settings.groupingSeparator, '', reason: '$environment');
        expect(settings.groupSizes, isEmpty, reason: '$environment');
      }
    });

    test('are read from the mixed formats that crashed devicelocale', () {
      // Stack Wallet issue #1021: English with the other formats C, and
      // LC_ALL set but empty. devicelocale freed glibc's name for this mix,
      // and its next read corrupted the heap.
      const environment = {
        'LANG': 'en_GB.UTF-8',
        'LC_NUMERIC': 'C',
        'LC_TIME': 'C',
        'LC_MONETARY': 'C',
        'LC_NAME': 'C',
        'LC_TELEPHONE': 'C',
        'LC_MEASUREMENT': 'C',
        'LC_ALL': '',
      };

      for (var i = 0; i < 3; i++) {
        expect(
          read(environment),
          const LocaleSettings(
            locale: Locale('en', 'GB'),
            systemLanguage: 'en',
            decimalSeparator: '.',
            groupingSeparator: '',
            groupSizes: [],
            zeroDigit: '0',
          ),
          reason: 'read ${i + 1}',
        );
      }
    });

    test('take the region from the language where the formats name none', () {
      expect(
        settingsFrom({'LANG': 'en_US.UTF-8', 'LC_NUMERIC': 'C'}, null).locale,
        const Locale('en', 'US'),
      );
    });

    test('take the region from the locale behind a LANGUAGE without one', () {
      final settings = settingsFrom({
        'LANG': 'de_DE.UTF-8',
        'LANGUAGE': 'en',
        'LC_NUMERIC': 'C',
      }, null);

      expect(settings.locale, const Locale('en', 'DE'));
    });

    test('take the region from LC_MESSAGES, then LANG, after the language', () {
      expect(
        settingsFrom({
          'LANG': 'de_DE.UTF-8',
          'LC_MESSAGES': 'fr_FR.UTF-8',
          'LC_NUMERIC': 'C',
          'LANGUAGE': 'en',
        }, null).locale,
        const Locale('en', 'FR'),
      );
      expect(
        settingsFrom({
          'LANG': 'de_DE.UTF-8',
          'LC_MESSAGES': 'C',
          'LC_NUMERIC': 'C',
        }, null).region,
        'DE',
      );
    });

    test('take no region from LANG where LC_ALL is set', () {
      // LC_ALL stands for every category, which leaves LANG none.
      for (final environment in [
        {'LANG': 'en_CA.UTF-8', 'LC_ALL': 'C'},
        {'LANG': 'en_CA.UTF-8', 'LC_ALL': 'C.UTF-8', 'LANGUAGE': 'de'},
        {'LANG': 'en_CA.UTF-8', 'LC_MESSAGES': 'fr_FR.UTF-8', 'LC_ALL': 'C'},
      ]) {
        expect(
          settingsFrom(environment, null).region,
          isNull,
          reason: '$environment',
        );
      }
      // Esperanto has no region.
      expect(
        settingsFrom({'LANG': 'de_DE.UTF-8', 'LC_ALL': 'eo.UTF-8'}, null),
        const LocaleSettings(locale: Locale('eo'), systemLanguage: 'eo'),
      );
    });

    test('keep the region where no language is configured', () {
      for (final environment in [
        {'LANG': 'C.UTF-8', 'LC_NUMERIC': 'de_DE.UTF-8'},
        {'LANG': 'de_DE.UTF-8', 'LC_MESSAGES': 'C'},
      ]) {
        final settings = settingsFrom(environment, _german);

        expect(settings.locale, isNull, reason: '$environment');
        expect(settings.systemLanguage, isNull, reason: '$environment');
        expect(settings.region, 'DE', reason: '$environment');
        expect(settings.decimalSeparator, ',', reason: '$environment');
      }
    });

    test('have no separators for a locale that could not be loaded', () {
      expect(
        settingsFrom({'LANG': 'de_DE.UTF-8'}, null),
        const LocaleSettings(locale: Locale('de', 'DE'), systemLanguage: 'de'),
      );
    });

    test('write 0 to 9 whatever the locale', () {
      // What glibc answers for Pashto (Afghanistan): Arabic separators,
      // which its printf writes between 0 to 9.
      final pashto = settingsFrom(
        {'LANG': 'ps_AF.UTF-8'},
        (decimal: '\u066b', grouping: '\u066c', groupSizes: [3]),
      );
      expect(pashto.zeroDigit, '0');
      expect(pashto.decimalSeparator, '\u066b');

      expect(settingsFrom({'LANG': 'ps_AF.UTF-8'}, null).zeroDigit, isNull);
    });

    test('tell numbers written ungrouped from no answer', () {
      const portuguese = {'LANG': 'pt_PT.UTF-8'};

      final ungrouped = settingsFrom(portuguese, (
        decimal: ',',
        grouping: '',
        groupSizes: [],
      ));
      expect(ungrouped.decimalSeparator, ',');
      expect(ungrouped.groupingSeparator, '');
      expect(ungrouped.groupSizes, isEmpty);

      final unread = settingsFrom(portuguese, (
        decimal: '',
        grouping: null,
        groupSizes: [3],
      ));
      expect(unread.decimalSeparator, isNull);
      expect(unread.groupingSeparator, isNull);

      expect(settingsFrom(portuguese, null).groupSizes, isNull);
    });

    test('have the separators of a name that names no language', () {
      final settings = settingsFrom({'LANG': 'german'}, _german);

      expect(settings.locale, isNull);
      expect(settings.region, isNull);
      expect(settings.decimalSeparator, ',');
    });

    test('are unknown where the environment sets nothing', () {
      expect(read({}), const LocaleSettings());
      expect(read({'LANG': ''}), const LocaleSettings());
    });

    test('are the C locale\'s where that is all there is', () {
      for (final name in ['C', 'POSIX', 'C.UTF-8']) {
        expect(
          read({'LANG': name}),
          const LocaleSettings(
            decimalSeparator: '.',
            groupingSeparator: '',
            groupSizes: [],
            zeroDigit: '0',
          ),
          reason: name,
        );
      }
    });
  });

  test('a locale\'s group sizes are read from the bytes glibc lists', () {
    // The last size repeats.
    expect(groupSizesOf([3, 3]), [3]);
    expect(groupSizesOf([3]), [3]);
    expect(groupSizesOf([3, 2]), [3, 2]);
    // "No more grouping" after a size leaves the rest in one group.
    expect(groupSizesOf([3, 0x7F]), [3, 0]);
    expect(groupSizesOf([3, 0xFF]), [3, 0]);
    // A locale can name a separator and still group nothing.
    expect(groupSizesOf([]), isEmpty);
    expect(groupSizesOf([0x7F]), isEmpty);
    expect(groupSizesOf([0xFF]), isEmpty);
  });

  // The C library's answers can only be had on Linux.
  group('the C library', () {
    test('has none for a locale it can\'t load', () {
      expect(separatorsOf('xx_XX.UTF-8'), isNull);
    });

    test('agrees with glibc on the C locale\'s separators', () async {
      for (final name in ['C', 'POSIX', 'C.UTF-8']) {
        expect(
          _fields(separatorsOf(name)),
          _fields(await _glibcSeparators(name)),
          reason: name,
        );
      }
    });

    test('answers for the environment it runs in as glibc does', () async {
      final name = numberLocaleOf(Platform.environment);
      if (name == null) {
        markTestSkipped('The environment names no locale for numbers');
        return;
      }
      expect(
        _fields(separatorsOf(name)),
        _fields(await _glibcSeparators(name)),
        reason: name,
      );
    });
  }, skip: !Platform.isLinux);

  // Few systems have these installed, so they are built for the test.
  group('the C library, for locales built for the test', () {
    // Each with the separators glibc writes for it.
    const built = {
      'de_DE.UTF-8': (decimal: ',', grouping: '.', groupSizes: [3]),
      // In groups of three, then of two.
      'en_IN.UTF-8': (decimal: '.', grouping: ',', groupSizes: [3, 2]),
      // Ungrouped.
      'pt_PT.UTF-8': (decimal: ',', grouping: '', groupSizes: <int>[]),
      // In groups, with nothing written between them.
      'bg_BG.UTF-8': (decimal: ',', grouping: '', groupSizes: [3]),
      'ps_AF.UTF-8': (decimal: '٫', grouping: '٬', groupSizes: [3]),
      'fr_FR.UTF-8': (decimal: ',', grouping: ' ', groupSizes: [3]),
      // Sets without the narrow no-break space write a no-break space.
      'fr_FR.ISO-8859-1': (decimal: ',', grouping: ' ', groupSizes: [3]),
      'ru_RU.KOI8-R': (decimal: ',', grouping: ' ', groupSizes: [3]),
    };
    late Directory locales;

    setUpAll(() async {
      locales = await Directory.systemTemp.createTemp('cs_locale_test_');
      await Future.wait([
        for (final name in built.keys) _buildLocale(name, locales),
      ]);
      _setEnvironment('LOCPATH', locales.path);
    });

    tearDownAll(() async {
      _setEnvironment('LOCPATH', Platform.environment['LOCPATH']);
      await locales.delete(recursive: true);
    });

    for (final MapEntry(key: name, value: separators) in built.entries) {
      test('has the separators of $name, as glibc does', () async {
        expect(_fields(separatorsOf(name)), _fields(separators));
        expect(
          _fields(separatorsOf(name)),
          _fields(await _glibcSeparators(name, locales: locales)),
        );
      });
    }

    test('gives them for the locale the environment names for numbers', () {
      expect(
        read({'LANG': 'en_US.UTF-8', 'LC_NUMERIC': 'ru_RU.KOI8-R'}),
        const LocaleSettings(
          locale: Locale('en', 'RU'),
          systemLanguage: 'en',
          decimalSeparator: ',',
          groupingSeparator: ' ',
          groupSizes: [3],
          zeroDigit: '0',
        ),
      );
    });
  }, skip: _whyLocalesCantBeBuilt());
}

/// The separators glibc's own `locale` program reports for the locale
/// [name], converted from its character set. Null where glibc can't load
/// it. Built [locales] are found where they are given.
Future<Separators?> _glibcSeparators(String name, {Directory? locales}) async {
  final answer = await Process.run(
    'sh',
    [
      '-c',
      'locale -k decimal_point thousands_sep grouping'
          ' | iconv -f "\$(locale charmap)" -t UTF-8',
    ],
    environment: {'LC_ALL': name, 'LOCPATH': ?locales?.path},
    stdoutEncoding: utf8,
  );
  if ((answer.stderr as String).isNotEmpty) {
    return null;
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
  return (
    decimal: values['decimal_point'],
    grouping: sizes.isNotEmpty ? values['thousands_sep'] : '',
    groupSizes: shortestGroupSizes(sizes),
  );
}

/// Builds the locale [name], like `fr_FR.ISO-8859-1`, from glibc's sources
/// into [directory], under the name glibc looks for.
Future<void> _buildLocale(String name, Directory directory) async {
  final [source, characterSet] = name.split('.');
  final normalized = characterSet.toLowerCase().replaceAll(
    RegExp('[^a-z0-9]'),
    '',
  );
  final output = '${directory.path}/$source.$normalized';
  // Warnings make localedef fail without -c, though the locale is built.
  final result = await Process.run('localedef', [
    '-c',
    '-i',
    source,
    '-f',
    characterSet,
    output,
  ]);
  if (!Directory(output).existsSync()) {
    fail('localedef could not build $name: ${result.stderr}');
  }
}

String? _whyLocalesCantBeBuilt() {
  if (!Platform.isLinux) {
    return 'Locales are built with glibc';
  }
  if (!Directory('/usr/share/i18n/locales').existsSync()) {
    return 'glibc\'s locale sources are not installed';
  }
  try {
    Process.runSync('localedef', ['--help']);
  } on ProcessException {
    return 'localedef is not installed';
  }
  return null;
}

/// Changes the process's own environment, which the C library reads and
/// `Platform.environment` doesn't follow.
void _setEnvironment(String name, String? value) {
  final libc = DynamicLibrary.process();
  using((arena) {
    final nativeName = name.toNativeUtf8(allocator: arena);
    if (value == null) {
      libc.lookupFunction<
        Int32 Function(Pointer<Utf8>),
        int Function(Pointer<Utf8>)
      >('unsetenv')(nativeName);
    } else {
      libc.lookupFunction<
        Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
        int Function(Pointer<Utf8>, Pointer<Utf8>, int)
      >('setenv')(nativeName, value.toNativeUtf8(allocator: arena), 1);
    }
  });
}
