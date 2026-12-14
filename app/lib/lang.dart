// English / Arabic switch.
// The chosen language is kept on the device. tr() translates the English text of the UI
// with the exact phrases and rules in strings_ar.dart.

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import 'strings_ar.dart';

final ValueNotifier<String> language = ValueNotifier<String>('en');

bool get isArabic => language.value == 'ar';

const String _languageKey = 'uj_ride_language';

final Map<String, String> _memo = <String, String>{};
String? Function(String text)? placeTranslator;
List<RegExp>? _compiled;

// Reads the saved language at start-up.
Future<void> loadLanguage() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_languageKey);
    if (saved == 'ar' || saved == 'en') {
      language.value = saved!;
    }
  } catch (_) {
    language.value = 'en';
  }
}

// Changes the language and saves the choice.
Future<void> setLanguage(String code) async {
  if (code != 'ar' && code != 'en') return;
  _memo.clear();
  language.value = code;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, code);
  } catch (_) {
    return;
  }
}

String toArabic(String text) {
  final exact = arabicExact[text];
  if (exact != null) return exact;
  final rules = _compiled ??= [for (final rule in arabicRules) RegExp(rule.pattern)];
  for (var i = 0; i < rules.length; i++) {
    final match = rules[i].firstMatch(text);
    if (match == null) continue;
    var out = arabicRules[i].arabic;
    for (var g = 1; g <= match.groupCount; g++) {
      final piece = match.group(g) ?? '';
      out = out.replaceAll('{$g}', arabicExact[piece] ?? placeTranslator?.call(piece) ?? piece);
    }
    return out;
  }
  return text;
}

void forgetTranslations() => _memo.clear();

// Returns the text in the current language.
String tr(String text) {
  if (!isArabic || text.isEmpty) return text;
  final known = _memo[text];
  if (known != null) return known;
  final out = toArabic(text);
  if (_memo.length > 4000) _memo.clear();
  _memo[text] = out;
  return out;
}
