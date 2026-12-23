import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../../../shared/widgets/bee_pulse_loader.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

class AnnualReportPage extends ConsumerStatefulWidget {
  const AnnualReportPage({super.key});

  @override
  ConsumerState<AnnualReportPage> createState() => _AnnualReportPageState();
}

class _AnnualReportPageState extends ConsumerState<AnnualReportPage> {
  final PageController _pageCtrl = PageController();
  final GlobalKey _posterKey = GlobalKey();
  int _selectedYear = DateTime.now().year;
  int _pageIndex = 0;
  bool _sharing = false;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  Future<void> _sharePoster() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final boundary =
          _posterKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;

      final dir = await getTemporaryDirectory();
      final out = File('${dir.path}/beetracker_annual_$_selectedYear.png');
      await out.writeAsBytes(bytes.buffer.asUint8List());
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(out.path)],
          text: 'BeeTracker $_selectedYear Annual Report',
        ),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final userId = ref.watch(authControllerProvider.select((s) => s.userId));
    if (userId == null) {
      return const Scaffold(body: Center(child: BeePulseLoader()));
    }

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: FutureBuilder<List<TransactionModel>>(
          future: ref
              .read(financeRepositoryProvider)
              .fetchTransactions(
                userId: userId,
                ledgerId: ref.read(selectedLedgerIdProvider),
                limit: 10000,
              ),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: BeePulseLoader(label: 'Preparing annual report...'),
              );
            }
            final all = snapshot.data ?? const [];
            final yearTxs = all
                .where((t) => t.occurredAt.year == _selectedYear)
                .toList();

            var incomePaise = 0;
            var expensePaise = 0;
            final trackedDays = <String>{};
            final byCat = <String, int>{};

            for (final tx in yearTxs) {
              if (tx.excludeFromStats) continue;
              final paise = InrFormat.toPaise(tx.amount);
              trackedDays.add(
                '${tx.occurredAt.year}-${tx.occurredAt.month}-${tx.occurredAt.day}',
              );
              if (tx.type == TxType.income) {
                incomePaise += paise;
              } else if (tx.type == TxType.expense) {
                expensePaise += paise;
                final label = tx.categoryName ?? 'Other';
                byCat[label] = (byCat[label] ?? 0) + paise;
              }
            }
            final netPaise = incomePaise - expensePaise;
            final topCats = byCat.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));

            final years = <int>{
              DateTime.now().year,
              ...all.map((t) => t.occurredAt.year),
            }.toList()..sort((a, b) => b.compareTo(a));

            return Padding(
              padding: const EdgeInsets.all(AppTokens.pagePadding),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => context.pop(),
                        style: IconButton.styleFrom(
                          backgroundColor: colors.card,
                          fixedSize: const Size(44, 44),
                        ),
                        icon: Icon(Icons.close, color: colors.textPrimary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Annual Report',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _selectedYear,
                            dropdownColor: colors.raised,
                            items: years
                                .map(
                                  (y) => DropdownMenuItem<int>(
                                    value: y,
                                    child: Text(
                                      '$y',
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (y) {
                              if (y != null) {
                                setState(() => _selectedYear = y);
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: RepaintBoundary(
                      key: _posterKey,
                      child: PageView(
                        controller: _pageCtrl,
                        onPageChanged: (i) => setState(() => _pageIndex = i),
                        children: [
                          _OverviewSlide(
                            year: _selectedYear,
                            expensePaise: expensePaise,
                            incomePaise: incomePaise,
                            netPaise: netPaise,
                            daysTracked: trackedDays.length,
                            recordsCount: yearTxs.length,
                          ),
                          _TopCategoriesSlide(
                            year: _selectedYear,
                            categories: topCats.take(5).toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(2, (idx) {
                      final active = idx == _pageIndex;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        height: 6,
                        width: active ? 22 : 6,
                        decoration: BoxDecoration(
                          color: active ? colors.settingsPurple : colors.border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _sharing ? null : _sharePoster,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.settingsPurple,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: Text(
                        _sharing ? 'Generating...' : 'Generate Share Poster',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _OverviewSlide extends StatelessWidget {
  const _OverviewSlide({
    required this.year,
    required this.expensePaise,
    required this.incomePaise,
    required this.netPaise,
    required this.daysTracked,
    required this.recordsCount,
  });

  final int year;
  final int expensePaise;
  final int incomePaise;
  final int netPaise;
  final int daysTracked;
  final int recordsCount;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '$year',
                style: TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              Icon(Icons.hexagon_outlined, color: colors.accentGreen, size: 28),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Annual Overview',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Your $year bookkeeping journey · INR',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 22),
          Text(
            'Total Expense',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            InrFormat.formatPaise(expensePaise, forceDecimals: true),
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Income',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      InrFormat.formatPaise(incomePaise, forceDecimals: true),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.accentGreen,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Net Savings',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      InrFormat.formatPaise(netPaise, forceDecimals: true),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          Divider(color: colors.divider),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Days Tracked $daysTracked days',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
              Text(
                'Total Records $recordsCount',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TopCategoriesSlide extends StatelessWidget {
  const _TopCategoriesSlide({required this.year, required this.categories});

  final int year;
  final List<MapEntry<String, int>> categories;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$year Top Categories',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          if (categories.isEmpty)
            Text(
              'No expense categories recorded in $year.',
              style: TextStyle(color: colors.textSecondary),
            )
          else
            ...categories.map(
              (c) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      InrFormat.formatPaise(c.value, forceDecimals: true),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
