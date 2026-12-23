import '../../data/db.dart';
import '../../data/repositories/base_repository.dart';
import '../../data/repositories/local/local_repository.dart';
import '../system/logger_service.dart';

/// Recurring transaction frequency enum
enum RecurringFrequency {
  daily('daily'), // Daily
  weekly('weekly'), // Weekly
  monthly('monthly'), // Monthly
  yearly('yearly'); // Yearly

  final String value;
  const RecurringFrequency(this.value);

  static RecurringFrequency fromString(String value) {
    return RecurringFrequency.values.firstWhere(
      (e) => e.value == value,
      orElse: () => RecurringFrequency.monthly,
    );
  }
}

/// Pure scheduling input parameters (shared by database entities and unedited draft versions on the edit page)
class RecurringScheduleSpec {
  const RecurringScheduleSpec({
    required this.frequency,
    required this.interval,
    required this.startDate,
    this.dayOfMonth,
    this.dayOfWeek,
    this.monthOfYear,
    this.endDate,
    this.lastGeneratedDate,
    this.enabled = true,
  });

  factory RecurringScheduleSpec.fromModel(RecurringTransaction model) {
    return RecurringScheduleSpec(
      frequency: RecurringFrequency.fromString(model.frequency),
      interval: model.interval,
      startDate: model.startDate,
      dayOfMonth: model.dayOfMonth,
      dayOfWeek: model.dayOfWeek,
      monthOfYear: model.monthOfYear,
      endDate: model.endDate,
      lastGeneratedDate: model.lastGeneratedDate,
      enabled: model.enabled,
    );
  }

  final RecurringFrequency frequency;
  final int interval;
  final int? dayOfMonth;
  final int? dayOfWeek;
  final int? monthOfYear;
  final DateTime startDate;
  final DateTime? endDate;
  final DateTime? lastGeneratedDate;
  final bool enabled;

  RecurringScheduleSpec copyWith({
    DateTime? lastGeneratedDate,
    bool updateLastGeneratedDate = false,
  }) {
    return RecurringScheduleSpec(
      frequency: frequency,
      interval: interval,
      startDate: startDate,
      dayOfMonth: dayOfMonth,
      dayOfWeek: dayOfWeek,
      monthOfYear: monthOfYear,
      endDate: endDate,
      lastGeneratedDate: updateLastGeneratedDate
          ? lastGeneratedDate
          : this.lastGeneratedDate,
      enabled: enabled,
    );
  }
}

/// Single occurrence expected accounting preview result
class RecurringOccurrencePreview {
  const RecurringOccurrencePreview({
    required this.date,
    required this.daysFromToday,
    this.nominalDayOfMonth,
    this.adjustedForMonthEnd = false,
  });

  final DateTime date;
  final int daysFromToday;
  final int? nominalDayOfMonth;
  final bool adjustedForMonthEnd;
}

class _OccurrenceStep {
  const _OccurrenceStep({
    required this.date,
    this.nominalDay,
    this.adjusted = false,
  });

  final DateTime date;
  final int? nominalDay;
  final bool adjusted;
}

/// Recurring transaction service
///
/// Note: This service is responsible for generating pending periodic transaction records and scheduling inference.
/// For basic CRUD operations, please use RecurringTransactionRepository.
class RecurringTransactionService {
  static const _tag = 'Recurring';

  static Future<Set<int>>? _inFlightScan;
  static bool _pendingRescan = false;

  final dynamic repository;

  RecurringTransactionService(this.repository);

  /// Strip hours, minutes, and seconds, normalizing uniformly to local natural day midnight
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Daylight saving time safe natural day difference (target - base)
  static int calendarDaysBetween(DateTime target, DateTime base) {
    final a = DateTime.utc(target.year, target.month, target.day);
    final b = DateTime.utc(base.year, base.month, base.day);
    return a.difference(b).inDays;
  }

