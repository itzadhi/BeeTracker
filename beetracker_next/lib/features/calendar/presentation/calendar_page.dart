import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../../../shared/widgets/bee_pulse_loader.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  DateTime _selectedDay = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final userId = ref.watch(authControllerProvider.select((s) => s.userId));
    if (userId == null) {
      return const Scaffold(body: Center(child: BeePulseLoader()));
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Calendar')),
      body: FutureBuilder<List<TransactionModel>>(
        future: ref
            .read(financeRepositoryProvider)
            .fetchTransactions(
              userId: userId,
              ledgerId: ref.read(selectedLedgerIdProvider),
              limit: 2000,
            ),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: BeePulseLoader(label: 'Loading calendar...'),
            );
          }

          final all = snapshot.data ?? const [];
          final dayItems = all.where((t) {
            return t.occurredAt.year == _selectedDay.year &&
                t.occurredAt.month == _selectedDay.month &&
                t.occurredAt.day == _selectedDay.day;
          }).toList();

          return Column(
            children: [
              CalendarDatePicker(
                initialDate: _selectedDay,
                firstDate: DateTime(2015),
                lastDate: DateTime(2100),
                onDateChanged: (day) => setState(() => _selectedDay = day),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.pagePadding,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      DateFormat('d MMM yyyy').format(_selectedDay),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      '${dayItems.length} record(s)',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: dayItems.isEmpty
                    ? Center(
                        child: Text(
                          'No transactions on this day.',
                          style: TextStyle(color: colors.textSecondary),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppTokens.pagePadding,
                        ),
                        itemExtent: 68,
                        itemCount: dayItems.length,
                        itemBuilder: (_, idx) {
                          final tx = dayItems[idx];
                          final isExpense = tx.type == TxType.expense;
                          return Card(
                            child: ListTile(
                              title: Text(
                                tx.note?.isNotEmpty == true
                                    ? tx.note!
                                    : (tx.categoryName ?? tx.type.name),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: colors.textPrimary),
                              ),
                              trailing: Text(
                                isExpense
                                    ? InrFormat.formatExpense(tx.amount)
                                    : InrFormat.format(
                                        tx.amount,
                                        showSign: true,
                                      ),
                                style: TextStyle(
                                  color: isExpense
                                      ? colors.textPrimary
                                      : colors.accentGreen,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onTap: () =>
                                  context.push('/bill-details?id=${tx.id}'),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
