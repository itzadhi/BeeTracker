import 'dart:io';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_tokens.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

class ImportExportPage extends ConsumerStatefulWidget {
  const ImportExportPage({super.key});

  @override
  ConsumerState<ImportExportPage> createState() => _ImportExportPageState();
}

class _ImportExportPageState extends ConsumerState<ImportExportPage> {
  bool _busy = false;

  Future<void> _exportCsv() async {
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    setState(() => _busy = true);
    try {
      final txs = await ref
          .read(financeRepositoryProvider)
          .fetchTransactions(
            userId: userId,
            ledgerId: ref.read(selectedLedgerIdProvider),
            limit: 10000,
          );
      final rows = <List<dynamic>>[
        ['id', 'type', 'amount', 'currency', 'category', 'note', 'occurred_at'],
        ...txs.map(
          (t) => [
            t.id,
            t.type.name,
            t.amount,
            'INR',
            t.categoryName ?? '',
            t.note ?? '',
            t.occurredAt.toIso8601String(),
          ],
        ),
      ];
      final csvStr = csv.encode(rows);
      final dir = await getTemporaryDirectory();
      final out = File('${dir.path}/beetracker_export.csv');
      await out.writeAsString(csvStr);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(out.path)], text: 'BeeTracker CSV Export'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importCsv() async {
    final userId = ref.read(authControllerProvider).userId;
    final ledgers = ref.read(ledgersProvider).value ?? const [];
    final ledgerId =
        ref.read(selectedLedgerIdProvider) ?? ledgers.firstOrNull?.id;
    if (userId == null || ledgerId == null) return;

    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv'],
    );
    if (result.isEmpty) return;
    final filePath = result.first.path;
    if (filePath == null) return;

    setState(() => _busy = true);
    try {
      final raw = await File(filePath).readAsString();
      final rows = csv.decode(raw);
      var imported = 0;
      for (var i = 1; i < rows.length; i++) {
        final row = rows[i];
        if (row.length < 3) continue;
        final typeStr = row[1].toString().toLowerCase().trim();
        final amount = double.tryParse(row[2].toString().replaceAll(',', ''));
        if (amount == null || amount <= 0) continue;
        final note = row.length > 5 ? row[5].toString() : null;
        final date = row.length > 6
            ? (DateTime.tryParse(row[6].toString()) ?? DateTime.now())
            : DateTime.now();

        await ref
            .read(financeRepositoryProvider)
            .saveTransaction(
              userId: userId,
              ledgerId: ledgerId,
              type: typeStr == 'income' ? TxType.income : TxType.expense,
              amount: amount,
              occurredAt: date,
              note: note,
            );
        imported++;
      }
      ref.invalidate(homeSummaryProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported $imported transactions.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Import & Export')),
      body: Padding(
        padding: const EdgeInsets.all(AppTokens.pagePadding),
        child: Column(
          children: [
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.upload_file_rounded,
                  color: colors.textPrimary,
                ),
                title: const Text('Export CSV'),
                subtitle: const Text('Export active ledger transactions'),
                enabled: !_busy,
                onTap: _exportCsv,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.download_rounded,
                  color: colors.textPrimary,
                ),
                title: const Text('Import CSV'),
                subtitle: const Text('Import transactions from CSV file'),
                enabled: !_busy,
                onTap: _importCsv,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
