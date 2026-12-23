import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../data/legacy_migration_service.dart';

class MigrationPage extends StatelessWidget {
  const MigrationPage({
    super.key,
    required this.stage,
    required this.processed,
    required this.total,
    this.stats,
    this.errorMessage,
    this.onDone,
  });

  final String stage;
  final int processed;
  final int total;
  final MigrationStats? stats;
  final String? errorMessage;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final progress = total <= 0 ? null : (processed / total).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.authPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Moving your data',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                stage,
                style: TextStyle(color: colors.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 20),
              LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: colors.raised,
                valueColor: AlwaysStoppedAnimation<Color>(colors.accentGreen),
              ),
              if (stats != null) ...[
                const SizedBox(height: 20),
                Text(
                  'Migrated ${stats!.transactionsCount} transactions · Income ${InrFormat.formatPaise(stats!.totalIncomePaise)} · Expense ${InrFormat.formatPaise(stats!.totalExpensePaise)}',
                  style: TextStyle(color: colors.accentGreen, fontSize: 13),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: onDone,
                    child: const Text('Continue'),
                  ),
                ),
              ],
              if (errorMessage != null) ...[
                const SizedBox(height: 16),
                Text(
                  errorMessage!,
                  style: TextStyle(color: colors.danger, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
