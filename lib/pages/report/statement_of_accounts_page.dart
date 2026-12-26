import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import '../../data/db.dart' as db;
import '../../providers.dart';
import '../../services/statement/statement_builder.dart';
import '../../services/statement/statement_models.dart';
import '../../services/statement/statement_pdf_generator.dart';
import '../../services/system/logger_service.dart';
import '../../theme.dart';

class StatementOfAccountsPage extends ConsumerStatefulWidget {
  const StatementOfAccountsPage({super.key});

  @override
  ConsumerState<StatementOfAccountsPage> createState() =>
      _StatementOfAccountsPageState();
}

class _StatementOfAccountsPageState
    extends ConsumerState<StatementOfAccountsPage> {
  int? _selectedAccountId; // null = All accounts
  StatementPeriodPreset _preset = StatementPeriodPreset.thisMonth;
  late DateTime _startIst;
  late DateTime _endIst;
  StatementRowKind? _filterKind;
  bool _includeNotes = true;
  bool _includeTags = false;
  bool _oldestFirst = true;

  bool _loading = true;
  bool _generating = false;
  bool _cancelled = false;
  String? _error;

  List<db.Account> _accounts = const [];
  List<StatementTxInput> _allInputs = const [];
  int _unsyncedCount = 0;
  StatementDocumentData? _preview;
  Uint8List? _pdfBytes;
  String? _fileName;

  @override
  void initState() {
    super.initState();
    final range = StatementBuilder.resolvePreset(_preset);
    _startIst = range.startIst;
    _endIst = range.endIst;
    _loadData();
  }

  String _currentUserId() {
    try {
      return supa.Supabase.instance.client.auth.currentUser?.id ?? 'local';
    } catch (_) {
      return 'local';
    }
  }

  String _currentUserEmail() {
    try {
      return supa.Supabase.instance.client.auth.currentUser?.email ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ledgerId = ref.read(currentLedgerIdProvider);
      final repo = ref.read(repositoryProvider);
      final accounts = (await repo.getAvailableAccountsForLedger(ledgerId))
          .where((a) => !a.hidden)
          .toList();
      final accNameById = <int, String>{
        for (final a in accounts) a.id: a.name,
      };
      final rawRows =
          await repo.transactionsWithCategoryAll(ledgerId: ledgerId).first;

      final inputs = <StatementTxInput>[];
      for (final row in rawRows) {
        final tx = row.t;
        final amountMinor = (tx.amount.abs() * 100).round();
        final catName = row.category?.name ??
            (tx.type == 'income'
                ? 'Income'
                : tx.type == 'transfer'
                    ? 'Transfer'
                    : 'Expense');
        final tags = _includeTags
            ? (await repo.getTagsForTransaction(tx.id))
                .map((t) => t.name)
                .toList()
            : const <String>[];
        if (tx.type == 'transfer') {
          if (tx.accountId != null) {
            inputs.add(
              StatementTxInput(
                id: tx.id,
                accountId: tx.accountId!,
                accountName: accNameById[tx.accountId!] ?? 'Account',
                kind: StatementRowKind.transferOut,
                amountMinor: amountMinor,
                occurredAtUtc: tx.happenedAt.toUtc(),
                createdAtUtc: tx.happenedAt.toUtc(),
                categoryName: 'Transfer',
                note: tx.note,
                tags: tags,
              ),
            );
          }
          if (tx.toAccountId != null) {
            inputs.add(
              StatementTxInput(
                id: tx.id,
                accountId: tx.toAccountId!,
                accountName: accNameById[tx.toAccountId!] ?? 'Account',
                kind: StatementRowKind.transferIn,
                amountMinor: amountMinor,
                occurredAtUtc: tx.happenedAt.toUtc(),
                createdAtUtc: tx.happenedAt.toUtc(),
                categoryName: 'Transfer',
                note: tx.note,
                tags: tags,
              ),
            );
          }
        } else {
          final targetAccId = tx.accountId ?? 0;
          inputs.add(
            StatementTxInput(
              id: tx.id,
              accountId: targetAccId,
              accountName: accNameById[targetAccId] ?? 'Unassigned',
              kind: tx.type == 'income'
                  ? StatementRowKind.income
                  : StatementRowKind.expense,
              amountMinor: amountMinor,
              occurredAtUtc: tx.happenedAt.toUtc(),
              createdAtUtc: tx.happenedAt.toUtc(),
              categoryName: catName,
              note: tx.note,
              tags: tags,
            ),
          );
        }
      }

      var unsynced = 0;
      try {
        final database = ref.read(databaseProvider);
        final tombs = await database.select(database.syncTombstones).get();
        unsynced = tombs.length;
      } catch (_) {}

      if (!mounted) return;
      _accounts = accounts;
      _allInputs = inputs;
      _unsyncedCount = unsynced;
      _recomputePreview();
    } catch (e, st) {
      logger.error('Statement', 'Failed to load statement data', e, st);
      if (mounted) {
        setState(() {
          _error = 'Could not load account data for statement.';
          _loading = false;
        });
      }
    }
  }

  void _recomputePreview() {
    try {
      final isAll = _selectedAccountId == null;
      final selectedMap = <int, ({String name, int initialBalanceMinor})>{};
      if (isAll) {
        if (_accounts.isEmpty) {
          selectedMap[0] = (name: 'Unassigned', initialBalanceMinor: 0);
        } else {
          for (final a in _accounts) {
            selectedMap[a.id] = (
              name: a.name,
              initialBalanceMinor: (a.initialBalance * 100).round(),
            );
          }
          if (_allInputs.any((tx) => tx.accountId == 0)) {
            selectedMap[0] = (name: 'Unassigned', initialBalanceMinor: 0);
          }
        }
      } else {
        final acc = _accounts.firstWhere((a) => a.id == _selectedAccountId);
        selectedMap[acc.id] = (
          name: acc.name,
          initialBalanceMinor: (acc.initialBalance * 100).round(),
        );
      }

      final holderName = ref.read(displayNameProvider).trim();
      final doc = StatementBuilder.build(
        userId: _currentUserId(),
        holderName: holderName.isEmpty ? 'Account Holder' : holderName,
        holderEmail: _currentUserEmail(),
        currencyCode: ref.read(currentLedgerCurrencyProvider),
        isAllAccounts: isAll,
        accounts: selectedMap,
        allTransactions: _allInputs,
        options: StatementOptions(
          periodStartIst: _startIst,
          periodEndIst: _endIst,
          includeNotes: _includeNotes,
          includeTags: _includeTags,
          oldestFirst: _oldestFirst,
          filterKind: _filterKind,
        ),
        unsyncedCount: _unsyncedCount,
      );

      setState(() {
        _preview = doc;
        _error = null;
        _loading = false;
      });
    } on StatementVerificationException catch (e) {
      logger.error('Statement', 'Self-check failed', e);
      setState(() {
        _preview = null;
        _error = e.toString();
        _loading = false;
      });
    } catch (e, st) {
      logger.error('Statement', 'Preview calculation error', e, st);
      setState(() {
        _preview = null;
        _error = 'The statement could not be verified.';
        _loading = false;
      });
    }
  }

  Future<void> _pickCustomRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: _startIst, end: _endIst),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _preset = StatementPeriodPreset.custom;
      _startIst = DateTime.utc(
          picked.start.year, picked.start.month, picked.start.day);
      _endIst =
          DateTime.utc(picked.end.year, picked.end.month, picked.end.day);
    });
    _recomputePreview();
  }

  Future<void> _generatePdf() async {
    final doc = _preview;
    if (doc == null || _generating) return;
    setState(() {
      _generating = true;
      _cancelled = false;
      _error = null;
    });
    try {
      final regData =
          await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
      Uint8List? logoBytes;
      try {
        final logoData = await rootBundle.load('assets/brand/logo_mark.png');
        logoBytes = logoData.buffer.asUint8List();
      } catch (_) {}

      if (_cancelled || !mounted) return;

      final bytes = await StatementPdfGenerator.generate(
        data: doc,
        regularFontBytes: regData.buffer.asUint8List(),
        boldFontBytes: boldData.buffer.asUint8List(),
        logoBytes: logoBytes,
      );

      if (_cancelled || !mounted) return;

      final accountLabel = doc.isAllAccounts
          ? 'All_Accounts'
          : (doc.sections.isNotEmpty ? doc.sections.first.accountName : 'All');
      final name = StatementBuilder.buildFileName(
        accountLabel: accountLabel,
        startIst: doc.periodStartIst,
        endIst: doc.periodEndIst,
      );

      await StatementFileStore.saveTempPdf(
        userId: doc.userId,
        fileName: name,
        bytes: bytes,
      );

      if (!mounted) return;
      setState(() {
        _pdfBytes = bytes;
        _fileName = name;
        _generating = false;
      });
    } catch (e, st) {
      logger.error('Statement', 'PDF generation failed', e, st);
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = e is StatementVerificationException
            ? e.toString()
            : 'Could not generate PDF statement.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);

    if (_pdfBytes != null) {
      final name = _fileName ?? 'WaveTracker_Statement.pdf';
      return Scaffold(
        backgroundColor: t.bg,
        appBar: AppBar(
          backgroundColor: t.bg,
          foregroundColor: t.textPrimary,
          title: const Text('Statement Preview'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => setState(() => _pdfBytes = null),
          ),
          actions: [
            IconButton(
              tooltip: 'Share PDF',
              icon: const Icon(Icons.share_rounded),
              onPressed: () async {
                await SharePlus.instance.share(
                  ShareParams(
                    files: [
                      XFile.fromData(
                        _pdfBytes!,
                        mimeType: 'application/pdf',
                        name: name,
                      ),
                    ],
                  ),
                );
              },
            ),
            IconButton(
              tooltip: 'Regenerate',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _generatePdf,
            ),
          ],
        ),
        body: PdfPreview(
          build: (_) async => _pdfBytes!,
          pdfFileName: name,
          canChangeOrientation: false,
          canChangePageFormat: false,
          allowPrinting: true,
          allowSharing: true,
        ),
      );
    }

    final preview = _preview;
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        foregroundColor: t.textPrimary,
        title: const Text('Statement of Accounts'),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: t.positive))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_unsyncedCount > 0)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: t.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: t.border),
                    ),
                    child: Text(
                      '$_unsyncedCount changes are not synced yet. This statement uses the data on this device.',
                      style: TextStyle(color: t.textSecondary, fontSize: 12.5),
                    ),
                  ),
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: t.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 13,
                      ),
                    ),
                  ),
                _SectionCard(
                  t: t,
                  title: 'Options',
                  child: Column(
                    children: [
                      DropdownButtonFormField<int?>(
                        initialValue: _selectedAccountId,
                        dropdownColor: t.card,
                        decoration: const InputDecoration(labelText: 'Account'),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('All accounts'),
                          ),
                          for (final a in _accounts)
                            DropdownMenuItem<int?>(
                              value: a.id,
                              child: Text(a.name),
                            ),
                        ],
                        onChanged: (v) {
                          setState(() => _selectedAccountId = v);
                          _recomputePreview();
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<StatementPeriodPreset>(
                        initialValue: _preset,
                        dropdownColor: t.card,
                        decoration: const InputDecoration(labelText: 'Period'),
                        items: const [
                          DropdownMenuItem(
                            value: StatementPeriodPreset.thisMonth,
                            child: Text('This month'),
                          ),
                          DropdownMenuItem(
                            value: StatementPeriodPreset.lastMonth,
                            child: Text('Last month'),
                          ),
                          DropdownMenuItem(
                            value: StatementPeriodPreset.last3Months,
                            child: Text('Last 3 months'),
                          ),
                          DropdownMenuItem(
                            value: StatementPeriodPreset.thisFinancialYear,
                            child: Text('This financial year (Apr - Mar)'),
                          ),
                          DropdownMenuItem(
                            value: StatementPeriodPreset.lastFinancialYear,
                            child: Text('Last financial year (Apr - Mar)'),
                          ),
                          DropdownMenuItem(
                            value: StatementPeriodPreset.custom,
                            child: Text('Custom range'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          if (v == StatementPeriodPreset.custom) {
                            _pickCustomRange();
                            return;
                          }
                          final range = StatementBuilder.resolvePreset(v);
                          setState(() {
                            _preset = v;
                            _startIst = range.startIst;
                            _endIst = range.endIst;
                          });
                          _recomputePreview();
                        },
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${StatementBuilder.formatDate(_startIst)} to ${StatementBuilder.formatDate(_endIst)} (IST)',
                          style: TextStyle(
                            color: t.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<StatementRowKind?>(
                        initialValue: _filterKind,
                        dropdownColor: t.card,
                        decoration: const InputDecoration(labelText: 'Type'),
                        items: const [
                          DropdownMenuItem(value: null, child: Text('All')),
                          DropdownMenuItem(
                            value: StatementRowKind.income,
                            child: Text('Income'),
                          ),
                          DropdownMenuItem(
                            value: StatementRowKind.expense,
                            child: Text('Expense'),
                          ),
                          DropdownMenuItem(
                            value: StatementRowKind.transferIn,
                            child: Text('Transfer In'),
                          ),
                          DropdownMenuItem(
                            value: StatementRowKind.transferOut,
                            child: Text('Transfer Out'),
                          ),
                        ],
                        onChanged: (v) {
                          setState(() => _filterKind = v);
                          _recomputePreview();
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Include notes'),
                        value: _includeNotes,
                        onChanged: (v) {
                          setState(() => _includeNotes = v);
                          _recomputePreview();
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Include tags'),
                        value: _includeTags,
                        onChanged: (v) async {
                          setState(() => _includeTags = v);
                          await _loadData();
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Oldest first'),
                        value: _oldestFirst,
                        onChanged: (v) {
                          setState(() => _oldestFirst = v);
                          _recomputePreview();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (preview != null)
                  _SectionCard(
                    t: t,
                    title: 'Account Summary (Live Preview)',
                    child: Column(
                      children: [
                        _SummaryRow(
                          label: 'Opening Balance',
                          value: StatementBuilder.formatMinor(
                              preview.openingBalanceMinor),
                          color: t.textPrimary,
                        ),
                        if (preview.hasTransfers) ...[
                          _SummaryRow(
                            label: 'Income',
                            value: StatementBuilder.formatMinor(
                                preview.incomeMinor),
                            color: t.positive,
                          ),
                          _SummaryRow(
                            label: 'Transfers In',
                            value: StatementBuilder.formatMinor(
                                preview.transferInMinor),
                            color: t.textSecondary,
                          ),
                          _SummaryRow(
                            label: 'Expense',
                            value: StatementBuilder.formatMinor(
                                preview.expenseMinor),
                            color: Theme.of(context).colorScheme.error,
                          ),
                          _SummaryRow(
                            label: 'Transfers Out',
                            value: StatementBuilder.formatMinor(
                                preview.transferOutMinor),
                            color: t.textSecondary,
                          ),
                        ] else ...[
                          _SummaryRow(
                            label: 'Total Money In',
                            value: StatementBuilder.formatMinor(
                                preview.totalMoneyInMinor),
                            color: t.positive,
                          ),
                          _SummaryRow(
                            label: 'Total Money Out',
                            value: StatementBuilder.formatMinor(
                                preview.totalMoneyOutMinor),
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ],
                        Divider(color: t.border),
                        _SummaryRow(
                          label: 'Closing Balance',
                          value: StatementBuilder.formatMinor(
                              preview.closingBalanceMinor),
                          color: t.textPrimary,
                          bold: true,
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${preview.totalRowCount} transaction(s)  ·  ID ${preview.statementId}',
                            style: TextStyle(
                              color: t.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                if (_generating) ...[
                  LinearProgressIndicator(color: t.positive),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _cancelled = true;
                      _generating = false;
                    }),
                    child: const Text('Cancel'),
                  ),
                ] else
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: t.positive,
                      foregroundColor: Colors.black,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: preview == null ? null : _generatePdf,
                    icon: const Icon(Icons.picture_as_pdf_rounded),
                    label: const Text(
                      'Generate PDF Statement',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.t,
    required this.title,
    required this.child,
  });

  final BeeThemeTokens t;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: t.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    required this.color,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: t.textSecondary,
              fontSize: 13.5,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 13.5,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
