import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/report/annual_report_pdf_generator.dart';
import '../../theme.dart';

/// Full-screen, safe-area aware, paged Annual Report PDF preview with zoom,
/// pan, Share, Print, and a privacy-safe "Hide Income" toggle that regenerates
/// the PDF immediately without caching stale income numbers.
class AnnualReportPdfPreviewPage extends StatefulWidget {
  const AnnualReportPdfPreviewPage({super.key, required this.baseInput});

  final AnnualReportPdfInput baseInput;

  @override
  State<AnnualReportPdfPreviewPage> createState() =>
      _AnnualReportPdfPreviewPageState();
}

class _AnnualReportPdfPreviewPageState
    extends State<AnnualReportPdfPreviewPage> {
  bool _hideIncome = false;
  Uint8List? _pdfBytes;
  String? _error;

  @override
  void initState() {
    super.initState();
    _buildPdf();
  }

  Future<void> _buildPdf() async {
    setState(() {
      _pdfBytes = null;
      _error = null;
    });
    try {
      final reg = await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
      final bold = await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
      Uint8List? logo;
      try {
        logo = (await rootBundle.load('assets/brand/logo_mark.png'))
            .buffer
            .asUint8List();
      } catch (_) {}

      final input = AnnualReportPdfInput(
        year: widget.baseInput.year,
        currencyCode: widget.baseInput.currencyCode,
        totalDays: widget.baseInput.totalDays,
        totalRecords: widget.baseInput.totalRecords,
        expenseRecordCount: widget.baseInput.expenseRecordCount,
        totalIncome: widget.baseInput.totalIncome,
        totalExpense: widget.baseInput.totalExpense,
        monthlyExpenses: widget.baseInput.monthlyExpenses,
        monthlyIncomes: widget.baseInput.monthlyIncomes,
        topExpenseCategories: widget.baseInput.topExpenseCategories,
        generatedAtIst: widget.baseInput.generatedAtIst,
        hideIncome: _hideIncome,
        largestExpense: widget.baseInput.largestExpense,
        largestIncome: widget.baseInput.largestIncome,
      );

      final bytes = await AnnualReportPdfGenerator.generate(
        input: input,
        regularFontBytes: reg.buffer.asUint8List(),
        boldFontBytes: bold.buffer.asUint8List(),
        logoBytes: logo,
      );
      if (!mounted) return;
      setState(() => _pdfBytes = bytes);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not generate the annual report PDF.');
    }
  }

  void _toggleHideIncome() {
    setState(() => _hideIncome = !_hideIncome);
    _buildPdf();
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final fileName = 'WaveTracker_Annual_Report_${widget.baseInput.year}.pdf';

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        foregroundColor: t.textPrimary,
        title: Text('Annual Report ${widget.baseInput.year}'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            tooltip: _hideIncome ? 'Show Income' : 'Hide Income',
            icon: Icon(
              _hideIncome
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            onPressed: _toggleHideIncome,
          ),
          if (_pdfBytes != null)
            IconButton(
              tooltip: 'Share PDF',
              icon: const Icon(Icons.share_rounded),
              onPressed: () async {
                await SharePlus.instance.share(
                  ShareParams(
                    files: [
                      XFile.fromData(
                        _pdfBytes!,
                        mimeType: 'application/pdf',
                        name: fileName,
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
      body: SafeArea(
        child: _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, style: TextStyle(color: t.textSecondary)),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: _buildPdf,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            : _pdfBytes == null
                ? Center(child: CircularProgressIndicator(color: t.positive))
                : PdfPreview(
                    build: (_) async => _pdfBytes!,
                    pdfFileName: fileName,
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    allowPrinting: true,
                    allowSharing: true,
                  ),
      ),
    );
  }
}
