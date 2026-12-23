part of '../calendar_page.dart';

mixin _CalendarActions on ConsumerState<CalendarPage> {
  late DateTime _focusedMonth;
  DateTime? _selectedDay;

  // Calendar browsable range. Lower bound aligns with WheelDatePicker default minDate (2000-01-01),
  // so users who imported bills before 2020 can also scroll to them (#429: previously hardcoded 2020-01-01);
  // upper bound uses "today + 1 year" to cover future/recurring bookkeeping.
  //
  // TableCalendar and year-month picker must bind to the same boundaries — if focusedDay falls outside,
  // it hits table_calendar internal assert(table_calendar_base.dart:77).
  static final DateTime _calFirstDay = DateTime(2000, 1, 1);

  // Rounded to "day": multiple reads on the same day yield identical results, avoiding microsecond discrepancies
  // between TableCalendar and picker's respective DateTime.now().
  DateTime get _calLastDay {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .add(const Duration(days: 365));
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDay = now;

    // Sync to Provider
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(calendarSelectedMonthProvider.notifier).state = _focusedMonth;
      ref.read(calendarSelectedDateProvider.notifier).state = _selectedDay;
    });
  }

  void _onDaySelected(DateTime selectedDay, DateTime focusedDay) {
    setState(() {
      _selectedDay = selectedDay;
    });
    ref.read(calendarSelectedDateProvider.notifier).state = selectedDay;
  }

  void _onPageChanged(DateTime focusedMonth) {
    if (focusedMonth.year == _focusedMonth.year &&
        focusedMonth.month == _focusedMonth.month) {
      return;
    }
    setState(() {
      _focusedMonth = focusedMonth;
      // Clear selected date when switching months
      _selectedDay = null;
    });
    ref.read(calendarSelectedMonthProvider.notifier).state = focusedMonth;
    ref.read(calendarSelectedDateProvider.notifier).state = null;
  }

  void _jumpToToday() {
    final now = DateTime.now();
    setState(() {
      _focusedMonth = DateTime(now.year, now.month, 1);
      _selectedDay = now;
    });
    ref.read(calendarSelectedMonthProvider.notifier).state = _focusedMonth;
    ref.read(calendarSelectedDateProvider.notifier).state = _selectedDay;
  }

  // Tap header "20xx-xx ▾" to jump to a specific year-month (#429). Reuses the app-wide year-month wheel,
  // following the same paradigm as home page (home_page.dart) and analytics page (analytics_page.dart).
  Future<void> _showMonthJumpPicker() async {
    // Upper bound intentionally follows calendar's _calLastDay instead of DateTime.now(): calendar itself can swipe to
    // next year, and if picker stayed at today, it would create a disjointed experience where you can swipe but picker can't jump.
    final picked = await showWheelDatePicker(
      context,
      initial: _focusedMonth,
      mode: WheelDatePickerMode.ym,
      minDate: _calFirstDay,
      maxDate: _calLastDay,
    );
    if (picked == null || !mounted) return;
    _jumpToMonth(picked);
  }

  void _jumpToMonth(DateTime target) {
    // Picker already restricts return values by min/max; this is just a fallback to prevent out-of-bounds crashes if boundaries change in the future.
    // Clamping also lands on the first of the month — _focusedMonth always being the first of the month is a common prerequisite across this page.
    var month = DateTime(target.year, target.month, 1);
    if (month.isBefore(_calFirstDay)) {
      month = DateTime(_calFirstDay.year, _calFirstDay.month, 1);
    }
    final lastDay = _calLastDay;
    if (month.isAfter(lastDay)) {
      month = DateTime(lastDay.year, lastDay.month, 1);
    }

    setState(() {
      _focusedMonth = month;
      // Maintain same semantics as swipe month change (_onPageChanged): clear selected day, collapse daily list below
      _selectedDay = null;
    });
    // During programmatic jumps, table_calendar sets _pageCallbackDisabled(table_calendar_
    // base.dart:165), onPageChanged will not callback, so both providers must be manually synced
    ref.read(calendarSelectedMonthProvider.notifier).state = month;
    ref.read(calendarSelectedDateProvider.notifier).state = null;
  }

  Future<void> _addTransactionForSelectedDate() async {
    // Prioritize currently selected date, fallback to today if none selected.
    // Lock time to noon to avoid cross-day issues due to UTC boundaries (transaction lists grouped by date,
    // midnight 00:00 might be counted as previous day in some time zones).
    final base = _selectedDay ?? DateTime.now();
    final initialDate = DateTime(base.year, base.month, base.day, 12, 0, 0);

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionEditorPage(
          initialKind: 'expense',
          quickAdd: true,
          initialDate: initialDate,
        ),
      ),
    );

    // After editor closes, actively refresh calendar statistics and today's transaction list
    // (FutureProvider does not automatically recalculate due to Drift writes)
    if (mounted) {
      ref.read(calendarRefreshProvider.notifier).state++;
    }
  }
}
