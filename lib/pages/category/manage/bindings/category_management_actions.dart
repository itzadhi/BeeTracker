part of '../../category_manage_page.dart';

mixin _CategoryManagementActions on ConsumerState<CategoryManagePage> {
  TabController get _tabController;

  void _addCategory({String? kind}) async {
    final categoryKind =
        kind ?? (_tabController.index == 0 ? 'expense' : 'income');
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CategoryEditPage(kind: categoryKind),
      ),
    );
    // No manual refresh needed, Repository layer handles it automatically
  }

  /// Build stylized more menu
  Widget _buildMoreMenu(
          BuildContext context, AppLocalizations l10n, Color primaryColor,
          {bool guide = false}) =>
      guide
          ? BeeMenuRow(
              title: l10n.v4CategoryToolsTitle,
              subtitle: l10n.v4CategoryToolsHint,
              leading: const BeeLineIcon('Settings2', size: 21),
              onTap: _showCategoryTools)
          : BeeIconButton(
              label: l10n.commonMore,
              icon: const BeeLineIcon('Settings2', size: 21),
              onPressed: _showCategoryTools);

  Future<void> _showCategoryTools() async {
    final l = AppLocalizations.of(context);
    final choice = await showBeeDialog<String>(context,
        title: l.v4CategoryToolsTitle,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(l.categoryReorderTip,
              style:
                  TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          const SizedBox(height: 12),
          BeeActionMenu(actions: [
            BeeAction(
                id: 'share',
                label: l.categoryShare,
                icon: const BeeLineIcon('Share2')),
            BeeAction(
                id: 'add',
                label: l.categoryNew,
                icon: const BeeLineIcon('Plus')),
            BeeAction(
                id: 'import',
                label: l.categoryImport,
                icon: const BeeLineIcon('Download')),
            BeeAction(
                id: 'generate_default',
                label: l.categoryGenerateDefault,
                icon: const BeeLineIcon('Sparkles')),
            BeeAction(
                id: 'clear_unused',
                label: l.categoryClearUnused,
                icon: const BeeLineIcon('Trash2'),
                danger: true),
          ], onSelected: (id) => Navigator.pop(context, id)),
        ]));
    if (!mounted) return;
    switch (choice) {
      case 'share':
        await _shareCategories();
        break;
      case 'add':
        _addCategory();
        break;
      case 'import':
        await _importCategories();
        break;
      case 'generate_default':
        await _generateDefaultCategories();
        break;
      case 'clear_unused':
        await _clearUnusedCategories();
        break;
    }
  }

  Future<void> _generateDefaultCategories() async {
    final l10n = AppLocalizations.of(context);
    final kind = _tabController.index == 0 ? 'expense' : 'income';
    final kindName =
        kind == 'expense' ? l10n.categoryExpense : l10n.categoryIncome;
    final useHierarchical = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        var selectedMode = false;
        return StatefulBuilder(
          builder: (context, setDialogState) => BeeDialog(
            title: Text('${l10n.categoryGenerateDefault} · $kindName'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                BeeRadioTile<bool>(
                  value: false,
                  groupValue: selectedMode,
                  label: l10n.categoryGenerateDefaultFlat,
                  onChanged: (value) =>
                      setDialogState(() => selectedMode = value),
                ),
                BeeRadioTile<bool>(
                  value: true,
                  groupValue: selectedMode,
                  label: l10n.categoryGenerateDefaultHierarchical,
                  onChanged: (value) =>
                      setDialogState(() => selectedMode = value),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    l10n.categoryGenerateDefaultHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            actions: [
              BeeButton(
                  label: l10n.commonCancel,
                  kind: BeeButtonKind.secondary,
                  onPressed: () => Navigator.pop(dialogContext)),
              BeeButton(
                  label: l10n.commonConfirm,
                  onPressed: () => Navigator.pop(dialogContext, selectedMode)),
            ],
          ),
        );
      },
    );
    if (useHierarchical == null || !mounted) return;

    try {
      final createdCount = await SeedService.addDefaultCategories(
        repository: ref.read(repositoryProvider),
        l10n: l10n,
        kind: kind,
        hierarchical: useHierarchical,
      );
      if (!mounted) return;
      if (createdCount == 0) {
        showBeeToast(context, l10n.categoryGenerateDefaultNoChanges);
        return;
      }

      final activeLedgerId = ref.read(currentLedgerIdProvider);
      if (activeLedgerId > 0) {
        unawaited(PostProcessor.sync(ref, ledgerId: activeLedgerId));
      }
      ref.read(categoryListRefreshProvider.notifier).state++;
      ref.invalidate(categoriesProvider);
      ref.invalidate(categoriesWithCountProvider);
      showBeeToast(context, l10n.categoryGenerateDefaultSuccess(createdCount),
          tone: BeeTone.success);
    } catch (e) {
      logger.error('CategoryManage', 'Failed to generate default categories: $e');
      if (!mounted) return;
      showBeeToast(context, l10n.categoryGenerateDefaultFailed,
          tone: BeeTone.error);
    }
  }

  /// Share categories
  Future<void> _shareCategories() async {
    final l10n = AppLocalizations.of(context);

    // Select share scope
    final scope = await showDialog<String>(
      context: context,
      builder: (context) => BeeDialog(
        title: Text(l10n.categoryShareScopeTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BeeMenuRow(
              leading: const BeeLineIcon('ListFilter'),
              title: _tabController.index == 0
                  ? l10n.categoryShareScopeExpense
                  : l10n.categoryShareScopeIncome,
              onTap: () => Navigator.pop(context, 'current'),
            ),
            BeeMenuRow(
              leading: const BeeLineIcon('Layers'),
              title: l10n.categoryShareScopeAll,
              onTap: () => Navigator.pop(context, 'all'),
            ),
          ],
        ),
        actions: [
          BeeButton(
              label: l10n.commonCancel,
              kind: BeeButtonKind.secondary,
              onPressed: () => Navigator.pop(context)),
        ],
      ),
    );

    if (scope == null || !mounted) return;

    try {
      final repo = ref.read(repositoryProvider);

      // Determine filter type
      String? filterKind;
      if (scope == 'current') {
        filterKind = _tabController.index == 0 ? 'expense' : 'income';
      }

      // Generate file name
      final timestamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final fileName = 'beecount_categories_$timestamp.zip';

      String outputPath;
      if (Platform.isAndroid) {
        final downloadPath = '/storage/emulated/0/Download/BeeCount';
        final dir = Directory(downloadPath);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        outputPath = '$downloadPath/$fileName';
      } else {
        final tempDir = await getTemporaryDirectory();
        outputPath = '${tempDir.path}/$fileName';
      }

      // Export category package
      await CategoryPackageService.exportPackage(
        repository: repo,
        outputPath: outputPath,
        filterKind: filterKind,
      );

      if (!mounted) return;

      if (Platform.isAndroid) {
        showBeeToast(
            context,
            l10n.categoryShareSuccess(
                outputPath.replaceAll('/storage/emulated/0/', '')),
            tone: BeeTone.success);
      } else {
        await SharePlus.instance.share(ShareParams(
          files: [XFile(outputPath)],
          subject: l10n.categoryShareSubject,
        ));
      }
    } catch (e) {
      logger.error('CategoryManage', 'Failed to share categories: $e');
      if (!mounted) return;
      showBeeToast(context, l10n.categoryShareFailed, tone: BeeTone.error);
    }
  }

  /// Import categories
  Future<void> _importCategories() async {
    final l10n = AppLocalizations.of(context);

    try {
      // Select file
      FilePickerResult? result;
      try {
        result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['zip'],
        );
      } catch (e) {
        result = await FilePicker.platform.pickFiles(type: FileType.any);
      }

      if (result == null || result.files.isEmpty || !mounted) return;

      final filePath = result.files.first.path;
      if (filePath == null) {
        showBeeToast(context, l10n.configImportNoFilePath);
        return;
      }

      // Verify file extension
      final fileName = filePath.toLowerCase();
      if (!fileName.endsWith('.zip')) {
        showBeeToast(context, l10n.categoryImportInvalidFile,
            tone: BeeTone.error);
        return;
      }

      if (!mounted) return;

      // Select import mode
      final mode = await showDialog<String>(
        context: context,
        builder: (context) => BeeDialog(
          title: Text(l10n.categoryImportModeTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BeeMenuRow(
                leading: const BeeLineIcon('GitMerge'),
                title: l10n.categoryImportModeMerge,
                subtitle: l10n.categoryImportModeMergeDesc,
                onTap: () => Navigator.pop(context, 'merge'),
              ),
              BeeMenuRow(
                leading: const BeeLineIcon('RefreshCw'),
                title: l10n.categoryImportModeOverwrite,
                subtitle: l10n.categoryImportModeOverwriteDesc,
                onTap: () => Navigator.pop(context, 'overwrite'),
              ),
            ],
          ),
          actions: [
            BeeButton(
                label: l10n.commonCancel,
                kind: BeeButtonKind.secondary,
                onPressed: () => Navigator.pop(context)),
          ],
        ),
      );

      if (mode == null || !mounted) return;

      // Execute import
      final repo = ref.read(repositoryProvider);

      if (mode == 'overwrite') {
        // Overwrite mode: clear unused categories first
        // Note: categories with transaction records will not be deleted
        await _clearUnusedCategoriesSilent();
      }

      final importResult = await CategoryPackageService.importPackage(
        filePath: filePath,
        repository: repo,
        mode: mode,
      );

      if (!mounted) return;
      showBeeToast(
          context,
          l10n.categoryImportSuccessDetail(
            importResult.imported,
            importResult.skipped,
            importResult.iconsImported,
          ),
          tone: BeeTone.success);
      ref.read(categoryListRefreshProvider.notifier).state++;
      ref.invalidate(categoriesProvider);
      ref.invalidate(categoriesWithCountProvider);
    } catch (e) {
      logger.error('CategoryManage', 'Failed to import categories: $e');
      if (!mounted) return;
      showBeeToast(context, l10n.categoryImportFailed, tone: BeeTone.error);
    }
  }

  /// Clear unused categories
  Future<void> _clearUnusedCategories() async {
    final l10n = AppLocalizations.of(context);
    final categoriesWithCount =
        ref.read(categoriesWithCountProvider).valueOrNull ?? [];

    // Find categories with 0 transactions (stats already include subcategory transaction counts)
    final unusedCategories = categoriesWithCount
        .where((item) => item.transactionCount == 0)
        .toList();

    if (unusedCategories.isEmpty) {
      showBeeToast(context, l10n.categoryClearUnusedEmpty);
      return;
    }

    // Collect category info to be deleted (including subcategories)
    final toDeleteList = <String>[];
    for (final item in unusedCategories) {
      final categoryName =
          CategoryUtils.getDisplayName(item.category.name, context);
      toDeleteList.add(categoryName);

      // If parent category, add all its subcategories to be deleted
      if (item.category.level == 1) {
        final children = unusedCategories
            .where((c) => c.category.parentId == item.category.id)
            .toList();
        for (final child in children) {
          final childName =
              CategoryUtils.getDisplayName(child.category.name, context);
          toDeleteList.add('  ├─ $childName');
        }
      }
    }

    // Confirmation dialog
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => BeeDialog(
        title: Text(l10n.categoryClearUnusedTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.categoryClearUnusedMessage(unusedCategories.length)),
            const SizedBox(height: 16),
            Text(
              l10n.categoryClearUnusedListTitle,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              toDeleteList.join('\n'),
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          BeeButton(
              label: l10n.commonCancel,
              kind: BeeButtonKind.secondary,
              onPressed: () => Navigator.pop(context, false)),
          BeeButton(
              label: l10n.commonDelete,
              kind: BeeButtonKind.danger,
              onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    try {
      final repo = ref.read(repositoryProvider);
      final ids = unusedCategories.map((item) => item.category.id).toList();
      await repo.deleteCategoriesByIds(ids);

      // Push batch deletion to server (categories are user-scoped ledgerId=0 changes).
      final activeLedgerId = ref.read(currentLedgerIdProvider);
      if (activeLedgerId > 0) {
        unawaited(PostProcessor.sync(ref, ledgerId: activeLedgerId));
      }

      if (!mounted) return;
      showBeeToast(context, l10n.categoryClearUnusedSuccess(ids.length),
          tone: BeeTone.success);
      ref.read(categoryListRefreshProvider.notifier).state++;
      ref.invalidate(categoriesProvider);
      ref.invalidate(categoriesWithCountProvider);
    } catch (e) {
      logger.error('CategoryManage', 'Failed to clear unused categories: $e');
      if (!mounted) return;
      showBeeToast(context, l10n.categoryClearUnusedFailed,
          tone: BeeTone.error);
    }
  }

  /// Silently clear unused categories (for overwrite import)
  Future<void> _clearUnusedCategoriesSilent() async {
    final categoriesWithCount =
        ref.read(categoriesWithCountProvider).valueOrNull ?? [];
    final unusedCategories = categoriesWithCount
        .where((item) => item.transactionCount == 0)
        .toList();

    if (unusedCategories.isEmpty) return;

    final repo = ref.read(repositoryProvider);
    final ids = unusedCategories.map((item) => item.category.id).toList();
    await repo.deleteCategoriesByIds(ids);

    // Aligned with non-silent version: explicit sync trigger, user-global category:delete change
    // is required to push to server across devices. Overwrite import flow will trigger another sync later,
    // so duplicate trigger is harmless (SyncEngine singleton + 2s debounce auto-merge).
    final activeLedgerId = ref.read(currentLedgerIdProvider);
    if (activeLedgerId > 0) {
      unawaited(PostProcessor.sync(ref, ledgerId: activeLedgerId));
    }
  }

  /// Build transfer icon settings section
  Future<db.Category>? _transferCategoryFuture;

  Widget _buildTransferIconSetting(
          BuildContext context, AppLocalizations l10n, Color primaryColor) =>
      FutureBuilder<db.Category>(
          future: _transferCategoryFuture ??=
              ref.read(repositoryProvider).getTransferCategory(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox.shrink();
            final category = snapshot.requireData;
            return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: BeeSurface(
                    padding: EdgeInsets.zero,
                    child: BeeMenuRow(
                        title: l10n.transferIconSettings,
                        subtitle: l10n.transferIconSettingsDesc,
                        leading: RecordingCategoryIcon(
                            category: category,
                            size: 22,
                            color: Theme.of(context).colorScheme.onSurface),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => CategoryEditPage(
                                  category: category, kind: 'transfer')));
                          if (mounted) {
                            setState(() => _transferCategoryFuture = ref
                                .read(repositoryProvider)
                                .getTransferCategory());
                          }
                        })));
          });
}
