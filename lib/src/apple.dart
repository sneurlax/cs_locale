import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'assemble.dart';
import 'locale_name.dart';
import 'locale_settings.dart';

final _coreFoundation = DynamicLibrary.process();

final _copyCurrentLocale = _coreFoundation
    .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
      'CFLocaleCopyCurrent',
    );
final _getLocaleValue = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
    >('CFLocaleGetValue');
final _copyPreference = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Void>,
      ),
      Pointer<Void> Function(
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Void>,
      )
    >('CFPreferencesCopyValue');
final _copyAppPreference = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
    >('CFPreferencesCopyAppValue');
final _createString = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Uint32),
      Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int)
    >('CFStringCreateWithCString');
final _getCString = _coreFoundation
    .lookupFunction<
      Uint8 Function(Pointer<Void>, Pointer<Utf8>, Long, Uint32),
      int Function(Pointer<Void>, Pointer<Utf8>, int, int)
    >('CFStringGetCString');
final _getTypeId = _coreFoundation
    .lookupFunction<
      UnsignedLong Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('CFGetTypeID');
final _stringTypeId = _coreFoundation
    .lookupFunction<UnsignedLong Function(), int Function()>(
      'CFStringGetTypeID',
    );
final _arrayTypeId = _coreFoundation
    .lookupFunction<UnsignedLong Function(), int Function()>(
      'CFArrayGetTypeID',
    );
final _getCount = _coreFoundation
    .lookupFunction<Long Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'CFArrayGetCount',
    );
final _getValueAtIndex = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Long),
      Pointer<Void> Function(Pointer<Void>, int)
    >('CFArrayGetValueAtIndex');
final _release = _coreFoundation
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CFRelease',
    );
final _createNumberFormatter = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Long),
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>, int)
    >('CFNumberFormatterCreate');
final _copyFormatterProperty = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
    >('CFNumberFormatterCopyProperty');
final _createNumberString = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Long, Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>, Pointer<Void>, int, Pointer<Void>)
    >('CFNumberFormatterCreateStringWithValue');
final _numberTypeId = _coreFoundation
    .lookupFunction<UnsignedLong Function(), int Function()>(
      'CFNumberGetTypeID',
    );
final _getNumberValue = _coreFoundation
    .lookupFunction<
      Uint8 Function(Pointer<Void>, Long, Pointer<Int32>),
      int Function(Pointer<Void>, int, Pointer<Int32>)
    >('CFNumberGetValue');
final _booleanTypeId = _coreFoundation
    .lookupFunction<UnsignedLong Function(), int Function()>(
      'CFBooleanGetTypeID',
    );
final _getBooleanValue = _coreFoundation
    .lookupFunction<Uint8 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'CFBooleanGetValue',
    );

const _utf8 = 0x08000100; // kCFStringEncodingUTF8
const _decimalStyle = 1; // kCFNumberFormatterDecimalStyle
const _int32 = 3; // kCFNumberSInt32Type

/// Reads the current locale, which includes the formats chosen in the
/// system settings, whatever the region.
///
/// Changes are announced by the plugin's Swift side.
LocaleSettings read() {
  final locale = _copyCurrentLocale();
  try {
    String? value(String key) =>
        _string(_getLocaleValue(locale, _constant(key)));

    final systemLanguage = _firstSystemLanguage();
    final numbers = _numberFormat(locale);
    return settingsOf(
      language: value('kCFLocaleLanguageCode'),
      script: value('kCFLocaleScriptCode'),
      region: value('kCFLocaleCountryCode'),
      systemLanguage: systemLanguage == null
          ? null
          : parseLocaleName(systemLanguage)?.languageCode,
      decimalSeparator: value('kCFLocaleDecimalSeparator'),
      groupingSeparator: value('kCFLocaleGroupingSeparator'),
      groupSizes: numbers?.groupSizes,
      zeroDigit: numbers?.zeroDigit,
    );
  } finally {
    _release(locale);
  }
}

/// How [locale] writes numbers, from a number formatter made for it. Null
/// where it can't be made.
({List<int>? groupSizes, String? zeroDigit})? _numberFormat(
  Pointer<Void> locale,
) {
  final formatter = _createNumberFormatter(nullptr, locale, _decimalStyle);
  if (formatter == nullptr) {
    return null;
  }
  try {
    return (
      groupSizes: _groupSizes(formatter),
      zeroDigit: _zeroDigit(formatter),
    );
  } finally {
    _release(formatter);
  }
}

