import 'package:beecount_business_ui/annual_report.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'annual/widgets/annual_report_sections.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/category_rollup.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../utils/month_range.dart';
import 'annual/bindings/annual_poster_projection.dart';
import '../../data/db.dart';
import '../../services/export/share_poster_types.dart';
import '../../services/export/share_poster_service.dart';

/// Annual report data
class AnnualReportData {
  final int year;
  final String currencyCode;
  final int totalDays;
  final int totalRecords;
  final double totalIncome;
  final double totalExpense;
  final double netSavings;
  final List<CategoryTotal> topExpenseCategories;
  final List<({int month, double income, double expense})> monthlyData;
  final Transaction? largestExpense;
  final Transaction? largestIncome;
  final Transaction? firstRecord;
  final Category? largestExpenseCategory;
  final Category? largestIncomeCategory;
  final Category? firstRecordCategory;
  final int maxConsecutiveDays;

  const AnnualReportData({
    required this.year,
    this.currencyCode = 'INR',
    required this.totalDays,
    required this.totalRecords,
    required this.totalIncome,
    required this.totalExpense,
    required this.netSavings,
    required this.topExpenseCategories,
    required this.monthlyData,
    this.largestExpense,
    this.largestIncome,
    this.firstRecord,
    this.largestExpenseCategory,
    this.largestIncomeCategory,
    this.firstRecordCategory,
    this.maxConsecutiveDays = 0,
  });
}

/// Annual report data Provider
final annualReportDataProvider =
    FutureProvider.family<AnnualReportData?, int>((ref, year) async {
  final ledgerId = ref.watch(currentLedgerIdProvider);
  final repo = ref.watch(repositoryProvider);

  // Get total yearly income and expense
  final (income, expense) =
      await repo.yearlyTotals(ledgerId: ledgerId, year: year);

  if (income == 0 && expense == 0) {
    return null; // No data
  }

  // Get annual transactions (year = 12 custom periods, design D4; [start, end) half-open)
  final ledger = await repo.getLedgerById(ledgerId);
  final sd = (ledger?.monthStartDay ?? 1).clamp(1, 28);
  final yr = yearRangeFor(year, sd);
  final startDate = yr.start;
  final endDate = yr.end;
  final transactions = await repo.getTransactionsByLedgerInRange(
    ledgerId: ledgerId,
    start: startDate,
    end: endDate,
  );

  // Calculate days of bookkeeping
  final uniqueDays = <String>{};
  for (final tx in transactions) {
    uniqueDays.add(DateFormat('yyyy-MM-dd').format(tx.happenedAt));
  }
  final totalDays = uniqueDays.length;

  // Get category statistics
  final categoryTotals = await repo.totalsByTopCategory(
    ledgerId: ledgerId,
    type: 'expense',
    start: startDate,
    end: endDate,
  );

  // Calculate total expense for percentage
  final totalExpenseForPercent =
      categoryTotals.fold<double>(0, (sum, c) => sum + c.total);

  // Convert to CategoryTotal list
  final topCategories = categoryTotals.take(5).map((c) {
    return CategoryTotal(
      id: c.id,
      name: c.name,
      icon: c.icon,
      total: c.total,
      percentage:
          totalExpenseForPercent > 0 ? c.total / totalExpenseForPercent : 0,
    );
  }).toList();

  // Get monthly data
  final monthlyData = <({int month, double income, double expense})>[];
  for (int m = 1; m <= 12; m++) {
    final (monthIncome, monthExpense) = await repo.monthlyTotals(
      ledgerId: ledgerId,
      month: DateTime(year, m),
    );
    monthlyData.add((month: m, income: monthIncome, expense: monthExpense));
  }

  // Find largest expense, largest income, first record
  Transaction? largestExpense;
  Transaction? largestIncome;
  Transaction? firstRecord;

  // "Largest single" is compared by converted value (nativeAmount), otherwise under multi-currency
  // 5000 JPY (~250 CNY) might be misjudged as larger than a 300 CNY expense due to the large raw currency number.
  // Display remains the original currency amount for each.
  double conv(Transaction t) => t.nativeAmount ?? t.amount;
  for (final tx in transactions) {
    if (tx.type == 'expense') {
      if (largestExpense == null || conv(tx) > conv(largestExpense)) {
        largestExpense = tx;
      }
    } else if (tx.type == 'income') {
      if (largestIncome == null || conv(tx) > conv(largestIncome)) {
        largestIncome = tx;
      }
    }
    if (firstRecord == null || tx.happenedAt.isBefore(firstRecord.happenedAt)) {
      firstRecord = tx;
    }
  }

  // Get category info
  Category? largestExpenseCategory;
  Category? largestIncomeCategory;
  Category? firstRecordCategory;

  if (largestExpense?.categoryId != null) {
    largestExpenseCategory =
        await repo.getCategoryById(largestExpense!.categoryId!);
  }
  if (largestIncome?.categoryId != null) {
    largestIncomeCategory =
        await repo.getCategoryById(largestIncome!.categoryId!);
  }
  if (firstRecord?.categoryId != null) {
    firstRecordCategory = await repo.getCategoryById(firstRecord!.categoryId!);
  }

  // Calculate longest consecutive bookkeeping days
  final sortedDays = uniqueDays.toList()..sort();
  int maxConsecutive = 0;
  int currentConsecutive = 1;

  for (int i = 1; i < sortedDays.length; i++) {
    final prev = DateTime.parse(sortedDays[i - 1]);
    final curr = DateTime.parse(sortedDays[i]);
    if (curr.difference(prev).inDays == 1) {
      currentConsecutive++;
      if (currentConsecutive > maxConsecutive) {
        maxConsecutive = currentConsecutive;
      }
    } else {
      currentConsecutive = 1;
    }
  }
  if (sortedDays.length == 1) maxConsecutive = 1;

  return AnnualReportData(
    year: year,
    currencyCode: ledger?.currency.toUpperCase() ?? 'INR',
    totalDays: totalDays,
    totalRecords: transactions.length,
    totalIncome: income,
    totalExpense: expense,
    netSavings: income - expense,
    topExpenseCategories: topCategories,
    monthlyData: monthlyData,
    largestExpense: largestExpense,
    largestIncome: largestIncome,
    firstRecord: firstRecord,
    largestExpenseCategory: largestExpenseCategory,
    largestIncomeCategory: largestIncomeCategory,
    firstRecordCategory: firstRecordCategory,
    maxConsecutiveDays: maxConsecutive,
  );
});

