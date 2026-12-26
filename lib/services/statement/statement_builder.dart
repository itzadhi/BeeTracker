import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../../utils/format_money.dart';
import 'statement_models.dart';

/// Deterministic IST (`UTC+05:30`) period resolution, integer minor-unit math,
/// Indian grouping formatter, checksum Statement ID, and strict pre-render
/// verification for Statement of Accounts PDFs.
class StatementBuilder {
  StatementBuilder._();

  static const Duration istOffset = Duration(hours: 5, minutes: 30);

  /// Converts a UTC timestamp to IST wall-clock DateTime (stored with isUtc=true
  /// purely as a carrier for IST calendar fields).
  static DateTime toIstWallClock(DateTime dt) {
    final u = dt.toUtc().add(istOffset);
    return DateTime.utc(
      u.year,
      u.month,
      u.day,
      u.hour,
      u.minute,
      u.second,
      u.millisecond,
    );
  }

  /// Start of IST day (inclusive) returned in UTC.
  static DateTime istStartOfDayUtc(DateTime istDate) =>
      DateTime.utc(istDate.year, istDate.month, istDate.day).subtract(istOffset);

  /// End of IST day (inclusive, 23:59:59.999) returned in UTC.
  static DateTime istEndOfDayUtc(DateTime istDate) =>
      DateTime.utc(istDate.year, istDate.month, istDate.day, 23, 59, 59, 999)
          .subtract(istOffset);

  /// Resolves a preset period relative to [nowUtc] in IST.
  /// Indian financial year runs 1 April to 31 March.
  static ({DateTime startIst, DateTime endIst}) resolvePreset(
    StatementPeriodPreset preset, {
    DateTime? nowUtc,
  }) {
    final nowIst = toIstWallClock(nowUtc ?? DateTime.now().toUtc());
    final today = DateTime.utc(nowIst.year, nowIst.month, nowIst.day);
    return switch (preset) {
      StatementPeriodPreset.thisMonth => (
          startIst: DateTime.utc(today.year, today.month, 1),
          endIst: DateTime.utc(today.year, today.month + 1, 0),
        ),
      StatementPeriodPreset.lastMonth => (
          startIst: DateTime.utc(today.year, today.month - 1, 1),
          endIst: DateTime.utc(today.year, today.month, 0),
        ),
      StatementPeriodPreset.last3Months => (
          startIst: DateTime.utc(today.year, today.month - 2, 1),
          endIst: today,
        ),
      StatementPeriodPreset.thisFinancialYear => () {
          final fyStartYear = today.month >= 4 ? today.year : today.year - 1;
          return (
            startIst: DateTime.utc(fyStartYear, 4, 1),
            endIst: DateTime.utc(fyStartYear + 1, 3, 31),
          );
        }(),
      StatementPeriodPreset.lastFinancialYear => () {
          final fyStartYear = today.month >= 4 ? today.year - 1 : today.year - 2;
          return (
            startIst: DateTime.utc(fyStartYear, 4, 1),
            endIst: DateTime.utc(fyStartYear + 1, 3, 31),
          );
        }(),
      StatementPeriodPreset.custom => (
          startIst: DateTime.utc(today.year, today.month, 1),
          endIst: today,
        ),
    };
  }

  /// Formats integer minor units with Indian digit grouping (`₹1,23,456.00`).
  /// Zero never displays a sign and negative zero never appears.
  static String formatMinor(
    int minorUnits, {
    bool withSymbol = true,
    String symbol = '₹',
  }) {
    final isZero = minorUnits == 0;
    final isNeg = minorUnits < 0;
    final abs = minorUnits.abs();
    final rupees = abs ~/ 100;
    final paise = abs % 100;
    final grouped = groupIndianDigits(rupees.toString());
    final dec = paise.toString().padLeft(2, '0');
    final numText = '$grouped.$dec';
    if (isZero) return withSymbol ? '$symbol $numText' : numText;
    final sign = isNeg ? '-' : '';
    return withSymbol ? '$sign$symbol $numText' : '$sign$numText';
  }

  /// Formats a date as `DD/MM/YYYY`.
  static String formatDate(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd/$mm/${d.year}';
  }

