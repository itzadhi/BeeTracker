import 'package:flutter/foundation.dart';

enum TxType { expense, income, transfer }

@immutable
final class LedgerModel {
  const LedgerModel({
    required this.id,
    required this.userId,
    required this.name,
    this.currency = 'INR',
    this.isShared = false,
    this.monthStartDay = 1,
  });

  final String id;
  final String userId;
  final String name;
  final String currency;
  final bool isShared;
  final int monthStartDay;
}

@immutable
final class CategoryModel {
  const CategoryModel({
    required this.id,
    required this.name,
    required this.kind,
    this.icon,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final TxType kind;
  final String? icon;
  final int sortOrder;
}

@immutable
final class AccountModel {
  const AccountModel({
    required this.id,
    required this.ledgerId,
    required this.name,
    required this.type,
    required this.balance,
    this.includeInNetWorth = true,
    this.hidden = false,
  });

  final String id;
  final String ledgerId;
  final String name;
  final String type;
  final double balance;
  final bool includeInNetWorth;
  final bool hidden;
}

@immutable
final class TransactionModel {
  const TransactionModel({
    required this.id,
    required this.ledgerId,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.accountId,
    this.targetAccountId,
    this.categoryId,
    this.categoryName,
    this.note,
    this.excludeFromStats = false,
    this.excludeFromBudget = false,
  });

  final String id;
  final String ledgerId;
  final TxType type;
  final double amount;
  final DateTime occurredAt;
  final String? accountId;
  final String? targetAccountId;
  final String? categoryId;
  final String? categoryName;
  final String? note;
  final bool excludeFromStats;
  final bool excludeFromBudget;
}

@immutable
final class BudgetModel {
  const BudgetModel({
    required this.id,
    required this.ledgerId,
    required this.period,
    required this.amount,
    this.categoryId,
  });

  final String id;
  final String ledgerId;
  final String period;
  final double amount;
  final String? categoryId;
}

@immutable
final class RecurringModel {
  const RecurringModel({
    required this.id,
    required this.ledgerId,
    required this.type,
    required this.amount,
    required this.rrule,
    required this.nextRunAt,
    this.note,
    this.enabled = true,
  });

  final String id;
  final String ledgerId;
  final TxType type;
  final double amount;
  final String rrule;
  final DateTime nextRunAt;
  final String? note;
  final bool enabled;
}

@immutable
final class HomeSummary {
  const HomeSummary({
    required this.totalBalance,
    required this.todayExpense,
    required this.weeklyExpense,
    required this.monthlyIncome,
    required this.monthlyExpense,
    required this.recentTransactions,
  });

  const HomeSummary.empty()
    : totalBalance = 0,
      todayExpense = 0,
      weeklyExpense = 0,
      monthlyIncome = 0,
      monthlyExpense = 0,
      recentTransactions = const [];

  final double totalBalance;
  final double todayExpense;
  final double weeklyExpense;
  final double monthlyIncome;
  final double monthlyExpense;
  final List<TransactionModel> recentTransactions;
}
