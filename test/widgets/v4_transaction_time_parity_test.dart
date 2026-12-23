import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beetracker/data/db.dart';
import 'package:beetracker/l10n/app_localizations.dart';
import 'package:beetracker/models/home_transaction_preview.dart';
import 'package:beetracker/providers/theme_providers.dart';
import 'package:beetracker/pages/shared/transactions/transaction_list_item.dart';

typedef _TimeParityFixture = ({
  String id,
  TransactionDisplayItem? item,
  String title,
  String? accountName,
  bool showTime,
  bool showFullDate,
});

_TimeParityFixture _timeFixture({
  required int index,
  required String id,
  required String title,
  DateTime? happenedAt,
  bool showTime = false,
  bool showFullDate = false,
  String? accountName,
  String type = 'expense',
  double amount = 32,
  bool excludeFromStats = false,
  bool excludeFromBudget = false,
  String? currencyCode,
}) {
  final TransactionDisplayItem? item = happenedAt == null
      ? null
      : (
          t: Transaction(
            id: index,
            ledgerId: 1,
            type: type,
            amount: amount,
            happenedAt: happenedAt,
            note: title,
            excludeFromStats: excludeFromStats,
            excludeFromBudget: excludeFromBudget,
            currencyCode: currencyCode,
          ),
          category: null,
          account: null,
          toAccount: null,
          tags: const <Tag>[],
          attachmentCount: 0,
          accountName: accountName,
          toAccountName: null,
        );
  return (
    id: id,
    item: item,
    title: title,
    accountName: accountName,
    showTime: showTime,
    showFullDate: showFullDate,
  );
}

List<_TimeParityFixture> _buildTimeParityFixtures() => [
      _timeFixture(
        index: 1,
        id: 'time-only',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
      ),
      _timeFixture(
        index: 2,
        id: 'time-minute',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 0),
        showTime: true,
      ),
      _timeFixture(
        index: 3,
        id: 'time-seconds-only',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 0, 0, 7),
        showTime: true,
      ),
      _timeFixture(
        index: 4,
        id: 'time-account',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        accountName: '微信',
      ),
      _timeFixture(
        index: 5,
        id: 'time-all-secondary',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        accountName: '日常消费银行卡（尾号 1234）',
        excludeFromStats: true,
        excludeFromBudget: true,
      ),
      _timeFixture(
        index: 6,
        id: 'time-transfer',
        title: 'Account Transfer',
        type: 'transfer',
        amount: 1000,
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        accountName: '银行卡 → 微信',
      ),
      _timeFixture(
        index: 7,
        id: 'time-foreign',
        title: 'Coffee',
        amount: 12,
        currencyCode: 'USD',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        accountName: '美元现金',
      ),
      _timeFixture(
        index: 8,
        id: 'full-date-midnight',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 0, 0, 0),
        showTime: false,
        showFullDate: true,
      ),
      _timeFixture(
        index: 9,
        id: 'time-missing-date',
        title: 'Lunch',
        happenedAt: null,
        showTime: true,
        accountName: '现金',
      ),
      _timeFixture(
        index: 10,
        id: 'time-ledger',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
      ),
      _timeFixture(
        index: 11,
        id: 'time-batch',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: false,
        showFullDate: true,
      ),
      _timeFixture(
        index: 12,
        id: 'time-hidden',
        title: 'Lunch',
        amount: 12,
        currencyCode: 'USD',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        accountName: '美元现金',
      ),
      _timeFixture(
        index: 13,
        id: 'time-readonly',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        accountName: '共享账户',
      ),
      _timeFixture(
        index: 14,
        id: 'full-date-long-account',
        title: 'Lunch',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        showFullDate: true,
        accountName: '用于家庭日常消费的人民币银行卡',
      ),
      _timeFixture(
        index: 15,
        id: 'category-note',
        title: '午餐',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        showFullDate: false,
        accountName: '微信',
      ),
      _timeFixture(
        index: 16,
        id: 'note-first',
        title: '午间食堂',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: true,
        showFullDate: false,
        accountName: '微信',
      ),
      _timeFixture(
        index: 17,
        id: 'full-date',
        title: '午餐',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: false,
        showFullDate: true,
      ),
      _timeFixture(
        index: 18,
        id: 'midnight',
        title: '早餐',
        happenedAt: DateTime(2026, 10, 20, 0, 0, 0),
        showTime: true,
        showFullDate: false,
        accountName: '现金',
      ),
      _timeFixture(
        index: 19,
        id: 'time-off',
        title: '饮品',
        happenedAt: DateTime(2026, 10, 20, 12, 34, 56),
        showTime: false,
        showFullDate: false,
        accountName: '微信',
      ),
      _timeFixture(
        index: 20,
        id: 'account-hidden',
        title: '历史消费',
        happenedAt: DateTime(2026, 10, 1, 9, 30, 0),
        showTime: true,
        showFullDate: true,
        accountName: '已隐藏银行卡',
      ),
    ];