  /// Formats a timestamp as `DD/MM/YYYY HH:mm IST`.
  static String formatDateTimeIst(DateTime ist) {
    final hh = ist.hour.toString().padLeft(2, '0');
    final mi = ist.minute.toString().padLeft(2, '0');
    return '${formatDate(ist)} $hh:$mi IST';
  }

  /// Replaces characters outside Latin + Rupee (`₹`) + basic punctuation so
  /// embedded NotoSans never outputs empty tofu boxes.
  static ({String text, int replaced}) sanitizeForPdfFont(String raw) {
    final buf = StringBuffer();
    var replaced = 0;
    for (final rune in raw.runes) {
      final supported = (rune >= 0x20 && rune <= 0x7E) ||
          (rune >= 0xA0 && rune <= 0x24F) ||
          rune == 0x20B9 || // ₹
          rune == 0x2013 || // –
          rune == 0x2014 || // —
          rune == 0x2018 ||
          rune == 0x2019 ||
          rune == 0x201C ||
          rune == 0x201D ||
          rune == 0x2022 || // •
          rune == 0x2026; // …
      if (supported) {
        buf.writeCharCode(rune);
      } else if (rune == 0x0A || rune == 0x0D || rune == 0x09) {
        buf.write(' ');
      } else {
        replaced++;
      }
    }
    var result = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (replaced > 0 && result.isEmpty) {
      result = '[non-Latin text]';
    } else if (replaced > 0) {
      result = '$result [non-Latin text omitted]';
    }
    return (text: result, replaced: replaced);
  }

