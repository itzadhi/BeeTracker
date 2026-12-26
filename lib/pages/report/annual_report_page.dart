import 'package:beecount_ui/beecount_ui.dart';
import 'annual/widgets/annual_report_sections.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/category_rollup.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../utils/month_range.dart';
import '../../data/db.dart';
import '../../services/export/share_poster_types.dart';
import '../../services/report/annual_report_pdf_generator.dart';
import '../../services/statement/statement_builder.dart';
import 'annual_report_pdf_preview_page.dart';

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
  final bool _generatingPoster = false;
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

    // Open the full-screen paged A4 PDF preview (replaces the old single-strip
    // PNG overlay that clipped text on the right and rendered as a thin strip).
    final input = AnnualReportPdfInput(
      year: data.year,
      currencyCode: data.currencyCode,
      totalDays: data.totalDays,
      totalRecords: data.totalRecords,
      expenseRecordCount: data.totalRecords,
      totalIncome: data.totalIncome,
      totalExpense: data.totalExpense,
      monthlyExpenses: {
        for (final m in data.monthlyData) m.month: m.expense,
      },
      monthlyIncomes: {
        for (final m in data.monthlyData) m.month: m.income,
      },
      topExpenseCategories: [
        for (final c in data.topExpenseCategories)
          (name: c.name, total: c.total),
      ],
      generatedAtIst: StatementBuilder.toIstWallClock(DateTime.now().toUtc()),
      largestExpense: data.largestExpense != null
          ? (
              label: data.largestExpense!.note?.trim().isNotEmpty == true
                  ? data.largestExpense!.note!.trim()
                  : (data.largestExpenseCategory?.name ?? 'Expense'),
              amount: data.largestExpense!.amount,
              date: StatementBuilder.toIstWallClock(
                  data.largestExpense!.happenedAt),
            )
          : null,
      largestIncome: data.largestIncome != null
          ? (
              label: data.largestIncome!.note?.trim().isNotEmpty == true
                  ? data.largestIncome!.note!.trim()
                  : (data.largestIncomeCategory?.name ?? 'Income'),
              amount: data.largestIncome!.amount,
              date: StatementBuilder.toIstWallClock(
                  data.largestIncome!.happenedAt),
            )
          : null,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AnnualReportPdfPreviewPage(baseInput: input),
      ),
    );
    return;
  }

}
