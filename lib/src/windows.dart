import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'assemble.dart';
import 'locale_name.dart';
import 'locale_settings.dart';

typedef _LanguagesNative =
    Int32 Function(Uint32, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>);
typedef _Languages =
    int Function(int, Pointer<Uint32>, Pointer<Utf16>, Pointer<Uint32>);

final _kernel32 = DynamicLibrary.open('kernel32.dll');

final _getLocaleName = _kernel32
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Int32),
      int Function(Pointer<Utf16>, int)
    >('GetUserDefaultLocaleName');
final _getLocaleInfo = _kernel32
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Uint32, Pointer<Utf16>, Int32),
      int Function(Pointer<Utf16>, int, Pointer<Utf16>, int)
    >('GetLocaleInfoEx');
final _threadLanguages = _kernel32.lookupFunction<_LanguagesNative, _Languages>(
  'GetThreadPreferredUILanguages',
);
final _userLanguages = _kernel32.lookupFunction<_LanguagesNative, _Languages>(
  'GetUserPreferredUILanguages',
);

const _decimalSeparator = 0x0000000E; // LOCALE_SDECIMAL
const _thousandsSeparator = 0x0000000F; // LOCALE_STHOUSAND
const _groupSizes = 0x00000010; // LOCALE_SGROUPING
const _nativeDigits = 0x00000013; // LOCALE_SNATIVEDIGITS
const _digitSubstitution = 0x00001014; // LOCALE_IDIGITSUBSTITUTION
const _languageNames = 0x8; // MUI_LANGUAGE_NAME
// MUI_UI_FALLBACK: the list the resource loader uses, which is the one
// Flutter takes the app's languages from.
const _withFallbacks = 0x30;

/// Reads the display language and the regional format, which Windows keeps
/// apart: numbers and dates follow the format, whatever the language.
///
/// Changes are announced by the plugin's C++ side.
///
// TODO: Separators customized in the Region settings have not been read.
// Windows 11 26H2 stored them but kept reporting the format's own. The
// regional formats chosen in the Settings app have been read, and a UI
// language set for the app's process.
LocaleSettings read() {
  return settingsFrom(
    format: _formatName(),
    // The languages of this thread, which start with any the app set for
    // its process. One the app set for another thread alone is not seen.
    appLanguages: _languages(_threadLanguages, _languageNames | _withFallbacks),
    systemLanguages: _languages(_userLanguages, _languageNames),
    decimal: _info(_decimalSeparator),
    grouping: _info(_thousandsSeparator),
    groupSizes: _info(_groupSizes),
    nativeDigits: _info(_nativeDigits),
    digitSubstitution: _info(_digitSubstitution),
  );
}

/// Puts together what Windows answered. [format] names the regional
/// format, like `de-DE`; the languages are in the user's order.
/// [groupSizes] lists the sizes of a number's groups of digits, like `3;0`,
/// as [groupSizesOf] reads them. [nativeDigits] and [digitSubstitution]
/// are read by [zeroDigitOf].
LocaleSettings settingsFrom({
  String? format,
  List<String> appLanguages = const [],
  List<String> systemLanguages = const [],
  String? decimal,
  String? grouping,
  String? groupSizes,
  String? nativeDigits,
  String? digitSubstitution,
}) {
  final formats = format == null ? null : parseLocaleName(format);
  final system = firstLocale(systemLanguages);
  final app = firstLocale(appLanguages) ?? system;
  return settingsOf(
    language: app?.languageCode,
    script: app?.scriptCode,
    // The format, before the language, says where the user is.
    region: formats?.countryCode ?? app?.countryCode,
    systemLanguage: system?.languageCode,
    decimalSeparator: decimal,
    // Sizes that group nothing leave numbers ungrouped, whatever separator
    // is set beside them.
    groupingSeparator: grouping,
    groupSizes: groupSizes == null ? null : groupSizesOf(groupSizes),
    zeroDigit: zeroDigitOf(nativeDigits, digitSubstitution),
  );
}

