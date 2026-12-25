import 'dart:math' as math;

import 'currencies.dart';
import 'format_utils.dart';

/// Groups a non-negative integer digit string using the Indian numbering system
/// (last 3 digits, then groups of 2, e.g. `1234567` -> `12,34,567`).
String groupIndianDigits(String intPart) {
  if (intPart.length <= 3) return intPart;
  final tail = intPart.substring(intPart.length - 3);
  final head = intPart.substring(0, intPart.length - 3);
  final buf = StringBuffer();
  for (var i = 0; i < head.length; i++) {
    if (i > 0 && (head.length - i) % 2 == 0) {
      buf.write(',');
    }
    buf.write(head[i]);
  }
  buf.write(',');
  buf.write(tail);
  return buf.toString();
}

/// Normalizes a floating-point amount by rounding to [decimals] places BEFORE
/// determining its sign so `-0.0` or `-0.004` never displays a negative sign.
({bool isNegative, bool isZero, String intPart, String decPart})
    _roundMoneyParts(double value, int decimals, {required bool trimZeros}) {
  if (!value.isFinite) {
    return (isNegative: false, isZero: true, intPart: '0', decPart: '');
  }
  final factor = math.pow(10, decimals).toDouble();
  final scaled = (value * factor).round();
  final isZero = scaled == 0;
  final isNegative = scaled < 0;
  final absScaled = scaled.abs();

  final fixed = (absScaled / factor).toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final intPart = parts[0];
  var decPart = parts.length > 1 ? parts[1] : '';
  if (trimZeros) {
    decPart = decPart.replaceFirst(RegExp(r'0+$'), '');
  }
  return (
    isNegative: isNegative,
    isZero: isZero,
    intPart: intPart,
    decPart: decPart,
  );
}

/// Formats a percentage with rounding BEFORE the sign decision.
/// Trailing zeros are trimmed (`0.0%` -> `0%`, `9.0%` -> `9%`).
String formatSignedPercent(double pct, {int decimals = 1}) {
  final parts = _roundMoneyParts(pct, decimals, trimZeros: true);
  final numStr = parts.decPart.isEmpty
      ? parts.intPart
      : '${parts.intPart}.${parts.decPart}';
  if (parts.isZero) return '$numStr%';
  return '${parts.isNegative ? '-' : '+'}$numStr%';
}

/// Shared by app bindings and [AmountText]. Zero never carries a sign,
/// rounding happens before the sign decision, and digits use Indian grouping.
String formatDisplayAmount(
  double value, {
  String? currencyCode,
  bool showCurrency = false,
  bool useCompactFormat = false,
  bool isChineseLocale = false,
  bool signed = true,
  int decimals = 2,
}) {
  if ((showCurrency || useCompactFormat) && currencyCode != null) {
    final symbol = getCurrencySymbol(currencyCode.toUpperCase());
    if (useCompactFormat) {
      var formatted = formatBalance(
        value,
        currencyCode,
        isChineseLocale: isChineseLocale,
      );
      if (!showCurrency && symbol.isNotEmpty) {
        formatted = formatted.replaceFirst(symbol, '').trimLeft();
      }
      return formatted;
    }
    final plain =
        formatMoneyCompact(value, maxDecimals: decimals, signed: signed);
    if (!showCurrency || symbol.isEmpty) return plain;
    if (plain.startsWith('-') || plain.startsWith('+')) {
      return '${plain[0]}$symbol${plain.substring(1)}';
    }
    return '$symbol$plain';
  }
  return formatMoneyCompact(value, maxDecimals: decimals, signed: signed);
}

/// Formats a monetary amount with Indian digit grouping, rounding before the
/// sign decision so zero never displays `-` or `+`.
String formatMoneyCompact(
  double v, {
  int maxDecimals = 2,
  bool signed = false,
  bool trimZeros = true,
}) {
  final parts = _roundMoneyParts(v, maxDecimals, trimZeros: trimZeros);
  final grouped = groupIndianDigits(parts.intPart);
  final number = parts.decPart.isEmpty ? grouped : '$grouped.${parts.decPart}';

  if (parts.isZero) return number;
  if (signed) {
    return '${parts.isNegative ? '-' : '+'}$number';
  }
  return '${parts.isNegative ? '-' : ''}$number';
}

/// Formats an INR amount with Indian grouping and optional currency symbol.
/// Rounding happens before the sign check so `-0.0` / `-0.4` render as `0`.
String formatInrGrouped(
  double value, {
  int decimals = 2,
  bool trimZeros = true,
  bool signed = false,
  bool showCurrency = false,
}) {
  final plain = formatMoneyCompact(
    value,
    maxDecimals: decimals,
    signed: signed,
    trimZeros: trimZeros,
  );
  if (!showCurrency) return plain;
  if (plain.startsWith('-') || plain.startsWith('+')) {
    return '${plain[0]}₹${plain.substring(1)}';
  }
  return '₹$plain';
}