  /// Static method: Generate pending recurring transactions (with in-process SingleFlight mutex to prevent re-entrancy)
  ///
  /// [rescanIfBusy] When true, if a scan is already in-flight, an automatic rescan will be performed after the current round ends,
  /// ensuring that newly saved/enabled rules are not missed by the in-flight old snapshot.
  ///
  /// Returns: The set of ledger IDs for which transactions were generated in this run (used to trigger sync and stats refresh)
  static Future<Set<int>> generatePendingTransactionsStatic({
    required dynamic repository,
    bool verbose = false,
    bool rescanIfBusy = false,
  }) {
    if (_inFlightScan != null) {
      if (rescanIfBusy) _pendingRescan = true;
      logger.info(_tag, 'Periodic scan task already in-flight, reusing current single-flight task (rescan=$rescanIfBusy)');
      return _inFlightScan!;
    }

    Future<Set<int>> runSerialized() async {
      final affectedLedgers = <int>{};
      try {
        do {
          _pendingRescan = false;
          logger.info(_tag,
              'Starting generation of pending recurring transactions (Repository=${repository.runtimeType}, verbose=$verbose)');
          final service = RecurringTransactionService(repository);
          final generated = await service.generatePendingTransactions();
          if (generated.isNotEmpty) {
            final ids = generated.map((t) => t.ledgerId).toSet();
            affectedLedgers.addAll(ids);
            logger.info(
                _tag, 'Generated ${generated.length} recurring transactions in this round, involving ledgers $ids');
          } else {
            logger.info(_tag, 'No recurring transactions need to be generated in this round');
          }
        } while (_pendingRescan);
        return affectedLedgers;
      } catch (e, stackTrace) {
        logger.error(_tag, 'Failed to generate recurring transactions', e, stackTrace);
        return affectedLedgers;
      } finally {
        _inFlightScan = null;
        _pendingRescan = false;
      }
    }

    final future = runSerialized();
    _inFlightScan = future;
    return future;
  }

  static _OccurrenceStep _buildMonthly(int year, int month, int targetDay) {
    while (month > 12) {
      month -= 12;
      year += 1;
    }
    while (month < 1) {
      month += 12;
      year -= 1;
    }
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final actualDay = targetDay > daysInMonth ? daysInMonth : targetDay;
    return _OccurrenceStep(
      date: DateTime(year, month, actualDay),
      nominalDay: targetDay,
      adjusted: actualDay < targetDay,
    );
  }

  static _OccurrenceStep _stepOccurrence(
    RecurringScheduleSpec spec, {
    required DateTime? cursor,
  }) {
    final anchor = dateOnly(spec.startDate);
    final interval = spec.interval < 1 ? 1 : spec.interval;
    final effectiveCursor =
        (cursor != null && !anchor.isAfter(cursor)) ? dateOnly(cursor) : null;

    if (effectiveCursor == null) {
      switch (spec.frequency) {
        case RecurringFrequency.daily:
          return _OccurrenceStep(date: anchor);
        case RecurringFrequency.weekly:
          final dow = spec.dayOfWeek;
          if (dow != null && dow >= 1 && dow <= 7) {
            final offset = (dow - anchor.weekday + 7) % 7;
            return _OccurrenceStep(
              date: DateTime(anchor.year, anchor.month, anchor.day + offset),
            );
          }
          return _OccurrenceStep(date: anchor);
        case RecurringFrequency.monthly:
          final nominalDay = (spec.dayOfMonth ?? anchor.day).clamp(1, 31);
          var cand = _buildMonthly(anchor.year, anchor.month, nominalDay);
          if (cand.date.isBefore(anchor)) {
            cand = _buildMonthly(anchor.year, anchor.month + 1, nominalDay);
          }
          return cand;
        case RecurringFrequency.yearly:
          final targetMonth = (spec.monthOfYear ?? anchor.month).clamp(1, 12);
          // Compatibility fix: When switching history editor to yearly, it may leave dayOfMonth of the creation date with monthOfYear as null.
          // Take dayOfMonth only when both monthOfYear and dayOfMonth are explicitly present, otherwise strictly anchor to startDate.
          final nominalDay =
              (spec.monthOfYear != null && spec.dayOfMonth != null
                      ? spec.dayOfMonth!
                      : anchor.day)
                  .clamp(1, 31);
          var cand = _buildMonthly(anchor.year, targetMonth, nominalDay);
          if (cand.date.isBefore(anchor)) {
            cand = _buildMonthly(anchor.year + 1, targetMonth, nominalDay);
          }
          return cand;
      }
    }

    switch (spec.frequency) {
      case RecurringFrequency.daily:
        return _OccurrenceStep(
          date: DateTime(
            effectiveCursor.year,
            effectiveCursor.month,
            effectiveCursor.day + interval,
          ),
        );
      case RecurringFrequency.weekly:
        return _OccurrenceStep(
          date: DateTime(
            effectiveCursor.year,
            effectiveCursor.month,
            effectiveCursor.day + 7 * interval,
          ),
        );
      case RecurringFrequency.monthly:
        final nominalDay = (spec.dayOfMonth ?? anchor.day).clamp(1, 31);
        return _buildMonthly(
          effectiveCursor.year,
          effectiveCursor.month + interval,
          nominalDay,
        );
      case RecurringFrequency.yearly:
        final targetMonth = (spec.monthOfYear ?? anchor.month).clamp(1, 12);
        final nominalDay =
            (spec.monthOfYear != null && spec.dayOfMonth != null
                    ? spec.dayOfMonth!
                    : anchor.day)
                .clamp(1, 31);
        return _buildMonthly(
          effectiveCursor.year + interval,
          targetMonth,
          nominalDay,
        );
    }
  }

