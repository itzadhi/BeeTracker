import '../../utils/currency_aliases.dart';

/// Bill type
///
/// AI multimodal bookkeeping foundation · Data model. The foundation (Layer 1) converts text/image/audio input
/// into `List<BillInfo>`, after which the application layer (Layer 2 `AiBookkeeper`) saves them record by record.
/// All fields are nullable, reflecting the actual uncertainty of AI extraction; validation/fallbacks are uniformly
/// done in `JsonResponseParser._sanitize`.
enum BillType {
  /// Income
  income,

  /// Expense
  expense,

  /// Transfer
  transfer,
}

/// Bill information
class BillInfo {
  /// Amount (negative for expense, positive for income, positive for transfer)
  final double? amount;

  /// Occurrence time
  final DateTime? time;

  /// Note (note ≤15 words, prompt has instructed AI to simplify long titles itself)
  final String? note;

  /// Category name (matched from user category list, or named by AI itself)
  final String? category;

  /// Income/Expense/Transfer
  final BillType? type;

  /// Payment account (income/expense scenario)
  final String? account;

  /// Source account (transfer scenario)
  final String? fromAccount;

  /// Target account (transfer scenario)
  final String? toAccount;

  /// Tag list
  final List<String>? tags;

  /// Transaction currency (ISO 4217 uppercase). `null` = AI not recognized → falls back to ledger base currency upon saving
  /// (.docs/multi-currency-ai A1). See [_parseCurrency] for parsing/fallback.
  final String? currency;

  /// Ledger ID (injected by application layer, AI is unaware)
  final int? ledgerId;

  /// Confidence 0.0 - 1.0
  final double confidence;

  const BillInfo({
    this.amount,
    this.time,
    this.note,
    this.category,
    this.type,
    this.account,
    this.fromAccount,
    this.toAccount,
    this.tags,
    this.currency,
    this.ledgerId,
    this.confidence = 0.0,
  });

  /// Information completeness: both amount + time are present.
  ///
  /// Note: After [JsonResponseParser._sanitize], the time field is guaranteed to be non-null
  /// (parser internally falls back to `DateTime.now()`), so this getter is mainly used for
  /// tests or boundary troubleshooting, and business code does not need to check `isComplete` again.
  bool get isComplete => amount != null && time != null;

  /// Derives a new instance, reusing original values by default.
  BillInfo copyWith({
    double? amount,
    DateTime? time,
    String? note,
    String? category,
    BillType? type,
    String? account,
    String? fromAccount,
    String? toAccount,
    List<String>? tags,
    String? currency,
    int? ledgerId,
    double? confidence,
  }) {
    return BillInfo(
      amount: amount ?? this.amount,
      time: time ?? this.time,
      note: note ?? this.note,
      category: category ?? this.category,
      type: type ?? this.type,
      account: account ?? this.account,
      fromAccount: fromAccount ?? this.fromAccount,
      toAccount: toAccount ?? this.toAccount,
      tags: tags ?? this.tags,
      currency: currency ?? this.currency,
      ledgerId: ledgerId ?? this.ledgerId,
      confidence: confidence ?? this.confidence,
    );
  }

  /// Construct from the JSON object returned by the AI.
  ///
  /// Fault tolerance:
  /// - `amount` / `confidence` compatible with string numbers (some models spit `"-800.00"`,
  ///   or even with thousands separator `"1,234.50"`), treated as missing when unparsable
  /// - `note` compatible with old field name `merchant`
  /// - `from_account` / `to_account` compatible with camelCase
  /// - `tag` / `tags` compatible with single string and string array
  /// - `time` strings with embedded spaces are automatically stripped then parsed (to handle AI occasionally spitting
  ///   formats like `"2222 2-1-26T18:08:00"`), and support Chinese format
  ///   `"2026年5月29日 23:35:16"`; returns null when still unparsable,
  ///   which is fallen back to current time by [JsonResponseParser._sanitize].
  factory BillInfo.fromJson(Map<String, dynamic> json) {
    return BillInfo(
      amount: _parseDouble(json['amount']),
      time: _parseTime(json['time']),
      note: json['note'] as String? ?? json['merchant'] as String?,
      category: json['category'] as String?,
      type: _parseBillType(json['type']),
      account: json['account'] as String?,
      fromAccount:
          json['from_account'] as String? ?? json['fromAccount'] as String?,
      toAccount: json['to_account'] as String? ?? json['toAccount'] as String?,
      tags: _parseTags(json['tags'] ?? json['tag']),
      currency: _parseCurrency(
          json['currency'] ?? json['currency_code'] ?? json['currencyCode']),
      ledgerId: json['ledgerId'] as int?,
      confidence: _parseDouble(json['confidence']) ?? 0.8,
    );
  }