/// Annual report page. Data and native export retain App binding.
class AnnualReportPage extends ConsumerStatefulWidget {
  final int? initialYear;
  const AnnualReportPage({super.key, this.initialYear});
  @override
  ConsumerState<AnnualReportPage> createState() => _AnnualReportPageState();
}

class _AnnualReportPageState extends ConsumerState<AnnualReportPage> {
  final _pageController = PageController();
  int _currentPage = 0;
  late int _selectedYear;
  bool _generatingPoster = false;
  @override
  void initState() {
    super.initState();
    _selectedYear = widget.initialYear ?? DateTime.now().year;
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final cards = BeeCardTheme.of(context);
    final dataAsync = ref.watch(annualReportDataProvider(_selectedYear));
    final currentYear = DateTime.now().year;
    final years = {...List.generate(5, (i) => currentYear - i), _selectedYear}
        .toList()
      ..sort((a, b) => b.compareTo(a));
    return Scaffold(
        backgroundColor: cards.canvas,
        body: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(8, 5, 17, 5),
              child: Row(children: [
                BeeIconButton(
                    key: const ValueKey('annual-close'),
                    label: l.commonClose,
                    onPressed: () => Navigator.maybePop(context),
                    icon: const BeeLineIcon('X', size: 22)),
                const SizedBox(width: 4),
                Expanded(
                    child: Text(l.annualReportTitle,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w600))),
                Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                        color: cards.surface,
                        borderRadius: BorderRadius.circular(13)),
                    child: DropdownButton<int>(
                        key: const ValueKey('annual-year'),
                        value: _selectedYear,
                        underline: const SizedBox.shrink(),
                        dropdownColor: cards.surface,
                        borderRadius: BorderRadius.circular(16),
                        items: [
                          for (final year in years)
                            DropdownMenuItem(
                                value: year,
                                child: Text('$year',
                                    style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600)))
                        ],
                        onChanged: (year) {
                          if (year != null) {
                            setState(() => _selectedYear = year);
                          }
                        })),
              ])),
          Expanded(
              child: dataAsync.when(
                  loading: () => Center(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(l.annualReportGenerating)
                      ])),
                  error: (e, _) => Center(
                      child: Padding(
                          padding: const EdgeInsets.all(24),
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            const BeeLineIcon('CircleAlert', size: 40),
                            const SizedBox(height: 16),
                            Text('${l.commonError}: $e',
                                textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            TextButton(
                                onPressed: () => ref.invalidate(
                                    annualReportDataProvider(_selectedYear)),
                                child: Text(l.helpCenterRetry))
                          ]))),
                  data: (data) {
                    if (data == null) {
                      return Center(
                          child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const BeeLineIcon('Inbox', size: 48),
                                    const SizedBox(height: 16),
                                    Text(l.annualReportNoData(_selectedYear),
                                        textAlign: TextAlign.center)
                                  ])));
                    }
                    return Column(children: [
                      Expanded(
                          child: PageView(
                              controller: _pageController,
                              onPageChanged: (page) =>
                                  setState(() => _currentPage = page),
                              children: annualReportSections(context, data,
                                  monthStartDay: ref
                                      .watch(currentMonthStartDayProvider)))),
                      Padding(
                          padding: const EdgeInsets.fromLTRB(17, 10, 17, 5),
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var i = 0; i < 7; i++)
                                  Semantics(
                                      label: '${i + 1} / 7',
                                      selected: i == _currentPage,
                                      child: GestureDetector(
                                          onTap: () => _pageController.animateToPage(i,
                                              duration: const Duration(
                                                  milliseconds: 200),
                                              curve: Curves.easeOut),
                                          child: Padding(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 4, vertical: 9),
                                              child: AnimatedContainer(
                                                  duration: const Duration(
                                                      milliseconds: 200),
                                                  width: i == _currentPage
                                                      ? 24
                                                      : 7,
                                                  height: 7,
                                                  decoration: BoxDecoration(
                                                      color: i == _currentPage
                                                          ? Theme.of(context)
                                                              .colorScheme
                                                              .primary
                                                          : Theme.of(context).hintColor.withValues(alpha: .2),
                                                      borderRadius: BorderRadius.circular(4))))))
                              ])),
                      Padding(
                          padding: const EdgeInsets.fromLTRB(17, 0, 17, 14),
                          child: SizedBox(
                              width: double.infinity,
                              child: BeeButton(
                                  key: const ValueKey('annual-generate-poster'),
                                  label: l.annualReportShareButton,
                                  onPressed: _generatingPoster
                                      ? null
                                      : _generatePoster,
                                  icon: const BeeLineIcon('Share', size: 18))))
                    ]);
                  })),
        ])));
  }

  Future<void> _generatePoster() async {
    if (_generatingPoster) return;
    final dataAsync = ref.read(annualReportDataProvider(_selectedYear));
    final data = dataAsync.valueOrNull;
    if (data == null) return;

    final l10n = AppLocalizations.of(context);
    final primaryColor = ref.read(primaryColorProvider);
    final monthStartDay = ref.read(currentMonthStartDayProvider);

    setState(() => _generatingPoster = true);

    // Track cancellation so a late render never pops the underlying page.
    bool loadingShown = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        return Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation(primaryColor),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.annualReportGenerating,
                  style: TextStyle(
                    fontSize: 14,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() => loadingShown = false);

    try {
      // Precache Wave Tracker logo image
      await precacheImage(const AssetImage('assets/brand/logo_mark.png'), context);

      // Create poster widget
      const Widget? communityMark = null;
      final posterKey = GlobalKey();
      final poster = RepaintBoundary(
        key: posterKey,
        child: AnnualReportPoster(
          data: data,
          primaryColor: primaryColor,
          monthStartDay: monthStartDay,
          communityMark: communityMark,
        ),
      );

      // Render to image using offscreen rendering
      final pngBytes = await _renderPosterToImage(poster, posterKey);

      if (!mounted || !loadingShown) return;
      loadingShown = false;
      Navigator.of(context, rootNavigator: true).pop(); // Close loading dialog

      // Show preview dialog
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (dialogContext) => _AnnualReportPosterPreview(
          initialImageBytes: pngBytes,
          data: data,
          primaryColor: primaryColor,
          monthStartDay: monthStartDay,
          communityMark: communityMark,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      if (loadingShown) {
        loadingShown = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
      showBeeToast(context, '${l10n.commonError}: $e', tone: BeeTone.error);
    } finally {
      if (mounted) setState(() => _generatingPoster = false);
    }
  }

  Future<Uint8List> _renderPosterToImage(Widget poster, GlobalKey key) async {
    // Use a temporary overlay to render the widget
    final overlayEntry = OverlayEntry(
      builder: (context) => Positioned(
        left: -10000, // Off-screen
        child: Material(
          color: Colors.transparent,
          child: poster,
        ),
      ),
    );

    Overlay.of(context).insert(overlayEntry);

    // Wait for the widget to be laid out and images to load
    await Future.delayed(const Duration(milliseconds: 500));

    try {
      final boundary =
          key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('Failed to find render boundary');
      }

      // Clamp raster dimensions so tall annual posters stay crisp instead of
      // exceeding GPU texture limits or getting heavily downscaled on share.
      final size = boundary.size;
      final pixelRatio = math.min(
        2.0,
        math.min(
          4096 / math.max(1.0, size.height),
          math.sqrt(12000000 / math.max(1.0, size.width * size.height)),
        ),
      );
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        return byteData!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      overlayEntry.remove();
    }
  }
}

