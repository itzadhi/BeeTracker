import 'package:material_ui/material_ui.dart';
import '../l10n/app_localizations.dart';

class CurrencyInfo {
  final String code;
  final String name;
  const CurrencyInfo(this.code, this.name);
}

class _Cur {
  final String code;
  final String symbol;
  final String enName;
  const _Cur(this.code, this.symbol, this.enName);
}

/// BeeTracker supports Indian Rupee (INR) exclusively.
const List<_Cur> _kCurrencyDefs = [
  _Cur('INR', '₹', 'Indian Rupee'),
];

final List<String> kCurrencyCodes = _kCurrencyDefs.map((d) => d.code).toList();

const List<String> kCommonCurrencyCodes = ['INR'];

final Map<String, String> _symbolMap = {
  for (final d in _kCurrencyDefs) d.code: d.symbol,
};

String? countryCodeForCurrency(String currencyCode) {
  final code = currencyCode.trim().toUpperCase();
  if (code == 'INR') return 'IN';
  if (code.length < 2) return null;
  return code.substring(0, 2);
}

final Map<String, String> _enNameMap = {
  for (final d in _kCurrencyDefs) d.code: d.enName,
};

List<CurrencyInfo> getCurrencies(BuildContext context) {
  final overrides = _buildNameMap(context);
  return _kCurrencyDefs
      .map((d) => CurrencyInfo(d.code, overrides[d.code] ?? d.enName))
      .toList();
}

String displayCurrency(String code, BuildContext context) {
  final name = getCurrencyName(code, context);
  return '$name ($code)';
}

String getCurrencyName(String code, BuildContext context) {
  final overrides = _buildNameMap(context);
  final upper = code.toUpperCase();
  return overrides[upper] ?? _enNameMap[upper] ?? code;
}

String currencyEnglishName(String code) =>
    _enNameMap[code.toUpperCase()] ?? code;

String getCurrencySymbol(String code) {
  return _symbolMap[code.toUpperCase()] ?? '₹';
}

String getDistinctCurrencySymbol(String code) => getCurrencySymbol(code);

Map<String, String> _buildNameMap(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  return {
    'INR': l10n.currencyINR,
  };
}
