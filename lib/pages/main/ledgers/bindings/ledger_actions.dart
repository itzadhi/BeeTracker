part of '../../ledgers_page_new.dart';

mixin _LedgerActions on ConsumerState<LedgersPageNew> {
  bool get _isRestoring;
  set _isRestoring(bool value);

  /// Handle local ledger tap - switch ledger or show conflict dialog
  Future<void> _handleLocalLedgerTap(LedgerDisplayItem ledger) async {
    // Get sync status
    final syncStatusAsync = ref.read(syncStatusProvider(ledger.id));
    final syncStatus = syncStatusAsync.valueOrNull;

    // Check for conflicts
    if (syncStatus?.diff == SyncDiff.different) {
      // Show conflict resolution dialog
      await _showConflictResolutionDialog(context, ledger);
      return;
    }

    // Switch ledger normally
    ref.read(currentLedgerIdProvider.notifier).state = ledger.id;
    // Clear cached transaction data to ensure refresh after switch
    ref.invalidate(cachedTransactionsWithCategoryProvider);
    showBeeToast(
        context,
        AppLocalizations.of(context)
            .ledgersSwitched(translateLedgerName(context, ledger.name)));
  }

  /// Handle remote ledger tap - download
  Future<void> _handleRemoteLedgerTap(
      BuildContext _, LedgerDisplayItem ledger) async {
    final confirmed = await _confirmLedger(
      context,
      title: AppLocalizations.of(context).ledgersDownloadTitle,
      message: AppLocalizations.of(context)
          .ledgersDownloadMessage(translateLedgerName(context, ledger.name)),
    );

    if (confirmed != true || !mounted) return;

    try {
      showBeeToast(context, AppLocalizations.of(context).ledgersDownloading,
          tone: BeeTone.busy);

      final syncService = ref.read(syncServiceProvider);
      if (syncService is SyncEngine) {
        // BeeCount Cloud path (sync_changes incremental log model):
        // 1) syncLedgersFromServer inserts ledger rows into local Drift
        // 2) replayAllChanges re-pulls the entire sync_changes log from cursor=0 and applies idempotently,
        //    attaching historical tx/account/category/tag to the newly inserted ledger.
        //
        // Does not use `_fullPull` (full JSON download) -- that's for S3/WebDAV; BeeCount
        // Cloud's model is sync_changes, and all restores should use this log. apply is
        // idempotent via entity_sync_id upsert, so replaying does not create duplicates.
        await syncService.syncLedgersFromServer();
        await syncService.replayAllChanges();
      } else if (syncService is TransactionsSyncManager) {
        // Old Supabase path
        await syncService.downloadRemoteLedger(
          name: ledger.name,
          currency: ledger.currency,
          remotePath: 'ledger_${ledger.id}.json',
        );
      } else {
        throw Exception('Cloud sync not available');
      }

      if (!mounted) return;

      // Refresh list and sync status
      ref.read(ledgerListRefreshProvider.notifier).state++;
      ref.read(statsRefreshProvider.notifier).state++;
      ref.read(syncStatusRefreshProvider.notifier).state++;

      showBeeToast(
          context,
          AppLocalizations.of(context).ledgersDownloadSuccess(
              translateLedgerName(context, ledger.name)),
          tone: BeeTone.success);
    } catch (e) {
      if (!mounted) return;
      await _ledgerError(
        context,
        title: AppLocalizations.of(context).commonFailed,
        message: '$e',
      );
    }
  }

  /// Show local ledger action menu
  Future<void> _showLocalLedgerActions(BuildContext _, LedgerDisplayItem ledger,
      {String? initialAction}) async {
    final isOwner = ledger.myRole == 'owner';
    final isBeeCountCloud =
        ref.read(activeCloudConfigProvider).valueOrNull?.type ==
            CloudBackendType.beecountCloud;
    final l = AppLocalizations.of(context);
    final action = initialAction ??
        await showBeeDialog<String>(context,
            title: l.ledgersActions,
            child: BeeLedgerActions(
                name: translateLedgerName(context, ledger.name),
                subtitle:
                    '${ledger.currency} · ${l.ledgersRecords('${ledger.transactionCount}')}',
                shared: ledger.isShared,
                details: Text('ID: ${ledger.id}',
                    style: TextStyle(
                        fontSize: 11, color: Theme.of(context).hintColor)),
                actions: [
                  if (isOwner)
                    BeeAction(
                        id: 'edit',
                        label: l.ledgersEdit,
                        icon: const BeeLineIcon('Pencil')),
                  BeeAction(
                      id: 'budget',
                      label: l.budgetManagement,
                      icon: const BeeLineIcon('ChartPie')),
                  if (isBeeCountCloud) ...[
                    BeeAction(
                        id: 'members',
                        label: l.sharedMembersPageTitle +
                            (ledger.isShared ? ' (${ledger.memberCount})' : ''),
                        icon: const BeeLineIcon('Users')),
                    if (ledger.isShared)
                      BeeAction(
                          id: 'memberStats',
                          label: l.sharedMembersStatsTitle,
                          icon: const BeeLineIcon('ChartNoAxesCombined')),
                  ],
                  if (isOwner)
                    BeeAction(
                        id: 'clear',
                        label: l.ledgersClear,
                        icon: const BeeLineIcon('ListX'),
                        danger: true),
                  // Local copy removal remains available to editors as in the original.
                  BeeAction(
                      id: 'deleteLocal',
                      label: l.ledgersDeleteLocal,
                      icon: const BeeLineIcon('FolderMinus'),
                      danger: true),
                  if (isOwner)
                    BeeAction(
                        id: 'delete',
                        label: l.ledgersDelete,
                        icon: const BeeLineIcon('Trash2'),
                        danger: true),
                ],
                onSelected: (id) => Navigator.pop(context, id)));

    if (!mounted) return;

    if (action == 'edit') {
      await _handleEditLedger(context, ledger);
    } else if (action == 'budget') {
      // Switch to the long-pressed ledger (BudgetPage watches currentLedger internally, does not take ledgerId parameter) and push. Semantically, "from ledger list -> long press A -> budget management" naturally switches to A.
      if (ref.read(currentLedgerIdProvider) != ledger.id) {
        ref.read(currentLedgerIdProvider.notifier).state = ledger.id;
        ref.invalidate(currentLedgerProvider);
      }
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const BudgetPage()),
        );
      }
    } else if (action == 'members') {
      // Jump to member management — requires ledger.syncId (server external_id). Local-only ledgers (without syncId, never synced) have no concept of members; prompt the user to create a cloud account first.
      final row = await ref.read(repositoryProvider).getLedgerById(ledger.id);
      final syncId = row?.syncId;
      if (syncId == null || syncId.isEmpty) {
        if (mounted) {
          showBeeToast(
              context, AppLocalizations.of(context).sharedRequiresCloudSync,
              tone: BeeTone.warning);
        }
        return;
      }
      if (mounted) {
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => MemberListPage(
            ledgerExternalId: syncId,
            ledgerName: ledger.name,
          ),
        ));
      }
    } else if (action == 'memberStats') {
      // Same source as member management: get ledger.syncId then jump to MemberStatsPage.
      final row = await ref.read(repositoryProvider).getLedgerById(ledger.id);
      final syncId = row?.syncId;
      if (syncId == null || syncId.isEmpty) {
        if (mounted) {
          showBeeToast(
              context, AppLocalizations.of(context).sharedRequiresCloudSync,
              tone: BeeTone.warning);
        }
        return;
      }
      if (mounted) {
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => MemberStatsPage(
            ledgerExternalId: syncId,
            ledgerName: ledger.name,
          ),
        ));
      }
    } else if (action == 'clear') {
      await _handleClearLedger(context, ledger);
    } else if (action == 'deleteLocal') {
      await _handleDeleteLocalLedgerOnly(context, ledger);
    } else if (action == 'delete') {
      await _handleDeleteLocalLedger(context, ledger);
    }
  }

  /// 显示远程账本操作菜单
  Future<void> _showRemoteLedgerActions(
      BuildContext _, LedgerDisplayItem ledger) async {
    final l = AppLocalizations.of(context);
    final action = await showBeeDialog<String>(context,
        title: l.ledgersActions,
        child: BeeLedgerActions(
            name: translateLedgerName(context, ledger.name),
            subtitle: '${l.ledgersRemote} · ${ledger.currency}',
            details: Text(
                '${l.ledgersRecords('${ledger.transactionCount}')} · ${DateFormat('yyyy-MM-dd HH:mm').format(ledger.lastUpdated.toLocal())}'),
            actions: [
              BeeAction(
                  id: 'download',
                  label: l.ledgersDownload,
                  icon: const BeeLineIcon('CloudDownload')),
              BeeAction(
                  id: 'delete',
                  label: l.ledgersDeleteRemote,
                  icon: const BeeLineIcon('Trash2'),
                  danger: true),
            ],
            onSelected: (id) => Navigator.pop(context, id)));

    if (!mounted) return;

    if (action == 'download') {
      await _handleRemoteLedgerTap(context, ledger);
    } else if (action == 'delete') {
      await _handleDeleteRemoteLedger(context, ledger);
    }
  }

  /// Edit ledger
  Future<void> _handleEditLedger(
      BuildContext _, LedgerDisplayItem ledger) async {
    try {
      final repo = ref.read(repositoryProvider);
      final ledgerData = await repo.getLedgerById(ledger.id);

      if (ledgerData == null || !mounted) return;

      final result = await _showLedgerEditorDialog(
        context,
        title: AppLocalizations.of(context).ledgersEdit,
        initialName: ledgerData.name,
        initialCurrency: ledgerData.currency,
        initialMonthStartDay: ledgerData.monthStartDay,
      );

      if (result == null || !mounted) return;

      // v30 Base currency change: stock transactions' nativeAmount snapshot is calculated based on old base currency, needs full recalculation.
      final currencyChanged =
          result.currency.toUpperCase() != ledgerData.currency.toUpperCase();
      if (currencyChanged) {
        final stats = await repo.getLedgerStats(ledgerId: ledger.id);
        final txCount = stats.transactionCount;
        // Use State's mounted/context: passed context may be destroyed along with the edit entry popup.
        if (!mounted) return;
        final l10n = AppLocalizations.of(context);
        final confirmed = await showBeeConfirm(context,
            title: l10n.ledgerBaseCurrencyLabel,
            message:
                '${l10n.ledgerCurrencyChangeRecalcHint}\n${l10n.recalcSyncCountHint(txCount)}',
            cancelLabel: l10n.commonCancel,
            confirmLabel: l10n.commonConfirm);

        if (confirmed != true) return;
      }

      final editedName = result.name.trim();
      final name = editedName == ledgerData.name ? null : editedName;
      final day = result.monthStartDay == ledgerData.monthStartDay
          ? null
          : result.monthStartDay;
      if (currencyChanged) {
        // Force pull exchange rates with "new main currency as base" first.
        final foreign = await repo.getLedgerForeignCurrencies(ledger.id);
        if (!mounted) return;
        await refreshExchangeRatesFromUi(ref,
            force: true,
            newLedgerBase: result.currency,
            extraQuotes: {...foreign, ledgerData.currency.toUpperCase()});
        final n = await repo.updateLedgerAndRecalculateAmounts(
          id: ledger.id,
          currency: result.currency,
          name: name,
          monthStartDay: day,
        );
        if (mounted && n > 0) {
          showBeeToast(
              context, AppLocalizations.of(context).recalcForeignTxDone(n),
              tone: BeeTone.success);
        }
      } else {
        await repo.updateLedger(id: ledger.id, name: name, monthStartDay: day);
      }
      if (!mounted) return;

      // Refresh signal must be sent before sync.
      ref.read(ledgerListRefreshProvider.notifier).state++;
      // currentLedgerProvider is already a StreamProvider.
      ref.invalidate(currentLedgerProvider);
      ref.read(statsRefreshProvider.notifier).state++;
      ref.read(budgetRefreshProvider.notifier).state++;

      // Trigger sync after modifying ledger metadata to update cloud.
      try {
        await PostProcessor.sync(ref, ledgerId: ledger.id);
      } catch (e) {
        logger.warning('LedgersPage', 'Sync failed after modifying ledger metadata: $e');
      }

      // Start day affects the current ledger widget's monthly stats.
      if (mounted && ledger.id == ref.read(currentLedgerIdProvider)) {
        await updateAppWidget(ref);
      }
    } catch (e) {
      if (!mounted) return;
      await _ledgerError(context,
          title: AppLocalizations.of(context).commonFailed, message: '$e');
    }
  }

  /// Precisely clean up physical attachment files associated with the ledger after clearing/deleting (best-effort).
  /// Clearing and deleting use batch SQL row deletion; caller collects and passes fileName before deletion.
  /// Reference count deletion: other ledgers/transactions referencing the same fileName won't be deleted.
  Future<void> _cleanupLedgerAttachmentFiles(List<String> fileNames) async {
    if (fileNames.isEmpty) return;
    try {
      await ref
          .read(attachmentServiceProvider)
          .deletePhysicalFilesIfUnreferenced(fileNames);
    } catch (e) {
      logger.warning('ledger', 'Failed to clean up ledger attachment files (ignored): $e');
    }
  }

  /// Clear ledger (delete all transactions, keep ledger)
  Future<void> _handleClearLedger(
      BuildContext _, LedgerDisplayItem ledger) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _confirmLedger(
      context,
      danger: true,
      title: l10n.ledgersClearTitle,
      message:
          l10n.ledgersClearMessage(translateLedgerName(context, ledger.name)),
    );

    if (confirmed != true || !mounted) return;

    try {
      final repo = ref.read(repositoryProvider);

      // Collect ledger attachment fileNames before deleting transactions
      final attachmentFiles =
          await repo.getAttachmentFileNamesByLedger(ledger.id);
      // Delete all transactions of this ledger
      await repo.clearLedgerTransactions(ledger.id);
      // Precisely clean up physical files of these attachments
      await _cleanupLedgerAttachmentFiles(attachmentFiles);

      if (!mounted) return;

      // Clear cached transaction data
      ref.read(cachedTransactionsProvider.notifier).state = null;

      // Trigger sync status refresh
      await PostProcessor.sync(ref, ledgerId: ledger.id);
      if (!mounted) return;

      ref.read(ledgerListRefreshProvider.notifier).state++;
      ref.read(statsRefreshProvider.notifier).state++;

      showBeeToast(context, l10n.ledgersClearSuccess, tone: BeeTone.success);
    } catch (e) {
      if (!mounted) return;
      await _ledgerError(
        context,
        title: l10n.commonFailed,
        message: '$e',
      );
    }
  }

  /// Delete local ledger only (keep cloud backup)
  Future<void> _handleDeleteLocalLedgerOnly(
      BuildContext _, LedgerDisplayItem ledger) async {
    final l10n = AppLocalizations.of(context);

    final repo = ref.read(repositoryProvider);
    final allLedgers = await repo.getAllLedgers();
    if (!mounted) return;

    final confirmed = await _confirmLedger(
      context,
      danger: true,
      title: l10n.ledgersDeleteLocalTitle,
      message: l10n
          .ledgersDeleteLocalMessage(translateLedgerName(context, ledger.name)),
    );

    if (confirmed != true || !mounted) return;

    try {
      final current = ref.read(currentLedgerIdProvider);

      // If deleting current ledger, switch to another if available; otherwise let currentLedger be null
      if (current == ledger.id) {
        final remainAfterDelete =
            allLedgers.where((l) => l.id != ledger.id).toList();
        if (remainAfterDelete.isNotEmpty) {
          ref.read(currentLedgerIdProvider.notifier).state =
              remainAfterDelete.first.id;
        }
      }

      // Collect attachment fileNames before deleting ledger
      final attachmentFiles =
          await repo.getAttachmentFileNamesByLedger(ledger.id);
      // Delete local ledger only, do not delete cloud backup
      await repo.deleteLedger(ledger.id, recordCloudDeletion: false);
      await _cleanupLedgerAttachmentFiles(attachmentFiles);

      if (!mounted) return;

      // currentLedgerProvider is already a StreamProvider.
      ref.invalidate(currentLedgerProvider);
      ref.read(ledgerListRefreshProvider.notifier).state++;
      ref.read(statsRefreshProvider.notifier).state++;

      showBeeToast(context, l10n.ledgersDeleteLocalSuccess,
          tone: BeeTone.success);
    } catch (e) {
      if (!mounted) return;
      await _ledgerError(
        context,
        title: l10n.commonFailed,
        message: '$e',
      );
    }
  }

  /// Delete local ledger
  Future<void> _handleDeleteLocalLedger(
      BuildContext _, LedgerDisplayItem ledger) async {
    final l10n = AppLocalizations.of(context);

    final repo = ref.read(repositoryProvider);
    final allLedgers = await repo.getAllLedgers();
    if (!mounted) return;

    final confirmed = await _confirmLedger(
      context,
      danger: true,
      title: l10n.ledgersDeleteConfirm,
      message: l10n.ledgersDeleteMessage,
    );

    if (confirmed != true || !mounted) return;

    try {
      final sync = ref.read(syncServiceProvider);
      final current = ref.read(currentLedgerIdProvider);
      final deletedLedgerId = ledger.id;

      // If deleting current ledger, switch to another if available
      if (current == deletedLedgerId) {
        final remainAfterDelete =
            allLedgers.where((l) => l.id != deletedLedgerId).toList();
        if (remainAfterDelete.isNotEmpty) {
          ref.read(currentLedgerIdProvider.notifier).state =
              remainAfterDelete.first.id;
        }
      }

      // Call deleteRemoteBackup first
      try {
        await sync.deleteRemoteBackup(ledgerId: deletedLedgerId);
      } catch (e) {
        logger.warning('ledger', 'Failed to delete cloud backup (ignored): $e');
      }

      // Delete local ledger
      // Collect attachment fileNames before deleting ledger
      final attachmentFiles =
          await repo.getAttachmentFileNamesByLedger(deletedLedgerId);
      await repo.deleteLedger(deletedLedgerId);
      await _cleanupLedgerAttachmentFiles(attachmentFiles);

      // Explicitly trigger sync for deleted ledger
      // ignore: unawaited_futures
      PostProcessor.sync(ref, ledgerId: deletedLedgerId);

      if (!mounted) return;

      // Explicitly invalidate currentLedgerProvider
      ref.invalidate(currentLedgerProvider);
      ref.read(ledgerListRefreshProvider.notifier).state++;
      ref.read(statsRefreshProvider.notifier).state++;

      showBeeToast(context, AppLocalizations.of(context).ledgersDeleted,
          tone: BeeTone.success);
    } catch (e) {
      if (!mounted) return;
      await _ledgerError(
        context,
        title: AppLocalizations.of(context).ledgersDeleteFailed,
        message: '$e',
      );
    }
  }

  /// Delete remote ledger
  Future<void> _handleDeleteRemoteLedger(
      BuildContext _, LedgerDisplayItem ledger) async {
    final confirmed = await _confirmLedger(
      context,
      danger: true,
      title: AppLocalizations.of(context).ledgersDeleteRemoteConfirm,
      message: AppLocalizations.of(context).ledgersDeleteRemoteMessage(
          translateLedgerName(context, ledger.name)),
    );

    if (confirmed != true || !mounted) return;

    try {
      showBeeToast(context, AppLocalizations.of(context).ledgersDeleting,
          tone: BeeTone.busy);

      final syncService = ref.read(syncServiceProvider);
      if (syncService is! TransactionsSyncManager) {
        throw Exception('Cloud sync not available');
      }

      await syncService.deleteRemoteLedger(
          remotePath: 'ledger_${ledger.id}.json');

      if (!mounted) return;

      ref.read(ledgerListRefreshProvider.notifier).state++;

      showBeeToast(
          context, AppLocalizations.of(context).ledgersDeleteRemoteSuccess,
          tone: BeeTone.success);
    } catch (e) {
      if (!mounted) return;
      await _ledgerError(
        context,
        title: AppLocalizations.of(context).commonFailed,
        message: '$e',
      );
    }
  }

  /// Batch restore all remote ledgers
  Future<void> _handleBatchRestore(BuildContext _) async {
    // Get remote ledger count
    final remoteLedgersAsync = ref.read(remoteLedgersProvider);
    final remoteLedgers = remoteLedgersAsync.value ?? [];

    final confirmed = await _confirmLedger(
      context,
      title: AppLocalizations.of(context).ledgersRestoreAllTitle,
      message: AppLocalizations.of(context)
          .ledgersRestoreAllMessage(remoteLedgers.length),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isRestoring = true);

    try {
      showBeeToast(context, AppLocalizations.of(context).ledgersRestoring,
          tone: BeeTone.busy);

      final syncService = ref.read(syncServiceProvider);
      int success = 0;
      int failed = 0;
      if (syncService is SyncEngine) {
        // BeeCount Cloud batch (sync_changes log model):
        await syncService.syncLedgersFromServer();
        try {
          await syncService.replayAllChanges();
          success = remoteLedgers.length;
        } catch (e, st) {
          logger.warning('LedgersPage', 'Failed to batch restore remote ledgers: $e', st);
          failed = remoteLedgers.length;
        }
      } else if (syncService is TransactionsSyncManager) {
        final result = await syncService.restoreAllRemoteLedgers();
        success = result.success;
        failed = result.failed;
      } else {
        throw Exception('Cloud sync not available');
      }

      if (!mounted) return;

      setState(() => _isRestoring = false);

      // Refresh list and sync status
      ref.read(ledgerListRefreshProvider.notifier).state++;
      ref.read(statsRefreshProvider.notifier).state++;
      ref.read(syncStatusRefreshProvider.notifier).state++;

      // Show result
      await _ledgerInfo(
        context,
        title: AppLocalizations.of(context).ledgersRestoreComplete,
        message: AppLocalizations.of(context).ledgersRestoreResult(
          success,
          failed,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isRestoring = false);

      await _ledgerError(
        context,
        title: AppLocalizations.of(context).commonFailed,
        message: '$e',
      );
    }
  }

  /// Show create ledger dialog
  Future<void> _showCreateLedgerDialog(BuildContext _) async {
    final result = await _showLedgerEditorDialog(
      context,
      title: AppLocalizations.of(context).ledgersNew,
    );

    if (result == null || !mounted) return;

    try {
      final repo = ref.read(repositoryProvider);
      final newLedgerId =
          await ref.read(databaseProvider).transaction(() async {
        final id = await repo.createLedger(
            name: result.name.trim(), currency: result.currency);
        if (result.monthStartDay != 1) {
          await repo.updateLedger(id: id, monthStartDay: result.monthStartDay);
        }
        return id;
      });

      // Empty ledger scenario
      if (!mounted) return;
      final currentLedger = await ref.read(currentLedgerProvider.future);
      if (currentLedger == null) {
        ref.read(currentLedgerIdProvider.notifier).state = newLedgerId;
        ref.invalidate(currentLedgerProvider);
      }

      ref.read(ledgerListRefreshProvider.notifier).state++;

      // Explicitly trigger sync for new ledger
      // ignore: unawaited_futures
      PostProcessor.sync(ref, ledgerId: newLedgerId);

      if (!mounted) return;
      showBeeToast(context, 'Ledger created successfully', tone: BeeTone.success);
    } catch (e) {
      if (!mounted) return;
      showBeeToast(context, 'Creation failed: ${e.toString()}', tone: BeeTone.error);
    }
  }

  Future<({String name, String currency, int monthStartDay})?>
      _showLedgerEditorDialog(BuildContext _,
          {String? title,
          String? initialName,
          String? initialCurrency,
          int? initialMonthStartDay}) {
    FocusManager.instance.primaryFocus?.unfocus();
    return showDialog<({String name, String currency, int monthStartDay})>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: .26),
        builder: (_) => _LedgerEditorDialog(
            title: title,
            name: initialName ?? '',
            currency: initialCurrency ?? 'INR',
            day: initialMonthStartDay ?? 1));
  }

  /// Show conflict resolution dialog
  Future<void> _showConflictResolutionDialog(
      BuildContext _, LedgerDisplayItem ledger) async {
    final l10n = AppLocalizations.of(context);
    final syncService = ref.read(syncServiceProvider);

    // Get sync status details
    final syncStatus = await syncService.getStatus(ledgerId: ledger.id);

    if (!mounted) return;

    final DateFormat dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

    var isProcessing = false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (stateContext, setState) {
            return BeeDialog(
              showClose: !isProcessing,
              title: Row(
                children: [
                  const Icon(Icons.warning, color: Colors.red, size: 28),
                  const SizedBox(width: 12),
                  Expanded(child: Text(l10n.ledgersConflictTitle)),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.ledgersConflictMessage,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 16),

                    // Local info
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: BeeCardTheme.of(context).soft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.ledgersConflictLocalInfo(
                                syncStatus.localCount),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.ledgersConflictLocalFingerprint(
                              syncStatus.localFingerprint.substring(
                                  0,
                                  syncStatus.localFingerprint.length
                                      .clamp(0, 8)),
                            ),
                            style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).hintColor),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Cloud info
                    if (syncStatus.cloudFingerprint != null &&
                        syncStatus.cloudExportedAt != null)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: BeeCardTheme.of(context).soft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.ledgersConflictRemoteInfo(
                                  syncStatus.cloudCount ?? 0),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              l10n.ledgersConflictRemoteUpdated(
                                dateFormat.format(
                                    syncStatus.cloudExportedAt!.toLocal()),
                              ),
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).hintColor),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              l10n.ledgersConflictRemoteFingerprint(
                                syncStatus.cloudFingerprint!.substring(
                                    0,
                                    syncStatus.cloudFingerprint!.length
                                        .clamp(0, 8)),
                              ),
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).hintColor),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                if (isProcessing)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else ...[
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text(l10n.commonCancel),
                  ),
                  TextButton(
                    onPressed: () async {
                      setState(() => isProcessing = true);
                      try {
                        showBeeToast(context, l10n.ledgersConflictDownloading,
                            tone: BeeTone.busy);
                        final result =
                            await syncService.downloadAndRestoreToCurrentLedger(
                          ledgerId: ledger.id,
                        );

                        if (stateContext.mounted) {
                          Navigator.pop(dialogContext);
                        }

                        if (!mounted) return;

                        // 下载完成后，触发刷新状态和账本列表
                        await PostProcessor.sync(ref, ledgerId: ledger.id);
                        if (!mounted) return;

                        // 刷新统计
                        ref.read(statsRefreshProvider.notifier).state++;

                        showBeeToast(
                            context,
                            l10n.ledgersConflictDownloadSuccess(
                                result.inserted),
                            tone: BeeTone.success);
                      } catch (e) {
                        if (stateContext.mounted) {
                          setState(() => isProcessing = false);
                          await _ledgerError(
                            stateContext,
                            title: l10n.commonFailed,
                            message: '$e',
                          );
                        }
                      }
                    },
                    child: Text(l10n.ledgersConflictDownload),
                  ),
                  FilledButton(
                    onPressed: () async {
                      setState(() => isProcessing = true);
                      try {
                        showBeeToast(context, l10n.ledgersConflictUploading,
                            tone: BeeTone.busy);
                        await syncService.uploadCurrentLedger(
                            ledgerId: ledger.id);

                        if (stateContext.mounted) {
                          Navigator.pop(dialogContext);
                        }

                        if (!mounted) return;

                        // Refresh list and sync status
                        ref.read(ledgerListRefreshProvider.notifier).state++;
                        ref.read(syncStatusRefreshProvider.notifier).state++;

                        showBeeToast(context, l10n.ledgersConflictUploadSuccess,
                            tone: BeeTone.success);
                      } catch (e) {
                        if (stateContext.mounted) {
                          setState(() => isProcessing = false);
                          await _ledgerError(
                            stateContext,
                            title: l10n.commonFailed,
                            message: '$e',
                          );
                        }
                      }
                    },
                    child: Text(l10n.ledgersConflictUpload),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Future<bool> _confirmLedger(BuildContext _,
      {required String title, required String message, bool danger = false}) {
    final l = AppLocalizations.of(context);
    return showBeeConfirm(context,
        title: title,
        message: message.replaceAll(r'\n', '\n'),
        confirmLabel: l.commonConfirm,
        cancelLabel: l.commonCancel,
        danger: danger);
  }

  Future<void> _ledgerError(BuildContext _,
          {required String title, required String message}) async =>
      showBeeDialog<void>(context,
          title: title,
          child: Text(message.replaceAll(r'\n', '\n')),
          actions: [
            BeeButton(
                label: AppLocalizations.of(context).commonOk,
                onPressed: () => Navigator.pop(context))
          ]);
  Future<void> _ledgerInfo(BuildContext _,
          {required String title, required String message}) async =>
      showBeeDialog<void>(context,
          title: title,
          child: Text(message.replaceAll(r'\n', '\n')),
          actions: [
            BeeButton(
                label: AppLocalizations.of(context).commonOk,
                onPressed: () => Navigator.pop(context))
          ]);
}

