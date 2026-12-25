import 'package:beetracker/utils/finance_formulas.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('account balance and net savings with transfers netting to zero', () {
    final a = FinanceFormulas.accountBalancePaise(
      openingBalancePaise: 100000,
      totalIncomePaise: 50000,
      totalExpensePaise: 20000,
      transfersOutPaise: 15000,
    );
    final b = FinanceFormulas.accountBalancePaise(
      openingBalancePaise: 0,
      totalIncomePaise: 0,
      totalExpensePaise: 0,
      transfersInPaise: 15000,
    );
    expect(a, 115000);
    expect(b, 15000);
    expect(a + b, 130000);
    expect(
      FinanceFormulas.netSavingsPaise(
        totalIncomePaise: 50000,
        totalExpensePaise: 20000,
      ),
      30000,
    );
  });

  test('savings rate and percent change guard against division by zero', () {
    expect(
      FinanceFormulas.savingsRatePercent(
        totalIncomePaise: 0,
        totalExpensePaise: 1000,
      ),
      0.0,
    );
    expect(
      FinanceFormulas.savingsRatePercent(
        totalIncomePaise: 50000,
        totalExpensePaise: 20000,
      ),
      60.0,
    );
    expect(
      FinanceFormulas.percentChange(currentPaise: 500, previousPaise: 0),
      isNull,
    );
    expect(
      FinanceFormulas.percentChange(currentPaise: 120, previousPaise: 100),
      20.0,
    );
  });

  test('category shares always sum to exactly 100 using largest remainder', () {
    final thirds = FinanceFormulas.categorySharesLargestRemainder([1, 1, 1]);
    expect(thirds, [34, 33, 33]);
    expect(thirds.fold<int>(0, (a, b) => a + b), 100);

    final uneven =
        FinanceFormulas.categorySharesLargestRemainder([1000, 2500, 3333, 777]);
    expect(uneven.fold<int>(0, (a, b) => a + b), 100);

    expect(FinanceFormulas.categorySharesLargestRemainder([]), isEmpty);
    expect(FinanceFormulas.categorySharesLargestRemainder([0, 0]), [0, 0]);
  });

  test('recurring month-end and leap-year rules preserve anchor day', () {
    final jan31 = DateTime.utc(2024, 1, 31);
    final feb = FinanceFormulas.nextRecurringDueDate(
      current: jan31,
      frequency: 'monthly',
      anchorDay: 31,
    );
    expect(feb, DateTime.utc(2024, 2, 29)); // Leap year

    final mar = FinanceFormulas.nextRecurringDueDate(
      current: feb,
      frequency: 'monthly',
      anchorDay: 31,
    );
    expect(mar, DateTime.utc(2024, 3, 31));
  });

  test('budget, goals, averages, EMI, and interest match expected values', () {
    expect(
      FinanceFormulas.budgetUsedPercent(spentPaise: 75000, budgetPaise: 100000),
      75.0,
    );
    expect(
      FinanceFormulas.budgetRemainingPaise(
        budgetPaise: 100000,
        spentPaise: 120000,
      ),
      -20000,
    );
    expect(
      FinanceFormulas.goalProgressClamped(
        savedPaise: 150000,
        targetPaise: 100000,
      ),
      100.0,
    );
    expect(
      FinanceFormulas.dailyAveragePaise(totalPaise: 31000, days: 31),
      1000,
    );
    expect(
      FinanceFormulas.calculateSimpleInterestPaise(
        principalPaise: 100000,
        annualRatePercent: 10,
        years: 2,
      ),
      20000,
    );
    expect(
      FinanceFormulas.calculateEmiPaise(
        principalPaise: 120000,
        annualRatePercent: 0,
        months: 12,
      ),
      10000,
    );
    expect(
      FinanceFormulas.calculateEmiPaise(
        principalPaise: 10000000, // ₹1,00,000
        annualRatePercent: 12,
        months: 12,
      ),
      888488, // ₹8,884.88
    );
  });

  test('10,000-row ledger summation is order-independent and exact', () {
    final rows = List<int>.generate(10000, (i) => (i % 2 == 0 ? 101 : -101));
    final forward = rows.fold<int>(0, (acc, v) => acc + v);
    final reversed = rows.reversed.fold<int>(0, (acc, v) => acc + v);
    expect(forward, 0);
    expect(reversed, 0);
  });
}
