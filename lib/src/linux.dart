import 'dart:ffi';
import 'dart:ui' show Locale;

import 'package:ffi/ffi.dart';

import 'assemble.dart';
import 'locale_name.dart';
import 'locale_settings.dart';

/// How a locale writes numbers: its separators, and the sizes of the groups
/// of digits as `LocaleSettings.groupSizes` has them.
typedef Separators = ({
  String? decimal,
  String? grouping,
  List<int> groupSizes,
});

/// Declares the package's Linux implementation to Flutter. Nothing needs
/// registering: the settings are read through dart:ffi, and the environment
/// they come from is fixed at launch.
abstract final class CsLocaleLinux {
  static void registerWith() {}
}

final _libc = DynamicLibrary.process();

final _newLocale = _libc
    .lookupFunction<
      Pointer<Void> Function(Int32, Pointer<Utf8>, Pointer<Void>),
      Pointer<Void> Function(int, Pointer<Utf8>, Pointer<Void>)
    >('newlocale');
final _langinfo = _libc
    .lookupFunction<
      Pointer<Uint8> Function(Int32, Pointer<Void>),
      Pointer<Uint8> Function(int, Pointer<Void>)
    >('nl_langinfo_l');
final _freeLocale = _libc
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'freelocale',
    );
final _useLocale = _libc
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>)
    >('uselocale');
final _toWide = _libc
    .lookupFunction<
      Size Function(Pointer<Uint32>, Pointer<Uint8>, Size),
      int Function(Pointer<Uint32>, Pointer<Uint8>, int)
    >('mbstowcs');

// glibc's values, from its headers.
const _characterMask = 1 << 0; // LC_CTYPE_MASK
const _numericMask = 1 << 1; // LC_NUMERIC_MASK
const _radixCharacter = 0x10000; // RADIXCHAR
const _thousandsSeparator = 0x10001; // THOUSEP
const _groupSizes = 0x10002; // GROUPING

/// Reads the locales the environment sets, the way the desktop's language
/// and format settings export them.
///
/// The desktop has no language setting per app, so the app's language is
/// the system's.
LocaleSettings read(Map<String, String> environment) {
  final numbers = numberLocaleOf(environment);
  return settingsFrom(
    environment,
    numbers == null ? null : separatorsOf(numbers),
  );
}

/// Puts together what the [environment] says with the [separators] of its
/// number locale. Those are null when that locale could not be loaded, as
/// when it is not installed. The region is still reported then.
LocaleSettings settingsFrom(
  Map<String, String> environment,
  Separators? separators,
) {
  final language = languageOf(environment);
  return settingsOf(
    language: language?.languageCode,
    script: language?.scriptCode,
    // The formats, before the language, say where the user is. LC_ALL
    // stands for every category, which leaves no other locale to ask.
    region:
        _regionOf(numberLocaleOf(environment)) ??
        language?.countryCode ??
        (_firstSet(environment, ['LC_ALL']) == null
            ? _regionOf(environment['LC_MESSAGES']) ??
                  _regionOf(environment['LANG'])
            : null),
    systemLanguage: language?.languageCode,
    decimalSeparator: separators?.decimal,
    groupingSeparator: separators?.grouping,
    groupSizes: separators?.groupSizes,
    // The C library writes numbers with 0 to 9 in every locale, as with
    // ps_AF's Arabic separators. A locale's outdigit list is used only by
    // printf's I flag.
    zeroDigit: separators == null ? null : '0',
  );
}

/// The user's first language, from the variables that GLib, and through it
/// Flutter, takes the app's languages from: the first of `LANGUAGE`,
/// `LC_ALL`, `LC_MESSAGES` and `LANG` that is set holds a list divided by
/// colons, in the user's order.
///
/// Entries that name no language are passed over, like the `C` that Flutter
/// is handed as well. Aliases like `german`, which GLib looks up, are not
/// read.
Locale? languageOf(Map<String, String> environment) {
  final languages = _firstSet(environment, [
    'LANGUAGE',
    'LC_ALL',
    'LC_MESSAGES',
    'LANG',
  ]);
  return languages == null ? null : firstLocale(languages.split(':'));
}

