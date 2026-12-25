/// Pure on-device deterministic parser for Indian receipts and UPI screenshots.
/// Produces an editable draft only — never writes directly to the ledger and
/// never logs raw receipt text.
class ReceiptDraft {
  const ReceiptDraft({
    this.amountPaise,
    this.direction,
    this.date,
    this.merchant,
    this.upiReference,
    required this.confidence,
  });

  final int? amountPaise;
  /// `'expense'` or `'income'` when direction keywords are recognized.
  final String? direction;
  final DateTime? date;
  final String? merchant;
  final String? upiReference;
  /// `0.0 .. 1.0` heuristic confidence; callers always show review UI.
  final double confidence;

  bool get needsReview => confidence < 0.85 || amountPaise == null;
}

class ReceiptTextParser {
  ReceiptTextParser._();

  static final RegExp _amountRe = RegExp(
    r'(?:₹|rs\.?|inr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );
  static final RegExp _dateDmyRe =
      RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{4})\b');
  static final RegExp _dateIsoRe =
      RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b');
  static final RegExp _upiRefRe = RegExp(
    r'(?:utr|upi\s*ref(?:erence)?|ref(?:\s*no\.?)?)[:\s#-]*([0-9]{12})',
    caseSensitive: false,
  );

  static ReceiptDraft parse(String rawText) {
    final text = rawText.trim();
    if (text.isEmpty) {
      return const ReceiptDraft(confidence: 0.0);
    }

    final amountPaise = _extractAmountPaise(text);
    final direction = _extractDirection(text);
    final date = _extractDate(text);
    final upiRef = _upiRefRe.firstMatch(text)?.group(1);
    final merchant = _extractMerchant(text);

    var score = 0.0;
    if (amountPaise != null && amountPaise > 0) score += 0.45;
    if (direction != null) score += 0.25;
    if (date != null) score += 0.15;
    if (merchant != null && merchant.isNotEmpty) score += 0.15;

    return ReceiptDraft(
      amountPaise: amountPaise,
      direction: direction,
      date: date,
      merchant: merchant,
      upiReference: upiRef,
      confidence: score.clamp(0.0, 1.0),
    );
  }

  static int? _extractAmountPaise(String text) {
    final matches = _amountRe.allMatches(text);
    int? best;
    for (final m in matches) {
      final raw = m.group(1)?.replaceAll(',', '');
      if (raw == null || raw.isEmpty) continue;
      final parts = raw.split('.');
      final rupees = int.tryParse(parts[0]);
      if (rupees == null) continue;
      var paise = 0;
      if (parts.length > 1) {
        final dec = parts[1].padRight(2, '0').substring(0, 2);
        paise = int.tryParse(dec) ?? 0;
      }
      final total = rupees * 100 + paise;
      if (total > 0 && (best == null || total > best)) {
        best = total;
      }
    }
    return best;
  }

  static String? _extractDirection(String text) {
    final lower = text.toLowerCase();
    const expenseWords = ['paid to', 'debited', 'sent to', 'payment to', 'total due'];
    const incomeWords = ['credited', 'received from', 'refund', 'cashback'];

    for (final w in incomeWords) {
      if (lower.contains(w)) return 'income';
    }
    for (final w in expenseWords) {
      if (lower.contains(w)) return 'expense';
    }
    return null;
  }

  static DateTime? _extractDate(String text) {
    final dmy = _dateDmyRe.firstMatch(text);
    if (dmy != null) {
      final day = int.tryParse(dmy.group(1)!);
      final month = int.tryParse(dmy.group(2)!);
      final year = int.tryParse(dmy.group(3)!);
      if (day != null &&
          month != null &&
          year != null &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return DateTime.utc(year, month, day);
      }
    }
    final iso = _dateIsoRe.firstMatch(text);
    if (iso != null) {
      final year = int.tryParse(iso.group(1)!);
      final month = int.tryParse(iso.group(2)!);
      final day = int.tryParse(iso.group(3)!);
      if (day != null &&
          month != null &&
          year != null &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return DateTime.utc(year, month, day);
      }
    }
    return null;
  }

  static String? _extractMerchant(String text) {
    final paidTo = RegExp(
      r'(?:paid to|received from|sent to)\s+([A-Za-z0-9 &.\-]{2,40})',
      caseSensitive: false,
    ).firstMatch(text);
    if (paidTo != null) {
      return paidTo.group(1)?.trim();
    }
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.length >= 3 &&
          line.length <= 40 &&
          !line.toLowerCase().contains('total') &&
          !_amountRe.hasMatch(line)) {
        return line;
      }
    }
    return null;
  }
}
