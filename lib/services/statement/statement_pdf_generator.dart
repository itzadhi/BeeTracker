import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'statement_builder.dart';
import 'statement_models.dart';

/// Generates an A4 Statement of Accounts PDF matching the reference layout:
/// right-aligned title + Account Summary box, left-aligned "To" block,
/// dark-header zebra table (`Date | Type | Details | Money In | Money Out | Balance`),
/// embedded OFL Noto Sans fonts supporting `₹`, repeating headers, and
/// verified checksum footer.
class StatementPdfGenerator {
  StatementPdfGenerator._();

  static const _darkHeader = PdfColor.fromInt(0xFF2B2B2B);
  static const _zebraLight = PdfColor.fromInt(0xFFF6F6F6);
  static const _summaryBar = PdfColor.fromInt(0xFFEDEDED);
  static const _ruleColor = PdfColor.fromInt(0xFFD2D2D2);
  static const _mutedText = PdfColor.fromInt(0xFF5A5A5A);
  static const _incomeInk = PdfColor.fromInt(0xFF146C32);
  static const _expenseInk = PdfColor.fromInt(0xFF9E142B);

  static const String appBrandName = 'Wave Tracker';

  static Future<Uint8List> generate({
    required StatementDocumentData data,
    required Uint8List regularFontBytes,
    required Uint8List boldFontBytes,
    Uint8List? logoBytes,
  }) async {
    // Re-verify invariants immediately before rendering.
    StatementBuilder.verifyOrThrow(data);

    final baseFont = pw.Font.ttf(regularFontBytes.buffer.asByteData());
    final boldFont = pw.Font.ttf(boldFontBytes.buffer.asByteData());
    final logoImage = logoBytes != null ? pw.MemoryImage(logoBytes) : null;

    final theme = pw.ThemeData.withFont(
      base: baseFont,
      bold: boldFont,
      italic: baseFont,
      boldItalic: boldFont,
    );

    final doc = pw.Document(
      title: 'Statement of Accounts (${StatementBuilder.formatDate(data.periodStartIst)} to ${StatementBuilder.formatDate(data.periodEndIst)})',
      author: appBrandName,
      subject: 'Personal Statement of Accounts - ${data.statementId}',
      creator: appBrandName,
      theme: theme,
    );

    final pageFormat = PdfPageFormat.a4.copyWith(
      marginTop: 18 * PdfPageFormat.mm,
      marginBottom: 18 * PdfPageFormat.mm,
      marginLeft: 16 * PdfPageFormat.mm,
      marginRight: 16 * PdfPageFormat.mm,
    );

    final periodLabel =
        '${StatementBuilder.formatDate(data.periodStartIst)} to ${StatementBuilder.formatDate(data.periodEndIst)}';
    final generatedLabel =
        StatementBuilder.formatDateTimeIst(data.generatedAtIst);

    pw.Widget buildFooter(pw.Context ctx) {
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Divider(color: _ruleColor, thickness: 0.7),
          pw.SizedBox(height: 4),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Statement ID: ${data.statementId}  |  Generated on $generatedLabel',
                style: const pw.TextStyle(fontSize: 7.5, color: _mutedText),
              ),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 7.5, color: _mutedText),
              ),
            ],
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'This is a computer-generated statement created from the data in your $appBrandName account on ${StatementBuilder.formatDate(data.generatedAtIst)}.',
            style: const pw.TextStyle(fontSize: 7, color: _mutedText),
          ),
        ],
      );
    }

    // Page 1 header block: brand top-right, title + period right, To left, Summary right.
    List<pw.Widget> buildOverviewBlock(
      StatementDocumentData d, {
      required String accountsLabel,
    }) {
      return [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.end,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (logoImage != null) ...[
              pw.ClipOval(
                child: pw.Image(logoImage, width: 28, height: 28),
              ),
              pw.SizedBox(width: 8),
            ],
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  appBrandName,
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  d.holderName,
                  style: const pw.TextStyle(fontSize: 8.5, color: _mutedText),
                ),
                if (d.holderEmail.isNotEmpty)
                  pw.Text(
                    d.holderEmail,
                    style: const pw.TextStyle(fontSize: 8, color: _mutedText),
                  ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 18),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'Statement of Accounts',
                style: pw.TextStyle(
                  fontSize: 20,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Container(width: 190, height: 1, color: PdfColors.black),
              pw.SizedBox(height: 4),
              pw.Text(
                periodLabel,
                style: const pw.TextStyle(fontSize: 9, color: _mutedText),
              ),
              pw.SizedBox(height: 2),
              pw.Container(width: 190, height: 0.6, color: _ruleColor),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'To',
                    style: pw.TextStyle(
                      fontSize: 9.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _mutedText,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    d.holderName,
                    style: pw.TextStyle(
                      fontSize: 10.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (d.holderEmail.isNotEmpty)
                    pw.Text(
                      d.holderEmail,
                      style: const pw.TextStyle(fontSize: 8.5, color: _mutedText),
                    ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Account(s): $accountsLabel',
                    style: const pw.TextStyle(fontSize: 8.5, color: _mutedText),
                  ),
                  if (d.isAllAccounts && d.hasTransfers) ...[
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'Internal transfers net to ${StatementBuilder.formatMinor(d.netTransferMinor)} overall.',
                      style: const pw.TextStyle(fontSize: 7.5, color: _mutedText),
                    ),
                  ],
                ],
              ),
            ),
            pw.SizedBox(width: 24),
            pw.SizedBox(
              width: 230,
              child: _buildSummaryBox(
                openingMinor: d.openingBalanceMinor,
                incomeMinor: d.incomeMinor,
                transferInMinor: d.transferInMinor,
                expenseMinor: d.expenseMinor,
                transferOutMinor: d.transferOutMinor,
                closingMinor: d.closingBalanceMinor,
                hasTransfers: d.hasTransfers,
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 20),
      ];
    }

    final coveredNames = data.sections.map((s) => s.accountName).join(', ');

    if (!data.isAllAccounts && data.sections.length == 1) {
      final sec = data.sections.first;
      doc.addPage(
        pw.MultiPage(
          pageFormat: pageFormat,
          footer: buildFooter,
          build: (_) => [
            ...buildOverviewBlock(data, accountsLabel: sec.accountName),
            _buildTransactionsTable(sec, data.periodStartIst),
          ],
        ),
      );
    } else {
      // Combined summary page first, then each account section.
      doc.addPage(
        pw.MultiPage(
          pageFormat: pageFormat,
          footer: buildFooter,
          build: (_) => [
            ...buildOverviewBlock(
              data,
              accountsLabel:
                  coveredNames.isEmpty ? 'All Accounts' : coveredNames,
            ),
            pw.Text(
              'Account Breakdown',
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            _buildAccountBreakdownTable(data.sections),
            for (final sec in data.sections) ...[
              pw.SizedBox(height: 18),
              pw.Text(
                sec.accountName,
                style:
                    pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 6),
              _buildTransactionsTable(sec, data.periodStartIst),
            ],
          ],
        ),
      );
    }

    return doc.save();
  }

  static pw.Widget _buildSummaryBox({
    required int openingMinor,
    required int incomeMinor,
    required int transferInMinor,
    required int expenseMinor,
    required int transferOutMinor,
    required int closingMinor,
    required bool hasTransfers,
  }) {
    pw.Widget line(String label, int minor, {bool bold = false}) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
            pw.Text(
              StatementBuilder.formatMinor(minor),
              style: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ],
        ),
      );
    }

    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _ruleColor, width: 0.6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            color: _summaryBar,
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: pw.Text(
              'Account Summary',
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 2),
          line('Opening Balance', openingMinor),
          if (hasTransfers) ...[
            line('Income', incomeMinor),
            line('Transfers In', transferInMinor),
            line('Expense', expenseMinor),
            line('Transfers Out', transferOutMinor),
          ] else ...[
            line('Total Money In', incomeMinor + transferInMinor),
            line('Total Money Out', expenseMinor + transferOutMinor),
          ],
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10),
            child: pw.Divider(color: PdfColors.black, thickness: 0.7),
          ),
          line('Closing Balance', closingMinor, bold: true),
          pw.SizedBox(height: 3),
        ],
      ),
    );
  }

  static pw.Widget _buildAccountBreakdownTable(
    List<StatementAccountSection> sections,
  ) {
    final headers = ['Account', 'Opening', 'Money In', 'Money Out', 'Closing'];
    final data = [
      for (final s in sections)
        [
          s.accountName,
          StatementBuilder.formatMinor(s.openingBalanceMinor),
          StatementBuilder.formatMinor(s.totalMoneyInMinor),
          StatementBuilder.formatMinor(s.totalMoneyOutMinor),
          StatementBuilder.formatMinor(s.closingBalanceMinor),
        ],
    ];
    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: data,
      headerStyle: pw.TextStyle(
        fontSize: 8.5,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(color: _darkHeader),
      cellStyle: const pw.TextStyle(fontSize: 8),
      oddRowDecoration: const pw.BoxDecoration(color: _zebraLight),
      cellAlignments: {
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerRight,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
        4: pw.Alignment.centerRight,
      },
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    );
  }

  static pw.Widget _buildTransactionsTable(
    StatementAccountSection section,
    DateTime periodStartIst,
  ) {
    const colWidths = {
      0: pw.FixedColumnWidth(62),
      1: pw.FixedColumnWidth(66),
      2: pw.FlexColumnWidth(2.6),
      3: pw.FixedColumnWidth(68),
      4: pw.FixedColumnWidth(68),
      5: pw.FixedColumnWidth(72),
    };

    pw.Widget cell(
      String text, {
      pw.Alignment align = pw.Alignment.centerLeft,
      bool bold = false,
      PdfColor? color,
      double fontSize = 7.8,
    }) {
      return pw.Container(
        alignment: align,
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        child: pw.Text(
          text,
          style: pw.TextStyle(
            fontSize: fontSize,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: color ?? PdfColors.black,
          ),
        ),
      );
    }

    final rows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: _darkHeader),
        children: [
          cell('Date', bold: true, color: PdfColors.white, fontSize: 8),
          cell('Type', bold: true, color: PdfColors.white, fontSize: 8),
          cell('Details', bold: true, color: PdfColors.white, fontSize: 8),
          cell(
            'Money In',
            align: pw.Alignment.centerRight,
            bold: true,
            color: PdfColors.white,
            fontSize: 8,
          ),
          cell(
            'Money Out',
            align: pw.Alignment.centerRight,
            bold: true,
            color: PdfColors.white,
            fontSize: 8,
          ),
          cell(
            'Balance',
            align: pw.Alignment.centerRight,
            bold: true,
            color: PdfColors.white,
            fontSize: 8,
          ),
        ],
      ),
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.white),
        children: [
          cell(StatementBuilder.formatDate(periodStartIst)),
          cell('*** Opening Balance ***'),
          cell(''),
          cell(
            StatementBuilder.formatMinor(
              section.openingBalanceMinor,
              withSymbol: false,
            ),
            align: pw.Alignment.centerRight,
          ),
          cell(''),
          cell(
            StatementBuilder.formatMinor(
              section.openingBalanceMinor,
              withSymbol: false,
            ),
            align: pw.Alignment.centerRight,
          ),
        ],
      ),
    ];

    if (section.rows.isEmpty) {
      rows.add(
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _zebraLight),
          children: [
            cell(''),
            cell(''),
            cell('No transactions in this period', color: _mutedText),
            cell(''),
            cell(''),
            cell(''),
          ],
        ),
      );
    } else {
      for (var i = 0; i < section.rows.length; i++) {
        final r = section.rows[i];
        final bg = i.isEven ? _zebraLight : PdfColors.white;
        rows.add(
          pw.TableRow(
            decoration: pw.BoxDecoration(color: bg),
            children: [
              cell(StatementBuilder.formatDate(r.dateIst)),
              cell(r.typeLabel),
              cell(r.details),
              cell(
                r.moneyInMinor > 0
                    ? StatementBuilder.formatMinor(
                        r.moneyInMinor,
                        withSymbol: false,
                      )
                    : '',
                align: pw.Alignment.centerRight,
                color: _incomeInk,
              ),
              cell(
                r.moneyOutMinor > 0
                    ? StatementBuilder.formatMinor(
                        r.moneyOutMinor,
                        withSymbol: false,
                      )
                    : '',
                align: pw.Alignment.centerRight,
                color: _expenseInk,
              ),
              cell(
                StatementBuilder.formatMinor(
                  r.runningBalanceMinor,
                  withSymbol: false,
                ),
                align: pw.Alignment.centerRight,
              ),
            ],
          ),
        );
      }
    }

    rows.add(
      pw.TableRow(
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: _ruleColor, width: 0.8)),
          color: PdfColors.white,
        ),
        children: [
          cell(''),
          cell(''),
          cell(''),
          cell(''),
          cell('Closing Balance',
              align: pw.Alignment.centerRight, bold: true, fontSize: 8.5),
          cell(
            StatementBuilder.formatMinor(section.closingBalanceMinor),
            align: pw.Alignment.centerRight,
            bold: true,
            fontSize: 8.5,
          ),
        ],
      ),
    );

    return pw.Table(
      columnWidths: colWidths,
      border: const pw.TableBorder(
        horizontalInside: pw.BorderSide(color: _ruleColor, width: 0.35),
        bottom: pw.BorderSide(color: _ruleColor, width: 0.5),
      ),
      children: rows,
    );
  }
}

/// Manages user-scoped temporary statement PDF files and 24h cleanup.
class StatementFileStore {
  StatementFileStore._();

  static Future<Directory> _userDir(String userId) async {
    final safeUser = userId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final temp = await getTemporaryDirectory();
    final dir = Directory('${temp.path}/statements/$safeUser');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<File> saveTempPdf({
    required String userId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    await purgeExpired(userId: userId);
    final dir = await _userDir(userId);
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<void> purgeExpired({required String userId}) async {
    final dir = await _userDir(userId);
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    await for (final entity in dir.list()) {
      if (entity is File) {
        final stat = await entity.stat();
        if (stat.modified.isBefore(cutoff)) {
          await entity.delete();
        }
      }
    }
  }

  static Future<void> wipeForUser(String userId) async {
    final safeUser = userId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final temp = await getTemporaryDirectory();
    final dir = Directory('${temp.path}/statements/$safeUser');
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}