/// Annual report poster preview dialog
class _AnnualReportPosterPreview extends StatefulWidget {
  final Uint8List initialImageBytes;
  final AnnualReportData data;
  final Color primaryColor;
  final int monthStartDay;
  final Widget? communityMark;

  const _AnnualReportPosterPreview({
    required this.initialImageBytes,
    required this.data,
    required this.primaryColor,
    required this.monthStartDay,
    this.communityMark,
  });

  @override
  State<_AnnualReportPosterPreview> createState() =>
      _AnnualReportPosterPreviewState();
}

class _AnnualReportPosterPreviewState
    extends State<_AnnualReportPosterPreview> {
  late Uint8List _imageBytes;
  bool _hideIncome = false;
  bool _isGenerating = false;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _imageBytes = widget.initialImageBytes;
  }

  Future<void> _toggleHideIncome() async {
    if (_isGenerating || _isExporting) return;
    final previousHideIncome = _hideIncome;
    setState(() {
      _hideIncome = !_hideIncome;
      _isGenerating = true;
    });

    try {
      // Regenerate poster
      final posterKey = GlobalKey();
      final poster = RepaintBoundary(
        key: posterKey,
        child: AnnualReportPoster(
          data: widget.data,
          primaryColor: widget.primaryColor,
          hideIncome: _hideIncome,
          monthStartDay: widget.monthStartDay,
          communityMark: widget.communityMark,
        ),
      );

      final pngBytes = await _renderPosterToImage(poster, posterKey);

      if (mounted) {
        setState(() {
          _imageBytes = pngBytes;
          _isGenerating = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isGenerating = false;
          _hideIncome = previousHideIncome;
        });
        showBeeToast(context, AppLocalizations.of(context).commonError,
            tone: BeeTone.error);
      }
    }
  }

  Future<Uint8List> _renderPosterToImage(Widget poster, GlobalKey key) async {
    final overlayEntry = OverlayEntry(
      builder: (context) => Positioned(
        left: -10000,
        child: Material(
          color: Colors.transparent,
          child: poster,
        ),
      ),
    );

    Overlay.of(context).insert(overlayEntry);

    await Future.delayed(const Duration(milliseconds: 500));

    try {
      final boundary =
          key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('Failed to find render boundary');
      }

      // Clamp raster dimensions so tall annual posters stay crisp instead of
      // exceeding GPU texture limits or getting heavily downscaled on share.
      final size = boundary.size;
      final pixelRatio = math.min(
        2.0,
        math.min(
          4096 / math.max(1.0, size.height),
          math.sqrt(12000000 / math.max(1.0, size.width * size.height)),
        ),
      );
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        return byteData!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      overlayEntry.remove();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return BeeAnnualPosterPreview(
        title: l.annualReportTitle,
        closeLabel: l.commonClose,
        privacyLabel:
            _hideIncome ? l.sharePosterShowIncome : l.sharePosterHideIncome,
        saveLabel: l.sharePosterSave,
        shareLabel: l.sharePosterShare,
        preview: Image.memory(_imageBytes, fit: BoxFit.contain),
        busy: _isGenerating || _isExporting,
        hideIncome: _hideIncome,
        onPrivacy: _toggleHideIncome,
        onSave: () => _savePoster(context),
        onShare: () => _sharePoster(context),
        onClose: () => Navigator.pop(context));
  }

  Future<void> _savePoster(BuildContext context) async {
    if (_isGenerating || _isExporting) return;
    setState(() => _isExporting = true);
    final l = AppLocalizations.of(context);
    try {
      final result = await SharePosterService.savePosterToGallery(_imageBytes);
      if (!context.mounted) return;
      switch (result) {
        case SavePosterResult.success:
          showBeeToast(context, l.annualReportSaveSuccess,
              tone: BeeTone.success);
          Navigator.pop(context);
          break;
        case SavePosterResult.accessDenied:
          showBeeToast(context, l.sharePosterPermissionDenied,
              tone: BeeTone.warning);
          break;
        case SavePosterResult.failed:
          showBeeToast(context, l.sharePosterSaveFailed, tone: BeeTone.error);
          break;
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _sharePoster(BuildContext context) async {
    if (_isGenerating || _isExporting) return;
    setState(() => _isExporting = true);
    try {
      await SharePosterService.sharePoster(_imageBytes);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }
}
