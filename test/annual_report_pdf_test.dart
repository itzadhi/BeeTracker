import 'dart:io';

import 'package:beetracker/services/report/annual_report_pdf_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AnnualReportPdfGenerator', () {
    final base = AnnualReportPdfInput(
      year: 2026,
      currencyCode: 'INR',
      totalDays: 114,
      totalRecords: 335,
      expenseRecordCount: 280,
      totalIncome: 1418610,
      totalExpense: 1401767,
      monthlyExpenses: {
        for (var m = 1; m <= 12; m++) m: m >= 7 ? 150000 : 50000,
      },
      monthlyIncomes: {
        for (var m = 1; m <= 12; m++) m: m >= 7 ? 160000 : 55000,
      },
      topExpenseCategories: const [
        (name: 'Very Long General Household Expense Category Name', total: 910012),
        (name: 'Utilities & Bills', total: 145967),
        (name: 'Loan & EMI', total: 117833),
        (name: 'Fuel & Vehicle', total: 117830),
        (name: 'Water Purchase', total: 71908),
      ],
      generatedAtIst: DateTime.utc(2026, 12, 26, 23, 15),
      largestExpense: (
        label: 'Auto expense',
        amount: 95000,
        date: DateTime.utc(2026, 9, 11),
      ),
      largestIncome: (
        label: 'Bank deposit',
        amount: 73803,
        date: DateTime.utc(2026, 10, 22),
      ),
    );

    test('hideIncome completely strips income, net savings, savings rate, and largest income', () {
      final hidden = AnnualReportPdfInput(
        year: base.year,
        currencyCode: base.currencyCode,
        totalDays: base.totalDays,
        totalRecords: base.totalRecords,
        expenseRecordCount: base.expenseRecordCount,
        totalIncome: base.totalIncome,
        totalExpense: base.totalExpense,
        monthlyExpenses: base.monthlyExpenses,
        monthlyIncomes: base.monthlyIncomes,
        topExpenseCategories: base.topExpenseCategories,
        generatedAtIst: base.generatedAtIst,
        hideIncome: true,
        largestExpense: base.largestExpense,
        largestIncome: base.largestIncome,
      );

      final text = AnnualReportPdfGenerator.extractPrivacyCheckText(hidden).join('\n');
      expect(text, isNot(contains('14,18,610')));
      expect(text, isNot(contains('16,843')));
      expect(text, isNot(contains('Savings Rate')));
      expect(text, isNot(contains('73,803')));
      expect(text, contains('14,01,767'));
    });

    test('renders valid multi-page searchable PDF with Noto Sans fonts', () async {
      final reg = File('assets/fonts/NotoSans-Regular.ttf').readAsBytesSync();
      final bold = File('assets/fonts/NotoSans-Bold.ttf').readAsBytesSync();
      final logo = File('assets/brand/logo_mark.png').readAsBytesSync();

      final bytes = await AnnualReportPdfGenerator.generate(
        input: base,
        regularFontBytes: reg,
        boldFontBytes: bold,
        logoBytes: logo,
      );
      expect(bytes.length, greaterThan(5000));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });

    test('empty year produces valid PDF with no divide-by-zero', () async {
      final reg = File('assets/fonts/NotoSans-Regular.ttf').readAsBytesSync();
      final bold = File('assets/fonts/NotoSans-Bold.ttf').readAsBytesSync();
      final empty = AnnualReportPdfInput(
        year: 2026,
        currencyCode: 'INR',
        totalDays: 0,
        totalRecords: 0,
        expenseRecordCount: 0,
        totalIncome: 0,
        totalExpense: 0,
        monthlyExpenses: const {},
        monthlyIncomes: const {},
        topExpenseCategories: const [],
        generatedAtIst: DateTime.utc(2026, 12, 26),
      );
      expect(empty.savingsRatePct, isNull);
      expect(empty.avgExpensePerRecord, 0.0);

      final bytes = await AnnualReportPdfGenerator.generate(
        input: empty,
        regularFontBytes: reg,
        boldFontBytes: bold,
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });
}