// The route owns its controller: disposal follows actual unmount rather than a
// timer racing the route transition or system keyboard animation.
class _LedgerEditorDialog extends StatefulWidget {
  const _LedgerEditorDialog(
      {this.title,
      required this.name,
      required this.currency,
      required this.day});
  final String? title;
  final String name, currency;
  final int day;
  @override
  State<_LedgerEditorDialog> createState() => _LedgerEditorDialogState();
}

class _LedgerEditorDialogState extends State<_LedgerEditorDialog> {
  late final controller = TextEditingController(text: widget.name);
  late String currency = widget.currency;
  late int day = widget.day;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return BeeDialog(
        title: Text(widget.title ?? l.ledgersEdit),
        content: BeeLedgerEditorForm(
            nameController: controller,
            nameLabel: l.ledgersName,
            currencyLabel: l.ledgerBaseCurrencyLabel,
            currency: displayCurrency(currency, context),
            periodLabel: l.ledgersMonthStartDay,
            period: day == 1
                ? l.ledgersMonthStartDayNatural
                : l.ledgersMonthStartDayValue(day),
            onCurrency: () async {
              final code = await showCurrencyPickerSheet(context,
                  selected: currency,
                  primaryColor: Theme.of(context).colorScheme.primary,
                  title: l.ledgersSelectCurrency);
              if (mounted && code != null) setState(() => currency = code);
            },
            onPeriod: () async {
              final selected = await showBeeSheet<int>(context,
                  title: l.ledgersMonthStartDay,
                  child: SingleChildScrollView(
                      child: BeeMonthStartDayGrid(
                          value: day,
                          hint: l.ledgersMonthStartDayHint,
                          onSelected: (day) => Navigator.pop(context, day))));
              if (mounted && selected != null) setState(() => day = selected);
            }),
        actions: [
          BeeButton(
              label: l.commonCancel,
              kind: BeeButtonKind.secondary,
              onPressed: () => Navigator.pop(context)),
          ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (_, value, __) => BeeButton(
                  label: widget.title == l.ledgersNew
                      ? l.ledgersCreate
                      : l.commonSave,
                  onPressed: value.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(context, (
                            name: value.text.trim(),
                            currency: currency,
                            monthStartDay: day
                          ))))
        ]);
  }
}