void main() {
  final cases = _buildTimeParityFixtures();

  testWidgets('迁移后交易行保留冻结的原版时间输出', (tester) async {
    final expected = (jsonDecode(
            File('test/fixtures/v4-legacy-time-output.json').readAsStringSync())
        as Map)['expected'] as Map;
    final pattern = RegExp(r'\d{4}-\d{2}-\d{2} \d{2}:\d{2}|\d{2}:\d{2}:\d{2}');
    for (final s in cases) {
      final t = s.item?.t;
      final at = t?.happenedAt;
      final title = t?.note ?? s.title;
      final accountName = s.item?.accountName ?? s.accountName;
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(s.id),
        overrides: [
          showTransactionTimeProvider.overrideWith((ref) => s.showTime)
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
              body: Column(children: [
            TransactionListItem(
                icon: Icons.restaurant,
                title: title,
                amount: t?.amount ?? 32,
                currencyCode: t?.currencyCode,
                baseCurrencyCode: 'CNY',
                isExpense: (t?.type ?? 'expense') == 'expense',
                isTransfer: t?.type == 'transfer',
                excludeFromStats: t?.excludeFromStats ?? false,
                excludeFromBudget: t?.excludeFromBudget ?? false,
                hide: false,
                happenedAt: at,
                showFullDate: s.showFullDate,
                accountName: accountName),
            BeeTransactionRow(
                title: title,
                amount: '−32.00',
                icon: const Icon(Icons.restaurant),
                onCategoryTap: () {},
                onTap: () {},
                happenedAt: at,
                showTime: s.showTime,
                showFullDate: s.showFullDate,
                accountName: accountName),
          ])),
        ),
      ));
      await tester.pumpAndSettle();
      String content(Type type) => find
              .descendant(of: find.byType(type), matching: find.byType(Text))
              .evaluate()
              .map((e) {
            final t = e.widget as Text;
            return t.data ?? t.textSpan?.toPlainText() ?? '';
          }).join('\n');
      final oldStamp =
          pattern.firstMatch(content(TransactionListItem))?.group(0);
      final newStamp = pattern.firstMatch(content(BeeTransactionRow))?.group(0);
      expect(oldStamp, expected[s.id], reason: s.id);
      expect(newStamp, expected[s.id], reason: s.id);
      expect(
          formatBeeTransactionTimestamp(at,
              showTime: s.showTime, showFullDate: s.showFullDate),
          oldStamp,
          reason: s.id);
      expect(tester.takeException(), isNull, reason: s.id);
    }
  });

  test('完整日期覆盖时间开关；精确零点隐藏但非零秒保留', () {
    expect(
        formatBeeTransactionTimestamp(DateTime(2026, 10, 20), showTime: true),
        isNull);
    expect(
        formatBeeTransactionTimestamp(DateTime(2026, 10, 20, 0, 0, 7),
            showTime: true),
        '00:00:07');
    expect(
        formatBeeTransactionTimestamp(DateTime(2026, 10, 20),
            showFullDate: true),
        '2026-10-20 00:00');
    expect(
        formatBeeTransactionTimestamp(DateTime(2026, 10, 20, 12, 34, 56),
            showFullDate: true),
        '2026-10-20 12:34');
    expect(formatBeeTransactionTimestamp(DateTime(2026, 10, 20, 12, 34, 56)),
        isNull);
    expect(
        formatBeeTransactionTimestamp(null, showTime: true, showFullDate: true),
        isNull);
  });
}
