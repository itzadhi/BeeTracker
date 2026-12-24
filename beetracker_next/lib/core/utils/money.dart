import 'package:flutter/foundation.dart';

import 'inr_format.dart';

/// Immutable INR money value stored strictly as integer minor units (paise).
@immutable
final class Money implements Comparable<Money> {
  const Money.fromPaise(this.paise);

  factory Money.fromRupees(double rupees) =>
      Money.fromPaise(InrFormat.toPaise(rupees));

  static const Money zero = Money.fromPaise(0);

  final int paise;

  double get rupees => paise / 100.0;
  bool get isZero => paise == 0;
  bool get isNegative => paise < 0;
  bool get isPositive => paise > 0;

  Money operator +(Money other) => Money.fromPaise(paise + other.paise);
  Money operator -(Money other) => Money.fromPaise(paise - other.paise);
  Money operator -() => Money.fromPaise(-paise);
  Money abs() => Money.fromPaise(paise.abs());

  String format({bool showSign = false, bool forceDecimals = false}) =>
      InrFormat.formatPaise(
        paise,
        showPlusForPositive: showSign,
        forceDecimals: forceDecimals,
      );

  String formatCompact() => InrFormat.compact(rupees);

  @override
  int compareTo(Money other) => paise.compareTo(other.paise);

  @override
  bool operator ==(Object other) => other is Money && other.paise == paise;

  @override
  int get hashCode => paise.hashCode;

  @override
  String toString() => format(forceDecimals: true);
}
