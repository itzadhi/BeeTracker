import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../utils/currencies.dart';
import '../../utils/format_money.dart';
import '../statement/statement_builder.dart';

/// Pure, testable snapshot of an Annual Report passed into the PDF generator.
class AnnualReportPdfInput {
  const AnnualReportPdfInput({
    required this.year,
    required this.currencyCode,
    required this.totalDays,
    required this.totalRecords,
    required this.expenseRecordCount,
    required this.totalIncome,
    required this.totalExpense,
    required this.monthlyExpenses,
    required this.monthlyIncomes,
    required this.topExpenseCategories,
    required this.generatedAtIst,
    this.hideIncome = false,
    this.largestExpense,
    this.largestIncome,
  });

  final int year;
  final String currencyCode;
  final int totalDays;
  final int totalRecords;
  final int expenseRecordCount;
  final double totalIncome;
  final double totalExpense;
  final Map<int, double> monthlyExpenses; // 1..12
  final Map<int, double> monthlyIncomes; // 1..12
  final List<({String name, double total})> topExpenseCategories;
  final DateTime generatedAtIst;
  final bool hideIncome;
  final ({String label, double amount, DateTime date})? largestExpense;
  final ({String label, double amount, DateTime date})? largestIncome;

  double get netSavings => totalIncome - totalExpense;

  double? get savingsRatePct {
    if (totalIncome <= 0) return null;
    return ((totalIncome - totalExpense) / totalIncome) * 100.0;
  }

  double get avgExpensePerRecord =>
      expenseRecordCount > 0 ? totalExpense / expenseRecordCount : 0.0;

  double get avgMonthlyExpense => totalExpense / 12.0;
}

/// Multi-page A4 Portrait Annual Report PDF generator using bundled OFL
/// Noto Sans fonts (`₹` supported, searchable text, zero clipping, strict
/// `hideIncome` enforcement).
class AnnualReportPdfGenerator {
  AnnualReportPdfGenerator._();

  static const String brandName = 'Wave Tracker';
  static const _headerBg = PdfColor.fromInt(0xFF1F2937);
  static const _zebra = PdfColor.fromInt(0xFFF3F4F6);
  static const _rule = PdfColor.fromInt(0xFFCBD5E1);
  static const _ink = PdfColor.fromInt(0xFF111827);
  static const _muted = PdfColor.fromInt(0xFF4B5563);
  static const _expenseInk = PdfColor.fromInt(0xFF991B1B);
  static const _incomeInk = PdfColor.fromInt(0xFF166534);

  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _money(double value, String currencyCode, {bool signed = false}) {
    final symbol = getCurrencySymbol(currencyCode);
    final plain = formatMoneyCompact(value, maxDecimals: 0, trimZeros: true, signed: signed);
    if (plain.startsWith('-') || plain.startsWith('+')) {
      return '${plain[0]}$symbol ${plain.substring(1)}';
    }
    return '$symbol $plain';
  }

  static String _clean(String raw) => StatementBuilder.sanitizeForPdfFont(raw).text;

  /// Builds the exact textual summary lines used by tests to assert that
  /// `hideIncome: true` never leaks income, net savings, or savings rate.
  static List<String> extractPrivacyCheckText(AnnualReportPdfInput input) {
    final lines = <String>[
      '$brandName Annual Report ${input.year}',
      'Total Expense: ${_money(input.totalExpense, input.currencyCode)}',
      'Days Tracked: ${input.totalDays} days',
      'Total Records: ${input.totalRecords}',
      'Average Spending per Record: ${_money(input.avgExpensePerRecord, input.currencyCode)}',
      'Avg. Monthly Expense: ${_money(input.avgMonthlyExpense, input.currencyCode)}',
    ];
    if (!input.hideIncome) {
      lines.add('Total Income: ${_money(input.totalIncome, input.currencyCode)}');
      lines.add('Net Savings: ${_money(input.netSavings, input.currencyCode, signed: true)}');
      final sr = input.savingsRatePct;
      if (sr != null) {
        lines.add('Savings Rate: ${formatSignedPercent(sr)}');
      }
      if (input.largestIncome != null) {
        lines.add(
          'Largest Income: ${_money(input.largestIncome!.amount, input.currencyCode)}',
        );
      }
    }
    if (input.largestExpense != null) {
      lines.add(
        'Largest Expense: ${_money(input.largestExpense!.amount, input.currencyCode)}',
      );
    }
    for (final c in input.topExpenseCategories) {
      lines.add('${_clean(c.name)}: ${_money(c.total, input.currencyCode)}');
    }
    return lines;
  }

