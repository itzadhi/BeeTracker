part of '../../welcome_page.dart';

/// Original local initialization and restore services remain in the App.
mixin _WelcomeActions on ConsumerState<WelcomePage> {
  String get _selectedCurrency;
  set _selectedCurrency(String value);
  String get _categoryMode;
  set _categoryMode(String value);
  bool get _createDefaultLedger;
  set _createDefaultLedger(bool value);
  bool get _isInitializing;
  set _isInitializing(bool value);
  bool get _completed;
  set _completed(bool value);
  bool get _isImporting;
  set _isImporting(bool value);
  set _isExistingUserFlow(bool value);
  bool get _isImportingAttachment;
  set _isImportingAttachment(bool value);
  String? get _attachmentFilePath;
  set _attachmentFilePath(String? value);
  String? get _attachmentFileName;
  set _attachmentFileName(String? value);
  String? get _configFilePath;
  set _configFilePath(String? value);
  String? get _configFileName;
  set _configFileName(String? value);

  /// Open GitHub link
  Future<void> _launchGitHub(BuildContext context) async {
    final url = Uri.parse('https://github.com/itzadhi/BeeTracker');
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        if (context.mounted) {
          showBeeToast(
              context, AppLocalizations.of(context).privacyOpenSourceUrlError,
              tone: BeeTone.error);
        }
      }
    } catch (e) {
      if (context.mounted) {
        showBeeToast(
            context, AppLocalizations.of(context).privacyOpenSourceUrlError,
            tone: BeeTone.error);
      }
    }
  }

  /// Seed rules are unchanged; a failed setup must remain retryable and must
  /// not leave a half-created default ledger behind.
  Future<void> _finishWelcome(BuildContext context) async {
    if (_isInitializing || _completed) return;
    setState(() => _isInitializing = true);
    final currency = _selectedCurrency;
    final mode = _categoryMode;
    final createLedger = _createDefaultLedger;
    final l = AppLocalizations.of(context);
    try {
      final db = ref.read(databaseProvider);
      await db.transaction(() => db.ensureSeed(
            l10n: l,
            currency: currency,
            useHierarchicalCategories: mode == 'hierarchical',
            skipCategories: mode == 'none',
            createDefaultLedger: createLedger,
          ));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('category_mode', mode);
      await prefs.setString('selected_currency', currency);
      await prefs.setString('baseCurrency', currency);
      ref.read(baseCurrencyProvider.notifier).state = currency.toUpperCase();
      await prefs.setBool('welcome_shown', true);
      if (!mounted) return;
      setState(() => _completed = true);
      ref.read(shouldShowWelcomeProvider.notifier).state = false;
    } catch (error, stack) {
      logger.error('welcome', 'Initialization failed', error, stack);
      if (context.mounted) {
        showBeeToast(context, l.commonError, tone: BeeTone.error);
      }
    } finally {
      if (mounted) setState(() => _isInitializing = false);
    }
  }

  Future<void> _chooseConfig(BuildContext context) =>
      _chooseBackup(context, attachment: false);
  Future<void> _chooseAttachment(BuildContext context) =>
      _chooseBackup(context, attachment: true);
  Future<void> _chooseBackup(BuildContext context,
      {required bool attachment}) async {
    if (_completed || _isImporting || _isImportingAttachment) return;
    try {
      final selected = attachment
          ? await FilePickerHelper.pickArchiveFile()
          : await FilePickerHelper.pickYamlFile();
      if (!mounted || selected == null || selected.files.isEmpty) return;
      final file = selected.files.single;
      if (file.path == null) return;
      setState(() {
        if (attachment) {
          _attachmentFilePath = file.path;
          _attachmentFileName = file.name;
        } else {
          _configFilePath = file.path;
          _configFileName = file.name;
        }
      });
    } catch (error, stack) {
      logger.error('welcome', 'Failed to select backup', error, stack);
      if (context.mounted) {
        showBeeToast(context,
            AppLocalizations.of(context).welcomeImportFailed(error.toString()),
            tone: BeeTone.error);
      }
    }
  }

  /// Import configuration file (existing user)
  Future<void> _importConfig(BuildContext context) async {
    if (_completed || _isImporting) return;
    final l10n = AppLocalizations.of(context);

    setState(() {
      _isImporting = true;
    });

    try {
      final filePath = _configFilePath;
      if (filePath == null) return;

      // Read file contents
      final file = File(filePath);
      final yamlContent = await file.readAsString();

      logger.info('welcome', 'Starting config file import');

      // No longer call ensureSeed: after removing "automatically create default ledger when config has no ledger", db variable is unused.
      final repo = ref.read(repositoryProvider);

      // Import configuration
      await ConfigExportService.importFromYaml(
        yamlContent,
        repository: repo,
      );

      logger.info('welcome', 'Config file imported successfully');

      // No longer automatically create default ledger — even if config contains no ledger, respect user intent (might want to start
      // from a blank state). Entering app without a ledger, LedgersPage empty state will guide creation.
      final ledgers = await repo.getAllLedgers();
      logger.info('welcome', 'Config contains ${ledgers.length} ledgers');

      // Mark welcome page as completed
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('welcome_shown', true);

      // Invalidate all configuration-related providers so imported configuration takes effect immediately
      ref.invalidate(primaryColorInitProvider);
      ref.invalidate(themeModeInitProvider);
      ref.invalidate(compactAmountInitProvider);
      ref.invalidate(skinAnimationInitProvider);
      ref.invalidate(skinCardMaterialInitProvider);
      ref.invalidate(showTransactionTimeInitProvider);
      ref.invalidate(noteDisplayModeInitProvider);
      ref.invalidate(fontScaleInitProvider);
      ref.invalidate(languageProvider);

      if (context.mounted) {
        showBeeToast(context, l10n.welcomeImportSuccess, tone: BeeTone.success);
        // Switch to existing user flow (attachment import page)
        setState(() {
          _isExistingUserFlow = true;
        });
      }
    } catch (e, st) {
      logger.error('welcome', 'Failed to import config file', e, st);
      if (context.mounted) {
        showBeeToast(context, l10n.welcomeImportFailed(e.toString()),
            tone: BeeTone.error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isImporting = false;
        });
      }
    }
  }

  /// Complete existing user flow
  void _finishExistingUserFlow() {
    if (_completed) return;
    setState(() => _completed = true);
    ref.read(shouldShowWelcomeProvider.notifier).state = false;
  }

  /// Import attachments
  Future<void> _importAttachments(BuildContext context) async {
    if (_completed || _isImportingAttachment) return;
    final l10n = AppLocalizations.of(context);

    try {
      final filePath = _attachmentFilePath;
      if (filePath == null) return;

      if (!context.mounted) return;

      // Show loading state
      setState(() {
        _isImportingAttachment = true;
      });

      // Execute import
      final importService = ref.read(attachmentExportImportServiceProvider);
      final importResult = await importService.importAttachments(
        archivePath: filePath,
        conflictStrategy: AttachmentExportImportService.conflictSkip,
      );

      if (!context.mounted) return;

      if (importResult.success) {
        showBeeToast(
            context, l10n.welcomeImportAttachmentSuccess(importResult.imported),
            tone: BeeTone.success);
        // Import successful, complete flow
        _finishExistingUserFlow();
      } else {
        showBeeToast(context,
            l10n.welcomeImportAttachmentFailed(importResult.message ?? ''),
            tone: BeeTone.error);
      }
    } catch (e, st) {
      logger.error('welcome', 'Failed to import attachments', e, st);
      if (context.mounted) {
        showBeeToast(context, l10n.welcomeImportAttachmentFailed(e.toString()),
            tone: BeeTone.error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isImportingAttachment = false;
        });
      }
    }
  }
}
