import 'dart:ui';

import 'locale_name.dart';
import 'locale_settings.dart';

/// Puts the settings together from the parts the systems give one by one.
/// A part a system writes as an empty string counts as missing, except the
/// grouping separator, which is empty where numbers are written ungrouped.
/// [groupSizes] that leave numbers ungrouped empty the grouping separator.
LocaleSettings settingsOf({
  String? language,
  String? script,
  String? region,
  String? systemLanguage,
  String? decimalSeparator,
  String? groupingSeparator,
  List<int>? groupSizes,
  String? zeroDigit,
}) {
  final languageCode = nonEmpty(language);
  final regionCode = nonEmpty(region);
  final systemLanguageCode = nonEmpty(systemLanguage);
  final sizes = groupSizes == null ? null : shortestGroupSizes(groupSizes);
  return LocaleSettings(
    locale: languageCode == null
        ? null
        : Locale.fromSubtags(
            languageCode: languageCode,
            scriptCode: nonEmpty(script),
            countryCode: regionCode,
          ),
    region: regionCode,
    // Locale brings a retired language code up to date, like Java's `in`
    // for Indonesian, as it does for the locale's own language.
    systemLanguage: systemLanguageCode == null
        ? null
        : Locale(systemLanguageCode).languageCode,
    decimalSeparator: nonEmpty(decimalSeparator),
    groupingSeparator: sizes != null && sizes.isEmpty ? '' : groupingSeparator,
    groupSizes: sizes,
    zeroDigit: nonEmpty(zeroDigit),
  );
}

/// [sizes] as `LocaleSettings.groupSizes` has them, in their shortest
/// form. Nothing follows a 0, which leaves no digits for a group after it,
/// and a size at the end that repeats the one before it is left out. A
/// first size of 0, or one below, leaves numbers ungrouped.
List<int> shortestGroupSizes(List<int> sizes) {
  final end = sizes.indexOf(0);
  final shortest = end < 0 ? [...sizes] : sizes.sublist(0, end + 1);
  if (shortest.isEmpty || shortest.first <= 0) {
    return const [];
  }
  while (shortest.length > 1 &&
      shortest.last == shortest[shortest.length - 2]) {
    shortest.removeLast();
  }
  return List.unmodifiable(shortest);
}

/// The group sizes of a number format as ICU describes it, which is how
/// Apple and Android write theirs: whether it groups at all, the size of
/// the group nearest the decimal separator, and the size of each group
/// after that, which is 0 or below where it is the first's. Null where
/// the size of the first group is unknown.
List<int>? icuGroupSizes({bool? grouped, int? primary, int? secondary}) {
  if (grouped == false) {
    return const [];
  }
  if (primary == null) {
    return null;
  }
  return shortestGroupSizes([
    primary,
    if (secondary != null && secondary > 0) secondary,
  ]);
}