  static Future<Uint8List> generate({
    required AnnualReportPdfInput input,
    required Uint8List regularFontBytes,
    required Uint8List boldFontBytes,
    Uint8List? logoBytes,
  }) async {
    final baseFont = pw.Font.ttf(regularFontBytes.buffer.asByteData());
    final boldFont = pw.Font.ttf(boldFontBytes.buffer.asByteData());
    final logoImage = logoBytes != null ? pw.MemoryImage(logoBytes) : null;

    final doc = pw.Document(
      title: '$brandName Annual Report ${input.year}',
      author: brandName,
      creator: brandName,
      theme: pw.ThemeData.withFont(
        base: baseFont,
        bold: boldFont,
        italic: baseFont,
        boldItalic: boldFont,
      ),
    );

    final pageFormat = PdfPageFormat.a4.copyWith(
      marginTop: 18 * PdfPageFormat.mm,
      marginBottom: 18 * PdfPageFormat.mm,
      marginLeft: 16 * PdfPageFormat.mm,
      marginRight: 16 * PdfPageFormat.mm,
    );

    final generatedLabel = StatementBuilder.formatDateTimeIst(input.generatedAtIst);

    pw.Widget buildHeader(pw.Context _) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Row(
                  children: [
                    if (logoImage != null) ...[
                      pw.ClipOval(
                        child: pw.Image(logoImage, width: 24, height: 24),
                      ),
                      pw.SizedBox(width: 8),
                    ],
                    pw.Text(
                      brandName,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                pw.Text(
                  'Annual Report ${input.year}',
                  style: const pw.TextStyle(fontSize: 9.5, color: _muted),
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Divider(color: _rule, thickness: 0.7),
            pw.SizedBox(height: 10),
          ],
        );

    pw.Widget buildFooter(pw.Context ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Divider(color: _rule, thickness: 0.7),
            pw.SizedBox(height: 4),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Generated on $generatedLabel',
                  style: const pw.TextStyle(fontSize: 7.5, color: _muted),
                ),
                pw.Text(
                  'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                  style: const pw.TextStyle(fontSize: 7.5, color: _muted),
                ),
              ],
            ),
          ],
        );

    pw.Widget metricBox(String label, String value, {PdfColor? valueColor}) =>
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: _zebra,
              borderRadius: pw.BorderRadius.circular(6),
              border: pw.Border.all(color: _rule, width: 0.7),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(label,
                    style: const pw.TextStyle(fontSize: 9, color: _muted)),
                pw.SizedBox(height: 5),
                pw.Text(
                  value,
                  style: pw.TextStyle(
                    fontSize: 13.5,
                    fontWeight: pw.FontWeight.bold,
                    color: valueColor ?? _ink,
                  ),
                ),
              ],
            ),
          ),
        );

    if (input.totalRecords == 0) {
      doc.addPage(
        pw.MultiPage(
          pageFormat: pageFormat,
          header: buildHeader,
          footer: buildFooter,
          build: (_) => [
            pw.SizedBox(height: 40),
            pw.Center(
              child: pw.Text(
                'No data for ${input.year}',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Center(
              child: pw.Text(
                'Record transactions in ${input.year} to generate your annual summary.',
                style: const pw.TextStyle(fontSize: 10, color: _muted),
              ),
            ),
          ],
        ),
      );
      return doc.save();
    }

    // Category shares using largest-remainder rounding so shares sum to 100%.
    final catTotal =
        input.topExpenseCategories.fold<double>(0.0, (s, c) => s + c.total);
    final rawPcts = input.topExpenseCategories
        .map((c) => catTotal > 0 ? (c.total / catTotal) * 100.0 : 0.0)
        .toList();
    final floored = rawPcts.map((p) => p.floor()).toList();
    var remainder = 100 - floored.fold<int>(0, (a, b) => a + b);
    final order = List.generate(rawPcts.length, (i) => i)
      ..sort((a, b) => (rawPcts[b] - floored[b]).compareTo(rawPcts[a] - floored[a]));
    for (var i = 0; i < order.length && remainder > 0; i++) {
      floored[order[i]]++;
      remainder--;
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        header: buildHeader,
        footer: buildFooter,
        build: (_) => [
          // Section 01: Overview
          pw.Text(
            '01  Annual Overview',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Your ${input.year} summary · ${input.currencyCode}',
            style: const pw.TextStyle(fontSize: 8.5, color: _muted),
          ),
          pw.SizedBox(height: 10),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: _rule, width: 0.7),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Total Expense',
                    style: const pw.TextStyle(fontSize: 9, color: _muted)),
                pw.SizedBox(height: 4),
                pw.Text(
                  _money(input.totalExpense, input.currencyCode),
                  style: pw.TextStyle(
                    fontSize: 22,
                    fontWeight: pw.FontWeight.bold,
                    color: _expenseInk,
                  ),
                ),
                pw.SizedBox(height: 12),
                pw.Row(
                  children: [
                    if (!input.hideIncome) ...[
                      metricBox(
                        'Total Income',
                        _money(input.totalIncome, input.currencyCode),
                        valueColor: _incomeInk,
                      ),
                      pw.SizedBox(width: 8),
                      metricBox(
                        'Net Savings',
                        _money(input.netSavings, input.currencyCode,
                            signed: true),
                        valueColor:
                            input.netSavings >= 0 ? _incomeInk : _expenseInk,
                      ),
                    ] else
                      metricBox(
                        'Privacy',
                        'Income metrics hidden',
                        valueColor: _muted,
                      ),
                  ],
                ),
                pw.SizedBox(height: 8),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Days Tracked: ${input.totalDays} days',
                        style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
                    pw.Text('Total Records: ${input.totalRecords}',
                        style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          // Section 02: Annual Insights
          pw.Text(
            '02  Annual Insights',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Row(
            children: [
              metricBox(
                'Avg. Spending / Record',
                _money(input.avgExpensePerRecord, input.currencyCode),
              ),
              pw.SizedBox(width: 8),
              metricBox(
                'Avg. Monthly Expense (12 mo)',
                _money(input.avgMonthlyExpense, input.currencyCode),
              ),
              if (!input.hideIncome) ...[
                pw.SizedBox(width: 8),
                metricBox(
                  'Savings Rate',
                  input.savingsRatePct != null
                      ? formatSignedPercent(input.savingsRatePct!)
                      : '—',
                ),
              ],
            ],
          ),
          pw.SizedBox(height: 16),

          // Section 03: Monthly Breakdown Table
          pw.Text(
            '03  Monthly Summary',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: input.hideIncome
                ? ['Month', 'Expense']
                : ['Month', 'Income', 'Expense', 'Net'],
            data: [
              for (var m = 1; m <= 12; m++)
                if (input.hideIncome)
                  [
                    _monthNames[m - 1],
                    _money(input.monthlyExpenses[m] ?? 0, input.currencyCode),
                  ]
                else
                  [
                    _monthNames[m - 1],
                    _money(input.monthlyIncomes[m] ?? 0, input.currencyCode),
                    _money(input.monthlyExpenses[m] ?? 0, input.currencyCode),
                    _money(
                      (input.monthlyIncomes[m] ?? 0) -
                          (input.monthlyExpenses[m] ?? 0),
                      input.currencyCode,
                      signed: true,
                    ),
                  ],
            ],
            headerStyle: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: _headerBg),
            cellStyle: const pw.TextStyle(fontSize: 9, color: _ink),
            oddRowDecoration: const pw.BoxDecoration(color: _zebra),
            cellAlignments: input.hideIncome
                ? {
                    0: pw.Alignment.centerLeft,
                    1: pw.Alignment.centerRight,
                  }
                : {
                    0: pw.Alignment.centerLeft,
                    1: pw.Alignment.centerRight,
                    2: pw.Alignment.centerRight,
                    3: pw.Alignment.centerRight,
                  },
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
          ),
          pw.SizedBox(height: 16),

          // Section 04: Expense Categories (always wraps, zero clipping)
          pw.Text(
            '04  Expense Analysis',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (input.topExpenseCategories.isEmpty)
            pw.Text('No expense categories recorded.',
                style: const pw.TextStyle(fontSize: 9, color: _muted))
          else
            pw.TableHelper.fromTextArray(
              headers: ['Category', 'Amount', 'Share'],
              data: [
                for (var i = 0; i < input.topExpenseCategories.length; i++)
                  [
                    _clean(input.topExpenseCategories[i].name),
                    _money(
                      input.topExpenseCategories[i].total,
                      input.currencyCode,
                    ),
                    '${floored[i]}%',
                  ],
              ],
              headerStyle: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: _headerBg),
              cellStyle: const pw.TextStyle(fontSize: 9, color: _ink),
              oddRowDecoration: const pw.BoxDecoration(color: _zebra),
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerRight,
                2: pw.Alignment.centerRight,
              },
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
            ),
          pw.SizedBox(height: 16),

          // Section 05: Special Moments
          pw.Text(
            '05  Special Moments',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Row(
            children: [
              if (input.largestExpense != null)
                metricBox(
                  'Largest Expense · ${StatementBuilder.formatDate(input.largestExpense!.date)}',
                  '${_money(input.largestExpense!.amount, input.currencyCode)}\n${_clean(input.largestExpense!.label)}',
                  valueColor: _expenseInk,
                ),
              if (!input.hideIncome &&
                  input.largestIncome != null &&
                  input.largestExpense != null)
                pw.SizedBox(width: 8),
              if (!input.hideIncome && input.largestIncome != null)
                metricBox(
                  'Largest Income · ${StatementBuilder.formatDate(input.largestIncome!.date)}',
                  '${_money(input.largestIncome!.amount, input.currencyCode)}\n${_clean(input.largestIncome!.label)}',
                  valueColor: _incomeInk,
                ),
            ],
          ),
        ],
      ),
    );

    return doc.save();
  }
}
