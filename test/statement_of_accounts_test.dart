import 'dart:io';

import 'package:beetracker/services/statement/statement_builder.dart';
import 'package:beetracker/services/statement/statement_models.dart';
import 'package:beetracker/services/statement/statement_pdf_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StatementBuilder math & invariants', () {
    test('reproduces exact example running balance sequence', () {
      // Example rows in minor units: +90, +400, +180, -179, -202, -30, -600, +13300, -1010
      final txs = <StatementTxInput>[
        _tx(1, StatementRowKind.income, 9000, DateTime.utc(2019, 5, 17)),
        _tx(2, StatementRowKind.income, 40000, DateTime.utc(2019, 5, 20, 1)),
        _tx(3, StatementRowKind.income, 18000, DateTime.utc(2019, 5, 20, 2)),
        _tx(4, StatementRowKind.expense, 17900, DateTime.utc(2019, 5, 20, 3)),
        _tx(5, StatementRowKind.expense, 20200, DateTime.utc(2019, 5, 21, 1)),
        _tx(6, StatementRowKind.expense, 3000, DateTime.utc(2019, 5, 21, 2)),
        _tx(7, StatementRowKind.expense, 60000, DateTime.utc(2019, 5, 21, 3)),
        _tx(8, StatementRowKind.income, 1330000, DateTime.utc(2019, 5, 23, 1)),
        _tx(9, StatementRowKind.expense, 101000, DateTime.utc(2019, 5, 23, 2)),
      ];

      final doc = StatementBuilder.build(
        userId: 'test-user',
        holderName: 'Test Holder',
        holderEmail: 'test@example.com',
        currencyCode: 'INR',
        isAllAccounts: false,
        accounts: const {1: (name: 'Main Bank', initialBalanceMinor: 0)},
        allTransactions: txs,
        options: StatementOptions(
          periodStartIst: DateTime.utc(2019, 4, 1),
          periodEndIst: DateTime.utc(2019, 5, 31),
        ),
      );

      final balances = doc.sections.first.rows
          .map((r) => r.runningBalanceMinor ~/ 100)
          .toList();
      expect(balances, [90, 490, 670, 491, 289, 259, -341, 12959, 11949]);
      expect(doc.openingBalanceMinor, 0);
      expect(doc.totalMoneyInMinor, 1397000);
      expect(doc.totalMoneyOutMinor, 202100);
      expect(doc.closingBalanceMinor, 1194900);
      expect(doc.totalRowCount, 9);
    });

    test('Indian formatting never shows sign on zero or negative zero', () {
      expect(StatementBuilder.formatMinor(0), '₹ 0.00');
      expect(StatementBuilder.formatMinor(0, withSymbol: false), '0.00');
      expect(StatementBuilder.formatMinor(-34100, withSymbol: false), '-341.00');
      expect(StatementBuilder.formatMinor(12345600), '₹ 1,23,456.00');
      expect(StatementBuilder.formatMinor(1), '₹ 0.01');
      expect(StatementBuilder.formatMinor(99999999999), '₹ 99,99,99,999.99');
    });

    test('transfers net to exactly zero on All Accounts statement', () {
      final txs = <StatementTxInput>[
        _tx(1, StatementRowKind.income, 500000, DateTime.utc(2026, 4, 5),
            accountId: 1, accountName: 'Bank'),
        _tx(2, StatementRowKind.transferOut, 150000, DateTime.utc(2026, 4, 6),
            accountId: 1, accountName: 'Bank'),
        _tx(2, StatementRowKind.transferIn, 150000, DateTime.utc(2026, 4, 6),
            accountId: 2, accountName: 'Cash'),
      ];

      final doc = StatementBuilder.build(
        userId: 'u1',
        holderName: 'Holder',
        holderEmail: 'h@example.com',
        currencyCode: 'INR',
        isAllAccounts: true,
        accounts: const {
          1: (name: 'Bank', initialBalanceMinor: 0),
          2: (name: 'Cash', initialBalanceMinor: 0),
        },
        allTransactions: txs,
        options: StatementOptions(
          periodStartIst: DateTime.utc(2026, 4, 1),
          periodEndIst: DateTime.utc(2026, 4, 30),
        ),
      );

      expect(doc.netTransferMinor, 0);
      expect(doc.incomeMinor, 500000);
      expect(doc.closingBalanceMinor, 500000);
    });

    test('empty period keeps closing equal to opening', () {
      final doc = StatementBuilder.build(
        userId: 'u1',
        holderName: 'Holder',
        holderEmail: '',
        currencyCode: 'INR',
        isAllAccounts: false,
        accounts: const {1: (name: 'Bank', initialBalanceMinor: 250000)},
        allTransactions: const [],
        options: StatementOptions(
          periodStartIst: DateTime.utc(2026, 2, 1),
          periodEndIst: DateTime.utc(2026, 2, 28),
        ),
      );

      expect(doc.totalRowCount, 0);
      expect(doc.openingBalanceMinor, 250000);
      expect(doc.closingBalanceMinor, 250000);
    });

    test('corrupted summary is rejected by verifyOrThrow', () {
      final doc = StatementBuilder.build(
        userId: 'u1',
        holderName: 'Holder',
        holderEmail: '',
        currencyCode: 'INR',
        isAllAccounts: false,
        accounts: const {1: (name: 'Bank', initialBalanceMinor: 0)},
        allTransactions: [
          _tx(1, StatementRowKind.income, 10000, DateTime.utc(2026, 4, 10)),
        ],
        options: StatementOptions(
          periodStartIst: DateTime.utc(2026, 4, 1),
          periodEndIst: DateTime.utc(2026, 4, 30),
        ),
      );

      final corrupted = StatementDocumentData(
        statementId: doc.statementId,
        userId: doc.userId,
        holderName: doc.holderName,
        holderEmail: doc.holderEmail,
        periodStartIst: doc.periodStartIst,
        periodEndIst: doc.periodEndIst,
        generatedAtIst: doc.generatedAtIst,
        isAllAccounts: doc.isAllAccounts,
        currencyCode: doc.currencyCode,
        sections: doc.sections,
        openingBalanceMinor: doc.openingBalanceMinor,
        incomeMinor: doc.incomeMinor + 100, // corrupted!
        transferInMinor: doc.transferInMinor,
        expenseMinor: doc.expenseMinor,
        transferOutMinor: doc.transferOutMinor,
        closingBalanceMinor: doc.closingBalanceMinor,
        totalRowCount: doc.totalRowCount,
      );

      expect(
        () => StatementBuilder.verifyOrThrow(corrupted),
        throwsA(isA<StatementVerificationException>()),
      );
    });

    test('handles financial year preset and non-Latin merchant names', () {
      final fy = StatementBuilder.resolvePreset(
        StatementPeriodPreset.thisFinancialYear,
        nowUtc: DateTime.utc(2026, 5, 10),
      );
      expect(fy.startIst, DateTime.utc(2026, 4, 1));
      expect(fy.endIst, DateTime.utc(2027, 3, 31));

      final sanitized = StatementBuilder.sanitizeForPdfFont('காபி Shop');
      expect(sanitized.replaced, greaterThan(0));
      expect(sanitized.text, contains('Shop'));
      expect(sanitized.text, contains('[non-Latin text omitted]'));
    });

    test('10,000 rows balance accurately and fast', () {
      final base = DateTime.utc(2026, 4, 1, 6);
      final txs = List.generate(
        10000,
        (i) => _tx(
          i + 1,
          i.isEven ? StatementRowKind.income : StatementRowKind.expense,
          1000,
          base.add(Duration(minutes: i)),
        ),
      );
      final sw = Stopwatch()..start();
      final doc = StatementBuilder.build(
        userId: 'bench',
        holderName: 'Bench',
        holderEmail: 'b@example.com',
        currencyCode: 'INR',
        isAllAccounts: false,
        accounts: const {1: (name: 'Bank', initialBalanceMinor: 0)},
        allTransactions: txs,
        options: StatementOptions(
          periodStartIst: DateTime.utc(2026, 4, 1),
          periodEndIst: DateTime.utc(2026, 4, 30),
        ),
      );
      sw.stop();
      expect(doc.totalRowCount, 10000);
      expect(doc.closingBalanceMinor, 0);
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('renders valid searchable PDF with embedded Noto Sans fonts',
        () async {
      final regBytes = File('assets/fonts/NotoSans-Regular.ttf').readAsBytesSync();
      final boldBytes = File('assets/fonts/NotoSans-Bold.ttf').readAsBytesSync();
      final logoBytes = File('assets/brand/logo_mark.png').readAsBytesSync();

      final doc = StatementBuilder.build(
        userId: 'pdf-test',
        holderName: 'Test Holder',
        holderEmail: 'holder@example.com',
        currencyCode: 'INR',
        isAllAccounts: false,
        accounts: const {1: (name: 'Main Bank', initialBalanceMinor: 0)},
        allTransactions: [
          _tx(1, StatementRowKind.income, 9000, DateTime.utc(2019, 5, 17)),
          _tx(2, StatementRowKind.income, 40000, DateTime.utc(2019, 5, 20)),
          _tx(3, StatementRowKind.expense, 60000, DateTime.utc(2019, 5, 21)),
        ],
        options: StatementOptions(
          periodStartIst: DateTime.utc(2019, 4, 1),
          periodEndIst: DateTime.utc(2019, 5, 31),
        ),
      );

      final pdfBytes = await StatementPdfGenerator.generate(
        data: doc,
        regularFontBytes: regBytes,
        boldFontBytes: boldBytes,
        logoBytes: logoBytes,
      );
      expect(pdfBytes.length, greaterThan(5000));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });
}

StatementTxInput _tx(
  int id,
  StatementRowKind kind,
  int amountMinor,
  DateTime occurredAtUtc, {
  int accountId = 1,
  String accountName = 'Main Bank',
}) {
  return StatementTxInput(
    id: id,
    accountId: accountId,
    accountName: accountName,
    kind: kind,
    amountMinor: amountMinor,
    occurredAtUtc: occurredAtUtc,
    createdAtUtc: occurredAtUtc,
    categoryName: kind == StatementRowKind.income ? 'Salary' : 'Food',
    note: 'Sample tx #$id',
  );
}
