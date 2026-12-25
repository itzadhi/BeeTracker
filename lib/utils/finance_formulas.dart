import 'dart:math' as math;

/// Pure integer minor-unit (paise) financial formula engine for BeeTracker.
/// Every monetary input and output is in integer paise (`1 INR = 100 paise`)
/// to prevent binary floating-point drift and negative zero (`-0.0`).
abstract final class FinanceFormulas {
  /// Account balance = opening + income - expense + transfersIn - transfersOut.
  /// Transfers are never counted as income or expense and net to zero globally.
  static int accountBalancePaise({
    required int openingBalancePaise,
    required int totalIncomePaise,
    required int totalExpensePaise,
    int transfersInPaise = 0,
    int transfersOutPaise = 0,
  }) {
    return openingBalancePaise +
        totalIncomePaise -
        totalExpensePaise +
        transfersInPaise -
        transfersOutPaise;
  }

  /// Net savings = income - expense.
  static int netSavingsPaise({
    required int totalIncomePaise,
    required int totalExpensePaise,
  }) {
    return totalIncomePaise - totalExpensePaise;
  }

  /// Savings rate % = (income - expense) / income * 100.
  /// Returns `0.0` when income is `<= 0` (never `NaN` or `Infinity`).
  static double savingsRatePercent({
    required int totalIncomePaise,
    required int totalExpensePaise,
  }) {
    if (totalIncomePaise <= 0) return 0.0;
    final raw =
        ((totalIncomePaise - totalExpensePaise) / totalIncomePaise) * 100.0;
    if (!raw.isFinite || raw == 0.0) return 0.0;
    return (raw * 10).round() / 10.0;
  }

  /// Percent change = (current - previous) / |previous| * 100.
  /// Returns `null` when [previous] is `0` so callers render "New" or "—".
  static double? percentChange({
    required int currentPaise,
    required int previousPaise,
  }) {
    if (previousPaise == 0) return null;
    final raw =
        ((currentPaise - previousPaise) / previousPaise.abs()) * 100.0;
    if (!raw.isFinite) return null;
    if (raw == 0.0) return 0.0;
    return (raw * 10).round() / 10.0;
  }

  /// Category share percentages using the largest-remainder method so the
  /// returned integers always sum to **exactly 100** when total > 0.
  static List<int> categorySharesLargestRemainder(List<int> amountsPaise) {
    if (amountsPaise.isEmpty) return const [];
    final safeAmounts =
        amountsPaise.map((a) => a < 0 ? 0 : a).toList(growable: false);
    final total = safeAmounts.fold<int>(0, (acc, v) => acc + v);
    if (total <= 0) {
      return List<int>.filled(safeAmounts.length, 0);
    }

    final exact = safeAmounts.map((a) => (a * 100.0) / total).toList();
    final floors = exact.map((e) => e.floor()).toList();
    var remainder = 100 - floors.fold<int>(0, (acc, v) => acc + v);

    final order = List<int>.generate(exact.length, (i) => i)
      ..sort((a, b) {
        final fracA = exact[a] - floors[a];
        final fracB = exact[b] - floors[b];
        final cmp = fracB.compareTo(fracA);
        return cmp != 0 ? cmp : a.compareTo(b);
      });

    for (var i = 0; i < remainder; i++) {
      floors[order[i % order.length]] += 1;
    }
    return floors;
  }

  /// Budget used % = spent / budget * 100. Returns `0.0` when budget <= 0.
  static double budgetUsedPercent({
    required int spentPaise,
    required int budgetPaise,
  }) {
    if (budgetPaise <= 0) return 0.0;
    final raw = (spentPaise / budgetPaise) * 100.0;
    if (!raw.isFinite || raw == 0.0) return 0.0;
    return (raw * 10).round() / 10.0;
  }

  /// Remaining budget = budget - spent (negative means over budget).
  static int budgetRemainingPaise({
    required int budgetPaise,
    required int spentPaise,
  }) {
    return budgetPaise - spentPaise;
  }

  /// Goal progress ring value clamped to `0.0 .. 100.0`.
  static double goalProgressClamped({
    required int savedPaise,
    required int targetPaise,
  }) {
    if (targetPaise <= 0 || savedPaise <= 0) return 0.0;
    final raw = (savedPaise / targetPaise) * 100.0;
    if (!raw.isFinite) return 0.0;
    final clamped = raw.clamp(0.0, 100.0);
    return (clamped * 10).round() / 10.0;
  }

  /// Daily average = total / days (returns `0` if days <= 0).
  static int dailyAveragePaise({
    required int totalPaise,
    required int days,
  }) {
    if (days <= 0) return 0;
    return (totalPaise / days).round();
  }

  /// Computes next recurring due date with exact month-end and leap-year rules.
  /// [anchorDay] preserves the original day (e.g. Jan 31 -> Feb 28 -> Mar 31).
  static DateTime nextRecurringDueDate({
    required DateTime current,
    required String frequency,
    int? anchorDay,
  }) {
    final desiredDay = anchorDay ?? current.day;
    switch (frequency.toLowerCase()) {
      case 'daily':
        return DateTime.utc(current.year, current.month, current.day + 1);
      case 'weekly':
        return DateTime.utc(current.year, current.month, current.day + 7);
      case 'monthly':
        final nextMonth = current.month == 12 ? 1 : current.month + 1;
        final nextYear = current.month == 12 ? current.year + 1 : current.year;
        final maxDay = _daysInMonth(nextYear, nextMonth);
        return DateTime.utc(
          nextYear,
          nextMonth,
          desiredDay > maxDay ? maxDay : desiredDay,
        );
      case 'yearly':
        final nextYear = current.year + 1;
        final maxDay = _daysInMonth(nextYear, current.month);
        return DateTime.utc(
          nextYear,
          current.month,
          desiredDay > maxDay ? maxDay : desiredDay,
        );
      default:
        throw ArgumentError('Unsupported frequency: $frequency');
    }
  }

  static int _daysInMonth(int year, int month) {
    return DateTime.utc(year, month + 1, 0).day;
  }

  /// Monthly EMI in paise: `P * r * (1+r)^n / ((1+r)^n - 1)`.
  static int calculateEmiPaise({
    required int principalPaise,
    required double annualRatePercent,
    required int months,
  }) {
    if (principalPaise <= 0 || months <= 0) return 0;
    if (annualRatePercent <= 0) return (principalPaise / months).round();
    final r = annualRatePercent / 12.0 / 100.0;
    final factor = math.pow(1 + r, months).toDouble();
    return (principalPaise * r * factor / (factor - 1)).round();
  }

  /// Simple interest in paise: `P * R * T / 100`.
  static int calculateSimpleInterestPaise({
    required int principalPaise,
    required double annualRatePercent,
    required double years,
  }) {
    if (principalPaise <= 0 || annualRatePercent <= 0 || years <= 0) return 0;
    return (principalPaise * annualRatePercent * years / 100.0).round();
  }

  /// Compound interest in paise: `P * (1 + r/n)^(n*t) - P`.
  static int calculateCompoundInterestPaise({
    required int principalPaise,
    required double annualRatePercent,
    required int compoundsPerYear,
    required double years,
  }) {
    if (principalPaise <= 0 ||
        annualRatePercent <= 0 ||
        compoundsPerYear <= 0 ||
        years <= 0) {
      return 0;
    }
    final r = annualRatePercent / 100.0;
    final amount =
        principalPaise * math.pow(1 + r / compoundsPerYear, compoundsPerYear * years);
    return (amount - principalPaise).round();
  }
}
