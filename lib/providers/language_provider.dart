import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_localizations.dart';
import '../utils/app_localizations_resolver.dart';

final languageProvider = StateNotifierProvider<LanguageNotifier, Locale?>((ref) {
  return LanguageNotifier();
});

class LanguageNotifier extends StateNotifier<Locale?> {
  LanguageNotifier() : super(const Locale('en')) {
    _loadLanguage();
  }

  static const String _languageKey = 'selected_language';
  static const String languagePrefKey = _languageKey;
  static const String languagePrefCountryKey = '${_languageKey}_country';

  Future<void> _loadLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_languageKey, 'en');
      await prefs.remove('${_languageKey}_country');
      state = const Locale('en');
      setAppLocaleOverride(state);
    } catch (_) {
      state = const Locale('en');
    }
  }

  Future<void> setLanguage(Locale? locale) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_languageKey, 'en');
      await prefs.remove('${_languageKey}_country');
      state = const Locale('en');
      setAppLocaleOverride(state);
    } catch (_) {}
  }

  String getLanguageDisplayName(BuildContext context, Locale? locale) {
    final l10n = AppLocalizations.of(context);
    if (locale == null) {
      return l10n.languageSystemDefault;
    }
    return l10n.languageEnglish;
  }
}