/// The group sizes of the numbers [formatter] writes.
///
/// On macOS 27.2 this gave `[3, 2]` for English and Hindi in India, and `[3]`
/// for the other formats tried. In an iOS 27.2 simulator it gave `[3, 2]`
/// for English (India), also with separators set apart from that format,
/// and `[3]` for English (Canada) and Germany.
///
// TODO: Confirm on an iPhone, with a number format chosen in the Settings
// app.
List<int>? _groupSizes(Pointer<Void> formatter) {
  Pointer<Void> property(String key) =>
      _copyFormatterProperty(formatter, _constant(key));
  return icuGroupSizes(
    grouped: _takeBoolean(property('kCFNumberFormatterUseGroupingSeparator')),
    primary: _takeInteger(property('kCFNumberFormatterGroupingSize')),
    secondary: _takeInteger(
      property('kCFNumberFormatterSecondaryGroupingSize'),
    ),
  );
}

/// The digit [formatter] writes for zero: it writes the number 0. Null
/// where it writes more than one character for it, marks of direction
/// aside.
///
/// On macOS 27.0, and in iOS 27.0 and 18.6 simulators, this gave `٠` for
/// English with `@numbers=arab` and `۰` with `@numbers=arabext`, each with
/// the separators `٫` and `٬`, and `0` for the formats without numbers of
/// their own.
///
// TODO: Confirm on an iPhone, with Arabic set for the app and with a
// numbering system chosen in the Settings app.
String? _zeroDigit(Pointer<Void> formatter) {
  final zero = calloc<Int32>()..value = 0;
  try {
    final written = _createNumberString(
      nullptr,
      formatter,
      _int32,
      zero.cast(),
    );
    if (written == nullptr) {
      return null;
    }
    try {
      final digit = _string(
        written,
      )?.replaceAll(RegExp('[\u200e\u200f\u061c]'), '');
      return digit != null && digit.runes.length == 1 ? digit : null;
    } finally {
      _release(written);
    }
  } finally {
    calloc.free(zero);
  }
}

/// The value of a copied boolean, which is released.
bool? _takeBoolean(Pointer<Void> value) {
  if (value == nullptr) {
    return null;
  }
  try {
    return _getTypeId(value) == _booleanTypeId()
        ? _getBooleanValue(value) != 0
        : null;
  } finally {
    _release(value);
  }
}

/// The value of a copied number, which is released.
int? _takeInteger(Pointer<Void> value) {
  if (value == nullptr) {
    return null;
  }
  final integer = calloc<Int32>();
  try {
    final isNumber = _getTypeId(value) == _numberTypeId();
    return isNumber && _getNumberValue(value, _int32, integer) != 0
        ? integer.value
        : null;
  } finally {
    calloc.free(integer);
    _release(value);
  }
}

/// The user's first language, like `de-DE`, from the list the system keeps
/// for every app. Null when that list can't be read.
///
/// The app's own list, which `CFLocaleCopyPreferredLanguages` gives, is no
/// stand-in: it starts with a language the user set for this app alone.
///
// TODO: Confirm on an iPhone that the system's list can be read. It could
// be on macOS and in the iOS simulator.
String? _firstSystemLanguage() {
  final name = 'AppleLanguages'.toNativeUtf8(allocator: calloc);
  final key = _createString(nullptr, name, _utf8);
  calloc.free(name);
  if (key == nullptr) {
    return null;
  }
  final anyApplication = _constant('kCFPreferencesAnyApplication');
  // Naming the user and the host reads exactly the list kept for every app,
  // and is how macOS answers.
  var system = _copyPreference(
    key,
    anyApplication,
    _constant('kCFPreferencesCurrentUser'),
    _constant('kCFPreferencesAnyHost'),
  );
  if (system == nullptr) {
    // An app in a container, as on iOS, is refused that. It is answered
    // when it asks the way an app asks for its own preferences, which
    // CFPreferences.h says not to do for every app's. That way also sees a
    // language given on the command line, as Xcode's App Language option
    // gives one, and then reports it as the system's.
    system = _copyAppPreference(key, anyApplication);
  }
  _release(key);
  final first = _firstString(system);
  if (system != nullptr) {
    _release(system);
  }
  return first;
}

/// A CoreFoundation constant, which the library exports as a variable.
Pointer<Void> _constant(String name) =>
    _coreFoundation.lookup<Pointer<Void>>(name).value;

/// The first of an array's values when it is a string. A preference can
/// hold anything.
String? _firstString(Pointer<Void> array) {
  final hasFirst =
      array != nullptr &&
      _getTypeId(array) == _arrayTypeId() &&
      _getCount(array) > 0;
  return hasFirst ? nonEmpty(_string(_getValueAtIndex(array, 0))) : null;
}

String? _string(Pointer<Void> value) {
  if (value == nullptr || _getTypeId(value) != _stringTypeId()) {
    return null;
  }
  // Enough for a locale's codes, its separators and a language's name.
  const size = 64;
  final buffer = calloc<Uint8>(size).cast<Utf8>();
  try {
    final copied = _getCString(value, buffer, size, _utf8) != 0;
    return copied ? buffer.toDartString() : null;
  } finally {
    calloc.free(buffer);
  }
}