/// The digit Windows shows for zero. [nativeDigits] are the format's own,
/// like `٠١٢٣٤٥٦٧٨٩`, and [substitution] tells where Windows shows them in
/// place of `0` to `9`: `2` everywhere, `0` only after text in the format's
/// script, and `1` nowhere. Numbers are still written with `0` to `9`, and
/// the separators stay the same; the native digits are only shown.
///
/// Where they are shown only after text in their script, `0` is reported:
/// an app showing an amount can't count on that text.
///
/// On Windows 11 build 26300 the substitution and the native digits were
/// changed with `SetLocaleInfoW` and announced, as the Region settings
/// announce their changes, and a running app read the new zero digit at
/// once.
///
// TODO: Confirm with "Use native digits" changed in the Region settings.
String? zeroDigitOf(String? nativeDigits, String? substitution) {
  if (substitution == null) {
    return null;
  }
  if (substitution.trim() != '2') {
    return '0';
  }
  final native = nativeDigits?.runes;
  return native == null || native.isEmpty
      ? null
      : String.fromCharCode(native.first);
}

/// Reads group sizes as Windows writes them, like `3;2;0` for 12,34,567.
/// A last 0 repeats the size before it. Without one, the digits left over
/// after the sizes stay in one group: `3` is 1234,567. Null for sizes that
/// aren't numbers.
///
/// The Region settings store `0` for "no digit grouping", which groups
/// nothing.
///
// TODO: Confirm that GetLocaleInfoEx passes that `0` on. Windows 11 26H2
// stored it without applying it.
List<int>? groupSizesOf(String text) {
  if (text.trim().isEmpty) {
    return const [];
  }
  final sizes = <int>[];
  for (final part in text.split(';')) {
    final size = int.tryParse(part.trim());
    if (size == null || size < 0) {
      return null;
    }
    sizes.add(size);
  }
  if (sizes.last == 0) {
    sizes.removeLast();
  } else {
    sizes.add(0);
  }
  return shortestGroupSizes(sizes);
}

/// Splits a list as Windows writes it: the names one after another, each
/// ended by a null, and one more null after the last.
List<String> splitNames(List<int> units) {
  final names = <String>[];
  var start = 0;
  for (var end = 0; end < units.length; end++) {
    if (units[end] != 0) {
      continue;
    }
    if (end == start) {
      break;
    }
    names.add(String.fromCharCodes(units, start, end));
    start = end + 1;
  }
  return names;
}

String? _formatName() {
  const length = 85; // LOCALE_NAME_MAX_LENGTH
  final buffer = calloc<Uint16>(length).cast<Utf16>();
  try {
    return _getLocaleName(buffer, length) > 0 ? buffer.toDartString() : null;
  } finally {
    calloc.free(buffer);
  }
}

String? _info(int type) {
  const length = 16; // The longest of the values asked for has ten characters.
  final buffer = calloc<Uint16>(length).cast<Utf16>();
  try {
    // A null locale name selects the user's default locale, together with
    // anything customized in the Region settings.
    final written = _getLocaleInfo(nullptr, type, buffer, length);
    return written > 0 ? buffer.toDartString() : null;
  } finally {
    calloc.free(buffer);
  }
}

List<String> _languages(_Languages ask, int flags) {
  final count = calloc<Uint32>();
  final length = calloc<Uint32>();
  try {
    // The list can grow between asking for its length and asking for it,
    // which fails the second call, so that is tried again.
    for (var attempt = 0; attempt < 3; attempt++) {
      // Asked without a buffer, Windows answers how long the list is.
      length.value = 0;
      if (ask(flags, count, nullptr, length) == 0 || length.value == 0) {
        return const [];
      }
      final buffer = calloc<Uint16>(length.value);
      try {
        if (ask(flags, count, buffer.cast(), length) != 0) {
          return splitNames(buffer.asTypedList(length.value));
        }
      } finally {
        calloc.free(buffer);
      }
    }
    return const [];
  } finally {
    calloc.free(count);
    calloc.free(length);
  }
}
