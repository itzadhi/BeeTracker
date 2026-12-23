part of '../../config_import_export_page.dart';

mixin _ConfigTransferActions on ConsumerState<ConfigImportExportPage> {
  bool _isExporting = false;
  bool _isImporting = false;
  String? _lastExportedFilePath;

  /// Get configuration export directory
  Future<Directory> _getExportDirectory() async {
    if (Platform.isAndroid) {
      // Android: Save to public Download/BeeCount directory
      final downloadPath = '/storage/emulated/0/Download/BeeCount';
      final dir = Directory(downloadPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } else {
      // iOS: Use sharing functionality
      return await getTemporaryDirectory();
    }
  }

  Future<void> _exportConfig() async {
    // Step 1: Show select export content dialog
    final options = await showDialog<ExportOptions>(
      context: context,
      builder: (context) => _ExportOptionsDialog(ref: ref),
    );

    if (options == null || !mounted) return;

    setState(() {
      _isExporting = true;
      _lastExportedFilePath = null;
    });

    try {
      // Get repository and current ledger ID
      final repo = ref.read(repositoryProvider);
      final ledgerId = ref.read(currentLedgerIdProvider);

      // Step 2: Generate preview content
      final yamlContent = await ConfigExportService.exportToYaml(
        repository: repo,
        ledgerId: ledgerId,
        options: options,
      );

      if (!mounted) return;

      // Step 3: Show preview and confirm export
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => _ExportPreviewDialog(yamlContent: yamlContent),
      );

      if (confirm != true || !mounted) {
        return;
      }

      // Step 4: Execute export
      final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final fileName = 'beecount_config_$timestamp.yml';

      if (Platform.isAndroid) {
        // Android: Save directly to Download/BeeCount directory
        final exportDir = await _getExportDirectory();
        final filePath = '${exportDir.path}/$fileName';

        final file = File(filePath);
        await file.writeAsString(yamlContent);

        logger.info('ConfigExport', 'Config exported to: $filePath');

        if (!mounted) return;

        setState(() {
          _lastExportedFilePath = filePath;
        });

        showBeeToast(context, AppLocalizations.of(context).configExportSuccess,
            tone: BeeTone.success);
      } else {
        // iOS: Use sharing functionality
        final tempDir = await getTemporaryDirectory();
        final filePath = '${tempDir.path}/$fileName';

        final file = File(filePath);
        await file.writeAsString(yamlContent);

        if (!mounted) return;

        final result = await SharePlus.instance.share(ShareParams(
            files: [XFile(filePath)],
            subject: AppLocalizations.of(context).configExportShareSubject));

        if (result.status == ShareResultStatus.success) {
          if (!mounted) return;
          showBeeToast(
              context, AppLocalizations.of(context).configExportSuccess,
              tone: BeeTone.success);
        }
      }
    } catch (e) {
      logger.error('ConfigExport', 'Failed to export config: $e');
      if (!mounted) return;
      await _showConfigMessage(
        title: AppLocalizations.of(context).configExportFailed,
        message: e.toString(),
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  /// View configuration file contents
  Future<void> _viewExportedContent() async {
    if (_lastExportedFilePath == null) return;

    try {
      final file = File(_lastExportedFilePath!);
      final content = await file.readAsString();

      if (!mounted) return;
      final dialogContext = context;
      final l10n = AppLocalizations.of(context);

      if (!dialogContext.mounted) return;
      await showDialog(
        context: dialogContext,
        builder: (context) => _ConfigContentDialog(
          content: content,
          onCopy: () async {
            await Clipboard.setData(ClipboardData(text: content));
            if (!context.mounted || !dialogContext.mounted) return;
            Navigator.pop(context);
            showBeeToast(dialogContext, l10n.configExportContentCopied,
                tone: BeeTone.success);
          },
        ),
      );
    } catch (e) {
      logger.error('ConfigExport', 'Failed to read config file: $e');
      if (!mounted) return;
      showBeeToast(
          context, AppLocalizations.of(context).configExportReadFileFailed,
          tone: BeeTone.error);
    }
  }

  Future<void> _importConfig() async {
    setState(() => _isImporting = true);

    try {
      // Step 1: Select file (use FilePickerHelper to handle some devices not supporting extension filtering)
      final result = await FilePickerHelper.pickYamlFile();

      if (result == null || result.files.isEmpty) {
        if (mounted) {
          setState(() => _isImporting = false);
        }
        return;
      }

      final filePath = result.files.first.path;
      if (filePath == null) {
        if (!mounted) return;
        throw Exception(AppLocalizations.of(context).configImportNoFilePath);
      }

      // Step 2: Read file and detect available content
      if (!mounted) return;
      final file = File(filePath);
      final yamlContent = await file.readAsString();

      // Detect which configuration items are included in the file
      final contentInfo = ConfigExportService.detectContent(yamlContent);

      // Step 3: Show preview and select import content dialog
      if (!mounted) return;
      final options = await showDialog<ExportOptions>(
        context: context,
        builder: (context) => _ImportPreviewDialog(
          ref: ref,
          yamlContent: yamlContent,
          contentInfo: contentInfo,
        ),
      );

      if (options == null || !mounted) {
        return;
      }

      // Step 4: Execute import
      // Note: Do not pass ledgerId, let the import logic use the ledger name specified in yml
      // This way data like budgets will be imported into the correct ledger instead of the current one
      final repo = ref.read(repositoryProvider);

      await ConfigExportService.importFromFile(
        filePath,
        repository: repo,
        options: options,
      );

      // Refresh related Provider state immediately after import
      if (options.appSettings) {
        await _refreshProvidersAfterImport();
      }

      if (!mounted) return;
      showBeeToast(context, AppLocalizations.of(context).configImportSuccess,
          tone: BeeTone.success);

      // Prompt that app restart is required (some settings may still require a restart)
      if (!mounted) return;
      await _showConfigMessage(
        title: AppLocalizations.of(context).configImportRestartTitle,
        message: AppLocalizations.of(context).configImportRestartMessage,
      );
    } catch (e) {
      if (!mounted) return;
      await _showConfigMessage(
        title: AppLocalizations.of(context).configImportFailed,
        message: e.toString(),
      );
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  Future<void> _showConfigMessage({
    required String title,
    required String message,
  }) =>
      showDialog<void>(
          context: context,
          builder: (dialogContext) => BeeDialog(
                  title: Text(title),
                  content: Text(message.replaceAll(r'\n', '\n')),
                  actions: [
                    BeeButton(
                        label: AppLocalizations.of(dialogContext).commonOk,
                        onPressed: () => Navigator.pop(dialogContext))
                  ]));

  /// Refresh related Provider state after import
  Future<void> _refreshProvidersAfterImport() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      ref.invalidate(skinCardMaterialInitProvider);
      await ref.read(skinCardMaterialInitProvider.future);

      // Refresh theme color
      final primaryColor = prefs.getInt('primaryColor');
      if (primaryColor != null) {
        ref.read(primaryColorProvider.notifier).state = Color(primaryColor);
        logger.info('ConfigImport', 'Theme color refreshed: $primaryColor');
      }

      // Refresh theme mode
      final themeMode = prefs.getString('themeMode');
      if (themeMode != null) {
        switch (themeMode) {
          case 'light':
            ref.read(themeModeProvider.notifier).state = ThemeMode.light;
            break;
          case 'dark':
            ref.read(themeModeProvider.notifier).state = ThemeMode.dark;
            break;
          default:
            ref.read(themeModeProvider.notifier).state = ThemeMode.system;
        }
        logger.info('ConfigImport', 'Theme mode refreshed: $themeMode');
      }

      // Refresh font scaling
      final fontScaleLevel = prefs.getInt('fontScaleLevel');
      if (fontScaleLevel != null) {
        ref.read(fontScaleLevelProvider.notifier).state =
            fontScaleLevel.clamp(-3, 4);
        logger.info('ConfigImport', 'Font scale level refreshed: $fontScaleLevel');
      }

      final customFontScale = prefs.getDouble('customFontScale');
      if (customFontScale != null) {
        ref.read(customFontScaleProvider.notifier).state =
            customFontScale.clamp(0.7, 1.5);
        logger.info('ConfigImport', 'Custom font scale refreshed: $customFontScale');
      }

      // Refresh amount display format
      final compactAmount = prefs.getBool('compactAmount');
      if (compactAmount != null) {
        ref.read(compactAmountProvider.notifier).state = compactAmount;
        logger.info('ConfigImport', 'Amount display format refreshed: $compactAmount');
      }

      // Refresh transaction time display
      final showTransactionTime = prefs.getBool('showTransactionTime');
      if (showTransactionTime != null) {
        ref.read(showTransactionTimeProvider.notifier).state =
            showTransactionTime;
        logger.info('ConfigImport', 'Transaction time display refreshed: $showTransactionTime');
      }

      // Refresh header skin
      final headerSkin = prefs.getString('headerSkin');
      if (headerSkin != null) {
        ref.read(headerSkinProvider.notifier).state = headerSkin;
        logger.info('ConfigImport', 'Header skin refreshed: $headerSkin');
      }
      logger.info('ConfigImport', 'Provider state refresh completed');
    } catch (e) {
      logger.error('ConfigImport', 'Failed to refresh Provider state: $e');
    }
  }
}
