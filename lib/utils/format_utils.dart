/// Formatting utility functions for currency balances and default ledger names.
library;

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'currencies.dart';
import 'format_money.dart';

/// Formats a compact balance string using Indian grouping below 1,000 and
/// `k` / `M` abbreviations above. Rounding happens before the sign decision so
/// zero never shows a minus sign.
String formatBalance(
  double balance,
  String currencyCode, {
  bool isChineseLocale = false,
}) {
  final currencySymbol = getCurrencySymbol(currencyCode);
  final absBalance = balance.isFinite ? balance.abs() : 0.0;

  if (absBalance >= 1000000) {
    final million = absBalance / 1000000;
    final rounded1 = double.parse(million.toStringAsFixed(1));
    final error = (rounded1 * 1000000 - absBalance).abs();
    final formattedMillion = (error > 1000
            ? million.toStringAsFixed(2)
            : million.toStringAsFixed(1))
        .replaceAll(RegExp(r'\.0+$'), '');
    final sign = balance < 0 ? '-$currencySymbol' : currencySymbol;
    return '$sign${formattedMillion}M';
  }

  if (absBalance >= 1000) {
    final thousand = absBalance / 1000;
    final rounded1 = double.parse(thousand.toStringAsFixed(1));
    final error = (rounded1 * 1000 - absBalance).abs();
    final formattedThousand = (error > 100
            ? thousand.toStringAsFixed(2)
            : thousand.toStringAsFixed(1))
        .replaceAll(RegExp(r'\.0+$'), '');
    final sign = balance < 0 ? '-$currencySymbol' : currencySymbol;
    return '$sign${formattedThousand}k';
  }

  final plain = formatMoneyCompact(balance, maxDecimals: 2, trimZeros: false);
  if (plain.startsWith('-')) {
    return '-$currencySymbol${plain.substring(1)}';
  }
  return '$currencySymbol$plain';
}

/// Formats a full balance with Indian digit grouping (e.g. `₹1,23,456.00`).
/// Rounding happens before the sign decision so zero never shows `-`.
String formatBalanceFull(double balance, String currencyCode) {
  final currencySymbol = getCurrencySymbol(currencyCode);
  final plain = formatMoneyCompact(balance, maxDecimals: 2, trimZeros: false);
  if (plain.startsWith('-')) {
    return '-$currencySymbol${plain.substring(1)}';
  }
  return '$currencySymbol$plain';
}

/// Translates known legacy default ledger names to the localized English label.
String translateLedgerName(BuildContext context, String ledgerName) {
  final l10n = AppLocalizations.of(context);
  if (ledgerName == 'Default Ledger' ||
      ledgerName == 'Standard-Kontenbuch' ||
      ledgerName == 'Livre par Défaut' ||
      ledgerName == 'Libro Predeterminado') {
    return l10n.ledgersDefaultLedgerName;
  }
  return ledgerName;
}