  Map<String, dynamic> toJson() => {
        'amount': amount,
        'time': time?.toIso8601String(),
        'note': note,
        'category': category,
        'type': type?.name,
        'account': account,
        'from_account': fromAccount,
        'to_account': toAccount,
        'tags': tags,
        'currency': currency,
        'ledgerId': ledgerId,
        'confidence': confidence,
      };

  /// Parse numeric field, compatible with `num` and string (some models output amount as `"-800.00"`,
  /// or even with thousands separator `"1,234.50"`). Returns null if unparsable, left to upper layer for fallback/discard.
  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) {
      // Remove thousands separator comma (half/full-width) and spaces; retain minus sign and decimal point for tryParse.
      final cleaned = value.replaceAll(RegExp(r'[,，\s]'), '');
      if (cleaned.isEmpty) return null;
      return double.tryParse(cleaned);
    }
    return null;
  }

  static DateTime? _parseTime(dynamic value) {
    if (value is! String) return null;
    final raw = value.trim();
    if (raw.isEmpty) return null;
    final direct = DateTime.tryParse(raw);
    if (direct != null) return direct;
    // AI occasionally inserts spaces in ISO8601 (e.g. `"2222 2-1-26T18:08:00"`), strip and retry
    final stripped = DateTime.tryParse(raw.replaceAll(RegExp(r'\s+'), ''));
    if (stripped != null) return stripped;
    // Localized / Chinese format (e.g. `"2026年5月29日 23:35:16"`): regex extract year, month, day, hour, minute, second.
    final m = RegExp(
      r'(\d{4})\s*[年./-]\s*(\d{1,2})\s*[月./-]\s*(\d{1,2})\s*日?'
      r'(?:[\sT]+(\d{1,2})\s*[:时点]\s*(\d{1,2})(?:\s*[:分]\s*(\d{1,2}))?)?',
    ).firstMatch(raw);
    if (m == null) return null;
    int g(int i) => int.tryParse(m.group(i) ?? '') ?? 0;
    final month = g(2);
    final day = g(3);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return DateTime(g(1), month, day, g(4), g(5), g(6));
  }

  /// Currency parsing (.docs/multi-currency-ai A4): ISO code direct → colloquial/symbol alias fallback.
  ///
  /// If it cannot be uniquely determined (unknown code, ambiguous symbols `$`/`¥` without context), it returns null as missing
  /// handling, falling back to ledger base currency upon saving — **never guess**, guessing the wrong currency is much more costly than failing to recognize it.
  /// Ledger/account context is not available here, so `disambiguateWith` is not passed; scenarios requiring disambiguation
  /// are determined later by [BillCreationService] when ledger context is available.
  static String? _parseCurrency(dynamic value) {
    if (value is! String) return null;
    return currencyCodeFromAlias(value);
  }

  static BillType? _parseBillType(dynamic value) {
    if (value == null) return null;
    final str = value.toString().toLowerCase();
    if (str.contains('income') || str == '收入') return BillType.income;
    if (str.contains('expense') || str == '支出') return BillType.expense;
    if (str.contains('transfer') || str == '转账' || str == '轉帳') {
      return BillType.transfer;
    }
    return null;
  }

  static List<String>? _parseTags(dynamic value) {
    if (value == null) return null;
    final tags = <String>[];
    if (value is String) {
      tags.addAll(value
          .split(RegExp(r'[,\n，、;；|]+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty));
    } else if (value is List) {
      tags.addAll(value
          .map((item) => item.toString().trim())
          .where((s) => s.isNotEmpty));
    }
    return tags.isEmpty ? null : tags;
  }

  @override
  String toString() {
    return 'BillInfo(amount: $amount, time: $time, note: $note, category: $category, '
        'type: $type, account: $account, fromAccount: $fromAccount, '
        'toAccount: $toAccount, tags: $tags, currency: $currency)';
  }
}
