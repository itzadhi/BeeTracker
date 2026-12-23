import 'package:intl/intl.dart';

/// Central INR amount formatter using integer minor units (paise) so
/// floating-point drift and negative zero (`-₹0` / `-0.004`) never occur.
abstract final class InrFormat {
  static final NumberFormat _whole = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static final NumberFormat _decimal = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  /// Converts a rupee [double] to rounded integer paise (minor units).
  static int toPaise(double rupees) {
    if (rupees.isNaN || rupees.isInfinite) return 0;
    return (rupees * 100).round();
  }

  /// Formats an exact integer [paise] value. Zero never carries a sign.
  static String formatPaise(
    int paise, {
    bool showPlusForPositive = false,
    bool forceDecimals = false,
  }) {
    if (paise == 0) {
      return forceDecimals ? _decimal.format(0) : _whole.format(0);
    }
    final isNeg = paise < 0;
    final absPaise = paise.abs();
    final rupees = absPaise / 100.0;
    final hasFraction = (absPaise % 100) != 0;
    final body = (forceDecimals || hasFraction)
        ? _decimal.format(rupees)
        : _whole.format(rupees);
    if (isNeg) return '-$body';
    if (showPlusForPositive) return '+$body';
    return body;
  }

  /// Formats a rupee [double] by rounding to paise BEFORE deciding the sign.
  static String format(
    double amount, {
    bool showSign = false,
    bool forceDecimals = false,
  }) {
    return formatPaise(
      toPaise(amount),
      showPlusForPositive: showSign,
      forceDecimals: forceDecimals,
    );
  }

  /// Formats an expense magnitude: returns clean `₹0` when zero, `-₹...` when > 0.
  static String formatExpense(double magnitude, {bool forceDecimals = false}) {
    final paise = toPaise(magnitude).abs();
    if (paise == 0) {
      return formatPaise(0, forceDecimals: forceDecimals);
    }
    return formatPaise(-paise, forceDecimals: forceDecimals);
  }

  static String compact(double amount) {
    final paise = toPaise(amount);
    if (paise == 0) return _whole.format(0);
    final sign = paise < 0 ? '-' : '';
    final absRupees = paise.abs() / 100.0;
    if (absRupees >= 10000000) {
      return '$sign₹${(absRupees / 10000000).toStringAsFixed(2)} Cr';
    }
    if (absRupees >= 100000) {
      return '$sign₹${(absRupees / 100000).toStringAsFixed(2)} L';
    }
    return formatPaise(paise);
  }
}