  static _OccurrenceStep? _calculateNextDueStep(
    RecurringScheduleSpec spec, {
    required DateTime today,
  }) {
    final endDay = spec.endDate == null ? null : dateOnly(spec.endDate!);
    final anchor = dateOnly(spec.startDate);
    final rawLast =
        spec.lastGeneratedDate == null ? null : dateOnly(spec.lastGeneratedDate!);
    final effectiveLast =
        (rawLast != null && !anchor.isAfter(rawLast)) ? rawLast : null;
    final interval = spec.interval < 1 ? 1 : spec.interval;

    if (effectiveLast == null) {
      var cur = _stepOccurrence(spec, cursor: null);
      if (cur.date.isAfter(today)) return null;
      if (endDay != null && cur.date.isAfter(endDay)) return null;

      // Rules never generated before (firstGen):
      // Locate the nearest period <= min(today, endDay):
      // 1) Normal current month creation (e.g., created on 11/1 for the 15th of each month, opened on 11/16) -> hits 11/15, avoiding cross-day missed orders (#584);
      // 2) Ancient history start date (e.g., created daily 30 days ago) -> fast-forward directly to the nearest due date (today), generating only 1 entry without flushing historical dirty data (#135).
      final upperBound =
          (endDay != null && endDay.isBefore(today)) ? endDay : today;
      if (spec.frequency == RecurringFrequency.daily ||
          spec.frequency == RecurringFrequency.weekly) {
        final stepDays = spec.frequency == RecurringFrequency.daily
            ? interval
            : 7 * interval;
        final span = calendarDaysBetween(upperBound, cur.date);
        if (span >= stepDays) {
          final jumps = span ~/ stepDays;
          cur = _OccurrenceStep(
            date: DateTime(
              cur.date.year,
              cur.date.month,
              cur.date.day + jumps * stepDays,
            ),
          );
        }
        return cur;
      }

      var guard = 0;
      while (guard++ < 5000) {
        final nxt = _stepOccurrence(spec, cursor: cur.date);
        if (nxt.date.isAfter(upperBound)) break;
        cur = nxt;
      }
      return cur;
    }

    final nxt = _stepOccurrence(spec, cursor: effectiveLast);
    if (nxt.date.isAfter(today)) return null;
    if (endDay != null && nxt.date.isAfter(endDay)) return null;
    return nxt;
  }

