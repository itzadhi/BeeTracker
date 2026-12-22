import 'package:beetracker/data/db.dart' as db;
import 'package:beetracker/pages/main/home/widgets/home_reference_parts.dart';
import 'package:beetracker/providers/cloud_heartbeat_provider.dart';
import 'package:beetracker/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('RefSummaryCard, RefActionRow, Carousel & Transactions render INR',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final sampleTx = db.Transaction(
      id: 1,
      ledgerId: 1,
      type: 'expense',
      amount: 179,
      happenedAt: DateTime(2026, 9, 4, 15, 30),
      note: 'Chai & Samosa',
      syncId: 'tx-1',
      excludeFromStats: false,
      excludeFromBudget: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: BeeTheme.lightTheme(),
        darkTheme: BeeTheme.darkTheme(),
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              RefHeader(
                avatarPath: null,
                initials: 'AD',
                onAvatarTap: () {},
                onBellTap: () {},
                onMenuTap: () {},
              ),
              const SizedBox(height: 16),
              RefSummaryCard(
                totalBalance: 74348,
                balanceDeltaPct: 1.2,
                todayExpense: 1247,
                todayDeltaPct: 1.4,
                weeklyExpense: 3214,
                weeklyDeltaPct: 2.8,
                selectedAccountLabel: 'All account',
                onAccountTap: () {},
              ),
              const SizedBox(height: 14),
              RefActionRow(
                onExpense: () {},
                onIncome: () {},
                onSearch: () {},
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 172,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    DashedPlusCard(onTap: () {}),
                    const SizedBox(width: 10),
                    CloudSyncHeartbeatCard(
                      heartbeat: const CloudHeartbeatStatus(
                        state: HeartbeatState.healthy,
                        latencyMs: 42,
                      ),
                      onTap: () {},
                    ),
                    const SizedBox(width: 10),
                    BudgetProgressCard(
                      percent: 0.20,
                      title: 'Monthly Budget',
                      subtitle: '11 days left',
                      onTap: () {},
                      onMoreTap: () {},
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              RefTransactionTile(
                tx: sampleTx,
                category: null,
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Total Balance'), findsOneWidget);
    expect(find.text('₹ 74,348'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Cloud Sync'), findsOneWidget);
    expect(find.text('Budgets'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    expect(find.text('Chai & Samosa'), findsOneWidget);
    expect(find.text('- ₹ 179'), findsOneWidget);
  });
}