  /// Builds an ASCII-safe statement file name.
  static String buildFileName({
    required String accountLabel,
    required DateTime startIst,
    required DateTime endIst,
  }) {
    final safeAcc = accountLabel
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final accPart = safeAcc.isEmpty ? 'Account' : safeAcc;
    String isoDate(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    return 'WaveTracker_Statement_${accPart}_${isoDate(startIst)}_to_${isoDate(endIst)}.pdf';
  }

  /// Deterministic ordering: IST occurred timestamp -> createdAt -> id.
  static int compareTx(StatementTxInput a, StatementTxInput b) {
    final c1 = a.occurredAtUtc.compareTo(b.occurredAtUtc);
    if (c1 != 0) return c1;
    final c2 = a.createdAtUtc.compareTo(b.createdAtUtc);
    if (c2 != 0) return c2;
    return a.id.compareTo(b.id);
  }

  static int _expectedCountInPeriod({
    required List<StatementTxInput> txs,
    required DateTime startUtc,
    required DateTime endUtc,
    required StatementOptions options,
  }) {
    var count = 0;
    for (final tx in txs) {
      if (tx.occurredAtUtc.isBefore(startUtc) ||
          tx.occurredAtUtc.isAfter(endUtc)) {
        continue;
      }
      if (options.filterKind != null && tx.kind != options.filterKind) continue;
      if (options.filterCategory != null &&
          options.filterCategory!.isNotEmpty &&
          tx.categoryName.toLowerCase() !=
              options.filterCategory!.toLowerCase()) {
        continue;
      }
      if (options.filterPaymentMethod != null &&
          options.filterPaymentMethod!.isNotEmpty &&
          (tx.paymentMethod ?? '').toLowerCase() !=
              options.filterPaymentMethod!.toLowerCase()) {
        continue;
      }
      count++;
    }
    return count;
  }

  /// Builds a fully verified [StatementDocumentData]. Throws
  /// [StatementVerificationException] if any accounting invariant fails.
  static StatementDocumentData build({
    required String userId,
    required String holderName,
    required String holderEmail,
    required String currencyCode,
    required bool isAllAccounts,
    required Map<int, ({String name, int initialBalanceMinor})> accounts,
    required List<StatementTxInput> allTransactions,
    required StatementOptions options,
    DateTime? generatedAtUtc,
    int unsyncedCount = 0,
  }) {
    final startUtc = istStartOfDayUtc(options.periodStartIst);
    final endUtc = istEndOfDayUtc(options.periodEndIst);
    final genIst = toIstWallClock(generatedAtUtc ?? DateTime.now().toUtc());

    var nonLatinCount = 0;
    String clean(String s) {
      final res = sanitizeForPdfFont(s);
      nonLatinCount += res.replaced;
      return res.text;
    }

    final sections = <StatementAccountSection>[];
    var totalOpening = 0;
    var totalIncome = 0;
    var totalTransferIn = 0;
    var totalExpense = 0;
    var totalTransferOut = 0;
    var totalClosing = 0;
    var totalRows = 0;
    var expectedPeriodCount = 0;

    final sortedAccountEntries = accounts.entries.toList()
      ..sort((a, b) => a.value.name.compareTo(b.value.name));

    for (final entry in sortedAccountEntries) {
      final accId = entry.key;
      final accInfo = entry.value;
      final accTxs = allTransactions
          .where((tx) => tx.accountId == accId)
          .toList()
        ..sort(compareTx);

      expectedPeriodCount += _expectedCountInPeriod(
        txs: accTxs,
        startUtc: startUtc,
        endUtc: endUtc,
        options: options,
      );

      var opening = accInfo.initialBalanceMinor;
      final periodTxs = <StatementTxInput>[];
      for (final tx in accTxs) {
        if (tx.occurredAtUtc.isBefore(startUtc)) {
          opening += tx.signedMinor;
        } else if (!tx.occurredAtUtc.isAfter(endUtc)) {
          if (options.filterKind != null && tx.kind != options.filterKind) {
            continue;
          }
          if (options.filterCategory != null &&
              options.filterCategory!.isNotEmpty &&
              tx.categoryName.toLowerCase() !=
                  options.filterCategory!.toLowerCase()) {
            continue;
          }
          if (options.filterPaymentMethod != null &&
              options.filterPaymentMethod!.isNotEmpty &&
              (tx.paymentMethod ?? '').toLowerCase() !=
                  options.filterPaymentMethod!.toLowerCase()) {
            continue;
          }
          periodTxs.add(tx);
        }
      }

      var running = opening;
      var income = 0;
      var transferIn = 0;
      var expense = 0;
      var transferOut = 0;
      final rows = <StatementRow>[];

      for (final tx in periodTxs) {
        final moneyIn = switch (tx.kind) {
          StatementRowKind.income ||
          StatementRowKind.transferIn ||
          StatementRowKind.adjustment =>
            tx.amountMinor,
          StatementRowKind.expense || StatementRowKind.transferOut => 0,
        };
        final moneyOut = switch (tx.kind) {
          StatementRowKind.expense ||
          StatementRowKind.transferOut =>
            tx.amountMinor,
          StatementRowKind.income ||
          StatementRowKind.transferIn ||
          StatementRowKind.adjustment =>
            0,
        };
        if (tx.kind == StatementRowKind.income ||
            tx.kind == StatementRowKind.adjustment) {
          income += tx.amountMinor;
        } else if (tx.kind == StatementRowKind.transferIn) {
          transferIn += tx.amountMinor;
        } else if (tx.kind == StatementRowKind.expense) {
          expense += tx.amountMinor;
        } else if (tx.kind == StatementRowKind.transferOut) {
          transferOut += tx.amountMinor;
        }

        running += moneyIn - moneyOut;

        final parts = <String>[clean(tx.categoryName)];
        if (options.includeNotes &&
            tx.note != null &&
            tx.note!.trim().isNotEmpty) {
          parts.add(clean(tx.note!.trim()));
        }
        if (options.includePaymentMethod &&
            tx.paymentMethod != null &&
            tx.paymentMethod!.trim().isNotEmpty) {
          parts.add(clean(tx.paymentMethod!.trim()));
        }
        if (options.includeTags && tx.tags.isNotEmpty) {
          parts.add(tx.tags.map((t) => '#${clean(t)}').join(' '));
        }

        rows.add(
          StatementRow(
            txId: tx.id,
            dateIst: toIstWallClock(tx.occurredAtUtc),
            kind: tx.kind,
            details: parts.join(' - '),
            moneyInMinor: moneyIn,
            moneyOutMinor: moneyOut,
            runningBalanceMinor: running,
            accountName: clean(accInfo.name),
          ),
        );
      }

      final section = StatementAccountSection(
        accountId: accId,
        accountName: clean(accInfo.name),
        openingBalanceMinor: opening,
        incomeMinor: income,
        transferInMinor: transferIn,
        expenseMinor: expense,
        transferOutMinor: transferOut,
        closingBalanceMinor: running,
        rows: options.oldestFirst ? rows : rows.reversed.toList(),
      );
      sections.add(section);

      totalOpening += opening;
      totalIncome += income;
      totalTransferIn += transferIn;
      totalExpense += expense;
      totalTransferOut += transferOut;
      totalClosing += running;
      totalRows += rows.length;
    }

    final hashPayload = [
      userId,
      formatDate(options.periodStartIst),
      formatDate(options.periodEndIst),
      sortedAccountEntries.map((e) => '${e.key}:${e.value.name}').join(','),
      totalRows.toString(),
      totalOpening.toString(),
      totalIncome.toString(),
      totalTransferIn.toString(),
      totalExpense.toString(),
      totalTransferOut.toString(),
      totalClosing.toString(),
    ].join('|');
    final statementId = sha256
        .convert(utf8.encode(hashPayload))
        .toString()
        .substring(0, 12)
        .toUpperCase();

    final doc = StatementDocumentData(
      statementId: statementId,
      userId: userId,
      holderName: clean(holderName.isEmpty ? 'Account Holder' : holderName),
      holderEmail: clean(holderEmail),
      periodStartIst: options.periodStartIst,
      periodEndIst: options.periodEndIst,
      generatedAtIst: genIst,
      isAllAccounts: isAllAccounts,
      currencyCode: currencyCode,
      sections: sections,
      openingBalanceMinor: totalOpening,
      incomeMinor: totalIncome,
      transferInMinor: totalTransferIn,
      expenseMinor: totalExpense,
      transferOutMinor: totalTransferOut,
      closingBalanceMinor: totalClosing,
      totalRowCount: totalRows,
      unsyncedCount: unsyncedCount,
      nonLatinReplacedCount: nonLatinCount,
    );

    verifyOrThrow(doc, expectedRowCount: expectedPeriodCount);
    return doc;
  }

  /// Strict self-check before rendering any PDF. If any invariant fails, throws
  /// [StatementVerificationException] so a corrupt statement is never produced.
  static void verifyOrThrow(
    StatementDocumentData doc, {
    int? expectedRowCount,
  }) {
    var sumIn = 0;
    var sumOut = 0;
    var rowCount = 0;

    for (final sec in doc.sections) {
      var secIn = 0;
      var secOut = 0;
      for (final row in sec.rows) {
        secIn += row.moneyInMinor;
        secOut += row.moneyOutMinor;
        rowCount++;
      }
      if (secIn != sec.totalMoneyInMinor) {
        throw StatementVerificationException(
          'Money In mismatch on account ${sec.accountId}',
        );
      }
      if (secOut != sec.totalMoneyOutMinor) {
        throw StatementVerificationException(
          'Money Out mismatch on account ${sec.accountId}',
        );
      }
      final expectedClosing =
          sec.openingBalanceMinor + sec.totalMoneyInMinor - sec.totalMoneyOutMinor;
      if (sec.closingBalanceMinor != expectedClosing) {
        throw StatementVerificationException(
          'Closing balance mismatch on account ${sec.accountId}',
        );
      }
      sumIn += secIn;
      sumOut += secOut;
    }

    if (sumIn != doc.totalMoneyInMinor) {
      throw StatementVerificationException('Summary Money In mismatch');
    }
    if (sumOut != doc.totalMoneyOutMinor) {
      throw StatementVerificationException('Summary Money Out mismatch');
    }
    final expectedTotalClosing =
        doc.openingBalanceMinor + doc.totalMoneyInMinor - doc.totalMoneyOutMinor;
    if (doc.closingBalanceMinor != expectedTotalClosing) {
      throw StatementVerificationException('Summary closing balance mismatch');
    }
    if (expectedRowCount != null && rowCount != expectedRowCount) {
      throw StatementVerificationException(
        'Row count mismatch (rendered=$rowCount, expected=$expectedRowCount)',
      );
    }
  }
}