/// The name of the locale that says how numbers are written, by POSIX
/// precedence. Null when the environment sets none.
String? numberLocaleOf(Map<String, String> environment) =>
    _firstSet(environment, ['LC_ALL', 'LC_NUMERIC', 'LANG']);

/// The number separators of the locale [name]. Null when the C library
/// can't load that locale.
Separators? separatorsOf(String name) {
  // POSIX lays down the C locale's, so there is nothing to ask. It writes
  // numbers ungrouped.
  final language = name.split(RegExp('[.@]')).first;
  if (language == 'C' || language == 'POSIX') {
    return (decimal: '.', grouping: '', groupSizes: const <int>[]);
  }
  return _libcSeparators(name);
}

/// The value of the first of [variables] that is set.
String? _firstSet(Map<String, String> environment, List<String> variables) {
  for (final variable in variables) {
    final value = environment[variable];
    if (value != null && value.isNotEmpty) {
      return value;
    }
  }
  return null;
}

String? _regionOf(String? name) =>
    name == null ? null : parseLocaleName(name)?.countryCode;

Separators? _libcSeparators(String name) {
  // A locale of its own leaves the process's global locale alone. Its
  // LC_CTYPE says the character set the separators are written in.
  final nativeName = name.toNativeUtf8(allocator: calloc);
  final locale = _newLocale(_characterMask | _numericMask, nativeName, nullptr);
  calloc.free(nativeName);
  if (locale == nullptr) {
    return null;
  }
  // This thread takes the locale only while the separators are read.
  final previous = _useLocale(locale);
  try {
    final sizes = groupSizesOf(_bytes(_langinfo(_groupSizes, locale)));
    return (
      decimal: _text(_langinfo(_radixCharacter, locale)),
      grouping: sizes.isEmpty
          ? ''
          : _text(_langinfo(_thousandsSeparator, locale)),
      groupSizes: sizes,
    );
  } finally {
    _useLocale(previous);
    _freeLocale(locale);
  }
}

List<int> _bytes(Pointer<Uint8> text) {
  const longest = 16;
  final bytes = <int>[];
  if (text != nullptr) {
    for (var i = 0; i < longest && text[i] != 0; i++) {
      bytes.add(text[i]);
    }
  }
  return bytes;
}

/// The sizes of a locale's groups of digits from the bytes glibc lists them
/// in, one size each, nearest the decimal separator first. The last size
/// repeats. A byte that stands for "no more grouping" (0x7F, or 0xFF as
/// -1) leaves the digits after the sizes before it in one group. A locale
/// can name a separator and still group nothing: it lists no size, or
/// starts with that byte.
List<int> groupSizesOf(List<int> bytes) {
  final sizes = <int>[];
  for (final byte in bytes) {
    if (byte == 0x7F || byte == 0xFF) {
      return shortestGroupSizes([...sizes, if (sizes.isNotEmpty) 0]);
    }
    sizes.add(byte);
  }
  return shortestGroupSizes(sizes);
}

/// Converts [text] to Unicode from the character set of this thread's
/// locale, which the C library writes it in, as the other programs on the
/// desktop read it. Null for bytes that aren't characters of that set.
String? _text(Pointer<Uint8> text) {
  const longest = 16;
  // wchar_t, which holds a Unicode code point on Linux.
  final characters = calloc<Uint32>(longest);
  try {
    final length = _toWide(characters, text, longest);
    // (size_t) -1, for bytes that aren't characters.
    if (length < 0) {
      return null;
    }
    return String.fromCharCodes(characters.asTypedList(length));
  } finally {
    calloc.free(characters);
  }
}
