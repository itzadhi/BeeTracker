/// Pure function layer for multi-currency MVP: no IO, unit testable.
/// Direction convention: EffectiveRate.rate = "1 quote = rate base" (decimal string).
/// Red line: missing exchange rate is missing, never silently fall back to 1.0 (README D5, known bug lessons from Maybe).
library;

class EffectiveRate {
  final String rate;
  final bool manual;
  final String? rateDate; // Data date for automatic source; manual is null
  const EffectiveRate({required this.rate, required this.manual, this.rateDate});
}

/// Reciprocal: input "1 base = x quote", output "1 quote = ? base" string (12 significant digits).
String invertRate(num oneBaseEqualsXQuote) {
  if (oneBaseEqualsXQuote <= 0) {
    throw ArgumentError.value(oneBaseEqualsXQuote, 'oneBaseEqualsXQuote', 'Must be a positive number');
  }
  return (1 / oneBaseEqualsXQuote).toStringAsPrecision(12);
}

/// Synthesize effective exchange rates: manual > latest automatic; quotes missing on both sides do not appear in results.
Map<String, EffectiveRate> mergeEffectiveRates({
  required List<({String quote, String rate, String rateDate})> autoRates,
  required List<({String quote, String rate})> overrides,
}) {
  final result = <String, EffectiveRate>{};
  for (final a in autoRates) {
    result[a.quote.toUpperCase()] =
        EffectiveRate(rate: a.rate, manual: false, rateDate: a.rateDate);
  }
  for (final o in overrides) {
    result[o.quote.toUpperCase()] = EffectiveRate(rate: o.rate, manual: true);
  }
  return result;
}

/// Transaction-level multi-currency (v30): nativeAmount = amount × rate (1 account currency = rate ledger base currency).
/// Account currency == base currency → direct amount (rate 1, no lookup);
/// Missing / invalid / non-positive rate → return null (L8: manual entry required, never silently record as 1.0).
/// Direction reuses this file's convention (1 quote = rate base; quote = account currency, base = ledger base currency).
double? computeNativeAmount({
  required double amount,
  required String accountCurrency,
  required String ledgerBase,
  required Map<String, EffectiveRate> rates,
}) {
  if (accountCurrency.toUpperCase() == ledgerBase.toUpperCase()) return amount;
  final er = rates[accountCurrency.toUpperCase()];
  if (er == null) return null;
  final r = double.tryParse(er.rate);
  if (r == null || r <= 0) return null;
  return amount * r;
}

class ConvertedNetWorth {
  final double totalAssets;
  final double totalLiabilities;
  final double netWorth;
  final Map<String, double> netByCurrency; // Net worth per currency converted to base (convertible only)
  final List<String> missingCurrencies; // Missing exchange rate → excluded, UI must explicitly indicate
  final String? oldestRateDate; // Oldest automatic date involved in conversion (for footnote); all manual is null
  const ConvertedNetWorth({
    required this.totalAssets,
    required this.totalLiabilities,
    required this.netWorth,
    required this.netByCurrency,
    required this.missingCurrencies,
    required this.oldestRateDate,
  });
}

/// General conversion: convert to base according to currency amount table. Reused for net worth details/grouped sub-totals/composition charts.
/// Base its own rate=1; certain currency lacks valid exchange rate (rate parse failure / non-positive) → excluded and listed in missing,
/// Never silently convert at 1.0 (README D5). Missing is sorted for stable UI display.
({double total, Map<String, double> convertedByCurrency, List<String> missingCurrencies})
    convertAmountsToBase({
  required Map<String, double> amounts, // Currency (any case) -> original currency amount
  required Map<String, EffectiveRate> rates,
  required String base,
}) {
  var total = 0.0;
  final convertedByCurrency = <String, double>{};
  final missing = <String>[];
  final baseUp = base.toUpperCase();
  for (final e in amounts.entries) {
    final code = e.key.toUpperCase();
    double? rate;
    if (code == baseUp) {
      rate = 1.0;
    } else {
      final eff = rates[code];
      if (eff != null) rate = double.tryParse(eff.rate);
    }
    if (rate == null || rate <= 0) {
      missing.add(code);
      continue;
    }
    final converted = e.value * rate;
    convertedByCurrency[code] = converted;
    total += converted;
  }
  missing.sort();
  return (total: total, convertedByCurrency: convertedByCurrency, missingCurrencies: missing);
}

/// Conversion aggregation (double for display only, not stored in DB — README D8).
ConvertedNetWorth computeConvertedNetWorth({
  required Map<String, ({double totalAssets, double totalLiabilities, double netWorth})> breakdown,
  required Map<String, EffectiveRate> rates,
  required String base,
}) {
  var assets = 0.0, liabilities = 0.0, net = 0.0;
  final netByCurrency = <String, double>{};
  final missing = <String>[];
  String? oldest;
  final baseUp = base.toUpperCase();
  for (final e in breakdown.entries) {
    final code = e.key.toUpperCase();
    double? rate;
    String? rateDate;
    if (code == baseUp) {
      rate = 1.0;
    } else {
      final eff = rates[code];
      if (eff != null) {
        rate = double.tryParse(eff.rate);
        rateDate = eff.rateDate;
      }
    }
    if (rate == null || rate <= 0) {
      missing.add(code);
      continue;
    }
    // Only currencies participating in conversion are counted towards the oldest date (spec: oldest automatic date participating in conversion)
    if (rateDate != null && (oldest == null || rateDate.compareTo(oldest) < 0)) {
      oldest = rateDate;
    }
    assets += e.value.totalAssets * rate;
    liabilities += e.value.totalLiabilities * rate;
    net += e.value.netWorth * rate;
    netByCurrency[code] = e.value.netWorth * rate;
  }
  missing.sort();
  return ConvertedNetWorth(
    totalAssets: assets,
    totalLiabilities: liabilities,
    netWorth: net,
    netByCurrency: netByCurrency,
    missingCurrencies: missing,
    oldestRateDate: oldest,
  );
}