  /// Pure function deduction of the next [count] accounting start times (completely homologous with actual generation)
  static List<RecurringOccurrencePreview> previewUpcomingOccurrences(
    RecurringScheduleSpec spec, {
    int count = 3,
    DateTime? now,
  }) {
    if (count <= 0 || !spec.enabled) return const [];
    final today = dateOnly(now ?? DateTime.now());
    final endDay = spec.endDate == null ? null : dateOnly(spec.endDate!);
    final anchor = dateOnly(spec.startDate);
    final rawLast =
        spec.lastGeneratedDate == null ? null : dateOnly(spec.lastGeneratedDate!);
    final effectiveLast =
        (rawLast != null && !anchor.isAfter(rawLast)) ? rawLast : null;

    final out = <RecurringOccurrencePreview>[];
    final due = _calculateNextDueStep(spec, today: today);

    _OccurrenceStep firstStep;
    if (due != null) {
      firstStep = due;
    } else {
      firstStep = _stepOccurrence(spec, cursor: effectiveLast);
      // If effectiveLast is empty but startDate is much earlier than today and has ended due to endDate, the above will intercept at endDay
      if (endDay != null && firstStep.date.isAfter(endDay)) {
        return const [];
      }
      // Defense: If still before today due to exceptional boundaries, advance to the first future period > today
      var guard = 0;
      while (!firstStep.date.isAfter(today) && guard++ < 5000) {
        firstStep = _stepOccurrence(spec, cursor: firstStep.date);
        if (endDay != null && firstStep.date.isAfter(endDay)) {
          return const [];
        }
      }
    }

    out.add(RecurringOccurrencePreview(
      date: firstStep.date,
      daysFromToday: calendarDaysBetween(firstStep.date, today),
      nominalDayOfMonth: firstStep.nominalDay,
      adjustedForMonthEnd: firstStep.adjusted,
    ));

    var simCursor = firstStep.date;
    while (out.length < count) {
      final nxt = _stepOccurrence(spec, cursor: simCursor);
      if (endDay != null && nxt.date.isAfter(endDay)) break;
      out.add(RecurringOccurrencePreview(
        date: nxt.date,
        daysFromToday: calendarDaysBetween(nxt.date, today),
        nominalDayOfMonth: nxt.nominalDay,
        adjustedForMonthEnd: nxt.adjusted,
      ));
      simCursor = nxt.date;
    }
    return out;
  }

  /// Calculates the natural day when a transaction should be generated immediately next. Returns null if no generation is needed at the current moment.
  ///
  /// [now] Used only for testing to inject current time; normal calls go through `DateTime.now()`.
  DateTime? calculateNextDate(RecurringTransaction recurring, {DateTime? now}) {
    final today = dateOnly(now ?? DateTime.now());
    final spec = RecurringScheduleSpec.fromModel(recurring);
    final due = _calculateNextDueStep(spec, today: today);
    if (due == null) {
      logger.info(_tag,
          'calc id=${recurring.id} freq=${recurring.frequency} interval=${recurring.interval} start=${recurring.startDate} end=${recurring.endDate} lastGen=${recurring.lastGeneratedDate} → No due item currently (today=$today)');
      return null;
    }
    logger.info(_tag,
        'calc id=${recurring.id} freq=${recurring.frequency} interval=${recurring.interval} lastGen=${recurring.lastGeneratedDate} → Due generate next=${due.date}');
    return due.date;
  }

