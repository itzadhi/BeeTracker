import 'package:intl/intl.dart';

/// Formats amounts in Indian Rupees (INR) with Indian numbering grouping.
abstract final class InrFormat {
  static final NumberFormat _whole = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹ ',
    decimalDigits: 0,
  );

  static final NumberFormat _decimal = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹ ',
    decimalDigits: 2,
  );

  static String format(double amount, {bool showSign = false}) {
    final absVal = amount.abs();
    final isWhole = (absVal - absVal.roundToDouble()).abs() < 0.005;
    final formatted = isWhole ? _whole.format(absVal) : _decimal.format(absVal);
    if (amount < 0) return '- $formatted';
    if (showSign && amount > 0) return '+ $formatted';
    return formatted;
  }

  static String compact(double amount) {
    final absVal = amount.abs();
    final prefix = amount < 0 ? '- ₹ ' : '₹ ';
    if (absVal >= 10000000) {
      return '$prefix${(absVal / 10000000).toStringAsFixed(2)} Cr';
    }
    if (absVal >= 100000) {
      return '$prefix${(absVal / 100000).toStringAsFixed(2)} L';
    }
    return format(amount);
  }
}