  /// Generate all pending due transaction records (single rule exception isolation + single period transaction atomic database storage)
  Future<List<Transaction>> generatePendingTransactions({DateTime? now}) async {
    final nowTs = now ?? DateTime.now();
    final source = repository;
    if (source is LocalRepository && await source.cloudExecutesRecurring()) return [];
    logger.info(_tag, 'Starting periodic transaction scan (now=$nowTs)');

    final ledgers = await repository.getAllLedgers();
    final ledgerIds = <int>{for (final l in ledgers) l.id as int};
    logger.info(_tag, 'Retrieved ${ledgers.length} valid ledgers');

    final allRecurring =
        (await repository.getAllRecurringTransactions()) as List<RecurringTransaction>;
    final generatedTransactions = <Transaction>[];

    for (final recurring in allRecurring) {
      if (!recurring.enabled) continue;
      if (!ledgerIds.contains(recurring.ledgerId)) {
        logger.warning(_tag,
            'Periodic transaction id=${recurring.id} skipped: associated ledger ledgerId=${recurring.ledgerId} does not exist');
        continue;
      }

      try {
        logger.info(_tag,
            'Processing periodic transaction id=${recurring.id} ledger=${recurring.ledgerId} freq=${recurring.frequency} interval=${recurring.interval} start=${recurring.startDate} end=${recurring.endDate} lastGen=${recurring.lastGeneratedDate}');

        // Associated account check: hidden accounts (#240 E2) or deleted associated accounts are both skipped without advancing the cursor
        final fromAccount = recurring.accountId != null
            ? await repository.getAccount(recurring.accountId)
            : null;
        final toAccount = recurring.toAccountId != null
            ? await repository.getAccount(recurring.toAccountId)
            : null;
        if ((fromAccount?.hidden ?? false) || (toAccount?.hidden ?? false)) {
          logger.info(_tag,
              'Periodic transaction id=${recurring.id} skipped: associated account is hidden (accountId=${recurring.accountId}, toAccountId=${recurring.toAccountId})');
          continue;
        }
        if ((recurring.accountId != null && fromAccount == null) ||
            (recurring.toAccountId != null && toAccount == null)) {
          logger.warning(_tag,
              'Periodic transaction id=${recurring.id} skipped: associated account does not exist (accountId=${recurring.accountId}, toAccountId=${recurring.toAccountId})');
          continue;
        }

        var currentRecurring = recurring;
        var loopGuard = 0;
        while (true) {
          if (++loopGuard > 1000) {
            logger.warning(
                _tag, 'Periodic transaction id=${recurring.id} generated more than 1000 items in a single run, aborting to prevent infinite loop');
            break;
          }
          final nextDate = calculateNextDate(currentRecurring, now: nowTs);
          if (nextDate == null) break;

          logger.info(_tag,
              'Periodic transaction id=${currentRecurring.id} generated due bill: happenedAt=$nextDate amount=${currentRecurring.amount} type=${currentRecurring.type}');

          Transaction? created;
          if (repository is BaseRepository) {
            created = await (repository as BaseRepository)
                .generateRecurringOccurrence(
              recurringId: currentRecurring.id,
              scheduledDate: nextDate,
            );
            if (created == null) {
              // Recheck within transaction failed (concurrently processed, disabled, or account state changed) -> safely exit current rule loop
              break;
            }
          } else {
            final txCurrency = currentRecurring.accountId != null
                ? null
                : currentRecurring.currencyCode;
            final transactionId = await repository.addTransaction(
              ledgerId: currentRecurring.ledgerId,
              type: currentRecurring.type,
              amount: currentRecurring.amount,
              categoryId: currentRecurring.categoryId,
              accountId: currentRecurring.accountId,
              toAccountId: currentRecurring.toAccountId,
              happenedAt: nextDate,
              note: currentRecurring.note,
              recurringId: currentRecurring.id,
              currencyCode: txCurrency,
            );
            await repository.updateLastGeneratedDate(
              currentRecurring.id,
              nextDate,
            );
            created = await repository.getTransactionById(transactionId);
          }

          if (created != null) {
            generatedTransactions.add(created);
          }

          final refreshed =
              (await repository.getAllRecurringTransactions())
                  as List<RecurringTransaction>;
          final matched =
              refreshed.where((r) => r.id == currentRecurring.id).toList();
          if (matched.isEmpty) break;
          currentRecurring = matched.first;
        }
      } catch (e, stackTrace) {
        // Single rule isolation: an exception in one rule never affects other rules in the same ledger or other ledgers (#584)
        logger.error(
            _tag, 'Exception processing periodic transaction id=${recurring.id}, isolated and skipped', e, stackTrace);
      }
    }

    return generatedTransactions;
  }

  /// Gets the description text for recurring transactions
  String getFrequencyDescription(
    RecurringTransaction recurring,
    String Function(RecurringFrequency, int) translator,
  ) {
    final frequency = RecurringFrequency.fromString(recurring.frequency);
    return translator(frequency, recurring.interval);
  }

  /// Gets the description of the next generation time
  String? getNextGenerationDescription(
    RecurringTransaction recurring,
    String Function(DateTime) formatter,
  ) {
    final upcoming = previewUpcomingOccurrences(
      RecurringScheduleSpec.fromModel(recurring),
      count: 1,
    );
    if (upcoming.isEmpty) return null;
    return formatter(upcoming.first.date);
  }
}
