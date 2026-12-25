import 'dart:async';
import 'dart:io';
import 'package:intl/intl.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:beecount_ui/beecount_ui.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cloud_sync/flutter_cloud_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:beetracker/pages/shared/pickers/wheel_date_picker.dart';
import 'recording_amount_calculator.dart';
import 'recording_category_section.dart';
import '../../../../data/db.dart';
import '../../../../data/recording_category_usage.dart';
import '../../../../providers/recording_category_sort_provider.dart';
import '../../../../providers/shared_ledger_providers.dart';
import '../../../../styles/tokens.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../services/data/note_history_service.dart';
import '../../../../models/note_history.dart';
import '../../../../services/attachment_service.dart';
import '../../../../services/system/logger_service.dart';
import '../../../../providers.dart';
import '../../../../utils/ui_scale_extensions.dart';
import '../../../../utils/currencies.dart';
import '../../../../utils/account_type_utils.dart';
import '../../../../data/repositories/local/local_repository.dart';
import '../../../../utils/shared_ledger_picker_filter.dart';
import '../../../tag/widgets/tag_selector.dart';
import 'note_picker_dialog.dart';
import '../../../shared/selectors/account_selector.dart';
import '../../../shared/selectors/currency_picker_sheet.dart';
import '../../../shared/currency/currency_flag.dart';
import '../../../shared/appearance/page_skin_scope.dart';
import '../../../attachment/attachment_preview_page.dart';
import '../../../attachment/bindings/attachment_source.dart';

final _recordingAccountProvider =
    FutureProvider.autoDispose.family<Account?, int>((ref, id) async {
  final repo = ref.watch(repositoryProvider);
  ref.watch(syncGenerationProvider);
  if (id < 0 && repo is LocalRepository) {
    return repo.db.findAccountBySyntheticId(id);
  }
  return repo.getAccount(id);
});

/// Shared ledger tx author info (creator + last editor) for editor bottom sheet.
/// editingTransactionId=null (new tx) or non-shared ledger -> returns null, widget not rendered.
class _TxAuthorInfo {
  const _TxAuthorInfo({
    required this.creatorUserId,
    required this.lastEditedByUserId,
    required this.currentUserId,
    required this.members,
  });

  final String? creatorUserId;
  final String? lastEditedByUserId;
  final String? currentUserId;
  final List<BeeCountCloudLedgerMember> members;

  BeeCountCloudLedgerMember? memberOf(String? userId) {
    if (userId == null || userId.isEmpty) return null;
    for (final m in members) {
      if (m.userId == userId) return m;
    }
    return null;
  }
}

final _txAuthorInfoProvider =
    FutureProvider.autoDispose.family<_TxAuthorInfo?, int>((ref, txId) async {
  final repo = ref.watch(repositoryProvider);
  final tx = await repo.getTransactionById(txId);
  if (tx == null) return null;
  final ledger = await repo.getLedgerById(tx.ledgerId);
  if (ledger == null || !ledger.isShared) return null;
  final ledgerSyncId = ledger.syncId;
  if (ledgerSyncId == null || ledgerSyncId.isEmpty) return null;
  if (tx.createdByUserId == null && tx.lastEditedByUserId == null) return null;

  final cloud = await ref.watch(beecountCloudProviderInstance.future);
  if (cloud == null) return null;
  ref.watch(sharedResourceRefreshProvider);
  final me = await cloud.auth.currentUser;
  final members = await cloud.listMembers(ledgerId: ledgerSyncId);
  return _TxAuthorInfo(
    creatorUserId: tx.createdByUserId,
    lastEditedByUserId: tx.lastEditedByUserId,
    currentUserId: me?.id,
    members: members,
  );
});

/// Compact avatar group — UX rules (user specified):
///   - creator != editor: show two avatars (long-press tooltip distinguishes "created" / "last edited")
///   - creator == editor == self: do not show (seeing own avatar on own tx is meaningless)
///   - creator == editor != self: show one avatar (long-press tooltip "X created and edited")
class _TxAuthorAvatars extends ConsumerWidget {
  const _TxAuthorAvatars({required this.editingTransactionId});

  final int editingTransactionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final infoAsync = ref.watch(_txAuthorInfoProvider(editingTransactionId));
    final info = infoAsync.valueOrNull;
    if (info == null) return const SizedBox.shrink();

    final creatorId = info.creatorUserId;
    final editorId = info.lastEditedByUserId;
    final meId = info.currentUserId;
    final sameUser = creatorId != null && creatorId == editorId;

    // Single person (creator == editor) and it's self -> do not show overall
    if (sameUser && creatorId == meId) return const SizedBox.shrink();

    final cloud = ref.watch(beecountCloudProviderInstance).valueOrNull;
    final baseUrl = cloud?.baseUrl;

    final authors = <RecordingAuthor>[];
    if (sameUser) {
      // Same person (not self): show one avatar, tooltip says "Created and edited"
      authors.add(_author(
        member: info.memberOf(creatorId),
        userIdFallback: creatorId,
        baseUrl: baseUrl,
        tooltipBuilder: (name) => l10n.sharedTxCreatedAndEditedBy(name),
      ));
    } else {
      // Creator + editor are two different people: show both avatars
      if (creatorId != null) {
        authors.add(_author(
          member: info.memberOf(creatorId),
          userIdFallback: creatorId,
          baseUrl: baseUrl,
          tooltipBuilder: (name) => l10n.sharedTxCreatedBy(name),
        ));
      }
      if (editorId != null && editorId != creatorId) {
        authors.add(_author(
          member: info.memberOf(editorId),
          userIdFallback: editorId,
          baseUrl: baseUrl,
          tooltipBuilder: (name) => l10n.sharedTxEditedBy(name),
        ));
      }
    }
    if (authors.isEmpty) return const SizedBox.shrink();
    return RecordingAuthors(authors: authors);
  }
}

// Resolve membership and URL semantics in the host; the package draws the avatars.
RecordingAuthor _author(
    {required BeeCountCloudLedgerMember? member,
    required String userIdFallback,
    required String? baseUrl,
    required String Function(String) tooltipBuilder}) {
  final name = member != null
      ? (member.displayName?.isNotEmpty == true
          ? member.displayName!
          : member.email.split('@').first)
      : userIdFallback;
  final relative = member?.avatarUrl;
  final absolute = relative != null && relative.isNotEmpty
      ? (relative.startsWith('http')
          ? relative
          : baseUrl == null
              ? null
              : '$baseUrl$relative')
      : null;
  return RecordingAuthor(
      name: name,
      tooltip: tooltipBuilder(name),
      image: absolute == null ? null : NetworkImage(absolute));
}

class _RecordingCategoryPreferenceControl<T> extends ConsumerStatefulWidget {
  const _RecordingCategoryPreferenceControl({
    required this.heading,
    required this.headingStyle,
    required this.hint,
    required this.items,
    required this.preference,
    required this.defaultValue,
    required this.save,
  });

  final String heading;
  final TextStyle headingStyle;
  final String hint;
  final List<BeeSegment<T>> items;
  final ProviderListenable<AsyncValue<T>> preference;
  final T defaultValue;
  final Future<void> Function(WidgetRef, T) save;

  @override
  ConsumerState<_RecordingCategoryPreferenceControl<T>> createState() =>
      _RecordingCategoryPreferenceControlState<T>();
}

class _RecordingCategoryPreferenceControlState<T>
    extends ConsumerState<_RecordingCategoryPreferenceControl<T>> {
  bool _saving = false;
  bool _saveFailed = false;

  Future<void> _select(T value) async {
    if (_saving || ref.read(widget.preference).valueOrNull == value) {
      return;
    }
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    var failed = false;
    try {
      await widget.save(ref, value);
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saveFailed = failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final preference = ref.watch(widget.preference);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.heading, style: widget.headingStyle),
        const SizedBox(height: 8),
        BeeSegmented<T>(
          items: widget.items,
          value: preference.valueOrNull ?? widget.defaultValue,
          onChanged: _saving || preference.isLoading ? null : _select,
        ),
        const SizedBox(height: 6),
        Text(widget.hint),
        if (_saveFailed) ...[
          const SizedBox(height: 8),
          BeeStatus(label: l10n.v4RecordingSaveFailed, tone: BeeTone.error),
        ],
      ],
    );
  }
}

typedef AmountEditorResult = ({
  double amount,
  bool continueAdding,
  String? note,
  DateTime date,
  int? accountId,
  List<int> tagIds,
  List<File> pendingAttachments,
  bool excludeFromStats,
  bool excludeFromBudget,
  // v30 交易级多币种:交易币种(有账户=账户币种;无账户=手选,默认本位币)
  // 与折本位币快照(同币种 == amount;外币 = amount × 汇率,缺汇率已在提交前阻断)。
  String? currencyCode,
  double? nativeAmount,
});

class AmountEditorSheet extends ConsumerStatefulWidget {
  final String categoryName; // Used only for upstream submission, not displayed in UI
  final int? categoryId; // Current local category ID, used to filter historical notes
  final String? categorySyncId; // Shared ledger category sync ID, used to filter historical notes
  final DateTime initialDate;
  final double? initialAmount;
  final String? initialNote;
  final int? initialAccountId;
  final List<int>? initialTagIds; // Initial tag ID list
  final bool showAccountPicker; // Whether to show account selection
  final bool allowContinueAdding; // Return to category selection to continue creating after double tap
  final FutureOr<void> Function(AmountEditorResult) onSubmit;
  final bool cardLayout;
  // The page reads this above Scaffold, which removes handled keyboard insets.
  final bool systemKeyboardVisible;
  final Widget? categorySection;
  final ValueListenable<VoidCallback?>? moreCategoriesFallback;
  final bool canSubmit;
  final bool externalDraftChanged;
  final Future<void> Function(int ledgerId)? onLedgerChanged;
  final int ledgerId;
  final int? editingTransactionId; // Transaction ID in edit mode, used to display existing attachments
  final String transactionKind; // 'expense' / 'income' / 'transfer', determines flag switch visibility
  final bool initialExcludeFromStats; // Exclude from income/expense, echo in edit mode
  final bool initialExcludeFromBudget; // Exclude from budget, echo in edit mode
  // v30 编辑模式回显:该笔的原币种与折算快照(用于推隐含汇率,只改备注时
  // 折算基准不漂移,.docs/multi-currency-ledger 01 §4.2)。
  final String? initialCurrencyCode;
  final double? initialNativeAmount;
  // Controlled transfer currency. Changing it preserves all draft fields while
  // invalidating only the previous currency's rate / conversion snapshot.
  final String? fixedCurrencyCode;
  final String? blockedSubmitLabel;

  const AmountEditorSheet({
    super.key,
    required this.categoryName,
    this.categoryId,
    this.categorySyncId,
    required this.initialDate,
    this.initialAmount,
    this.initialNote,
    this.initialAccountId,
    this.initialTagIds,
    this.showAccountPicker = false,
    this.allowContinueAdding = false,
    required this.onSubmit,
    this.cardLayout = false,
    this.systemKeyboardVisible = false,
    this.categorySection,
    this.moreCategoriesFallback,
    this.canSubmit = true,
    this.externalDraftChanged = false,
    this.onLedgerChanged,
    required this.ledgerId,
    this.editingTransactionId,
    this.transactionKind = 'expense',
    this.initialExcludeFromStats = false,
    this.initialExcludeFromBudget = false,
    this.initialCurrencyCode,
    this.initialNativeAmount,
    this.fixedCurrencyCode,
    this.blockedSubmitLabel,
  });

  @override
  ConsumerState<AmountEditorSheet> createState() => AmountEditorSheetState();
}

class AmountEditorSheetState extends ConsumerState<AmountEditorSheet> {
  late final RecordingAmountCalculator _calc;
  late DateTime _date;
  int? _selectedAccountId;
  bool _accountChoiceTouched = false;

  bool get hasDraftChanges => _hasCardDraft;

  // Switching into/out of transfer destroys the other editor. Prefilled copy
  // and historical values need protection even before they have been edited.
  bool get hasContentToDiscard =>
      _hasCardDraft ||
      _calc.effectiveTotal != 0 ||
      _noteCtrl.text.trim().isNotEmpty ||
      _selectedTagIds.isNotEmpty ||
      _excludeFromStats ||
      _excludeFromBudget;

  /// A blank new editor can follow the income/expense default. User choices,
  /// including explicitly choosing no account, remain part of the draft.
  bool applyDefaultAccountIfUntouched(int? accountId) {
    if (_isSubmitting || _accountChoiceTouched || _hasCardDraft) return false;
    setState(() {
      _selectedAccountId = accountId;
      _selectedAccountCurrency = null;
    });
    if (accountId != null) _loadAccountCurrency(accountId);
    return true;
  }

  final TextEditingController _noteCtrl = TextEditingController();
  // 两个运算符键各自独立的模式(false=加/减,true=乘/除),长按各自切换,互不影响。
  bool _mulKey1 = false; // 键1:+ ↔ ×
  bool _mulKey2 = false; // 键2:− ↔ ÷

  // Frequent notes list (includes usage count)
  List<NoteHistoryEntry> _frequentNotes = [];

  // Note field focus node
  final FocusNode _noteFocusNode = FocusNode();
  bool _noteFieldHasFocus = false;
  bool _cardNoteExpanded = false;

  // Anti-duplicate submission flag
  bool _isSubmitting = false;
  Timer? _finishTapTimer;
  bool _discardConfirmed = false;

  // Selected tag ID list
  late List<int> _selectedTagIds;

  // Pending attachments list (when creating a new transaction)
  List<File> _pendingAttachments = [];

  // Transaction flags (flags dialog)
  bool _excludeFromStats = false;
  bool _excludeFromBudget = false;

  // v30 transaction-level multi-currency (L7 auto-detect + L12 manual selection without account)
  String? _pickedCurrency; // Currency selected manually when no account; null = base currency
  String? _selectedAccountCurrency; // Selected account's currency (async query, null = unselected/unknown)
  String? _rateStr; // Exchange rate for this entry (string); initial value in edit mode = implicit rate, user can change
  bool _rateManuallySet = false; // No longer overridden by effective rate after manual/implicit rate change
  bool _fetchingRate = false; // Automatically fetching exchange rate (rate row shows fetching)
  String? _rateFetchAttemptedFor; // Currency already automatically fetched for (prevents retry loops)

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate;
    _excludeFromStats = widget.initialExcludeFromStats;
    _excludeFromBudget = widget.initialExcludeFromBudget;
    _selectedAccountId = widget.initialAccountId;
    _selectedTagIds = List.from(widget.initialTagIds ?? []);
    _pickedCurrency = widget.initialCurrencyCode?.toUpperCase();
    // Editing foreign currency transaction: initial rate row value = implicit rate for this entry (nativeAmount / amount),
    // conversion baseline does not drift when only editing note/category (01 §4.2).
    final initAmount = widget.initialAmount ?? 0;
    final initNative = widget.initialNativeAmount;
    if (initNative != null && initAmount > 0) {
      // Equal amounts can be a valid historical foreign-currency rate of 1.
      // Keep the full double precision when changing only metadata.
      _rateStr = (initNative / initAmount).toString();
      _rateManuallySet = true;
    }
    if (widget.initialAccountId != null) {
      _loadAccountCurrency(widget.initialAccountId!);
    }
    // Retain original decimals (up to two places) to avoid decimals being truncated to integers when editing existing records
    _calc = RecordingAmountCalculator(initialAmount: widget.initialAmount);
    _noteCtrl.text = widget.initialNote ?? '';

    // Listen to focus changes
    _noteFocusNode.addListener(() {
      setState(() {
        _noteFieldHasFocus = _noteFocusNode.hasFocus;
      });
    });

    // Load recently used notes
    _loadRecentNotes();
  }

  @override
  void dispose() {
    _finishTapTimer?.cancel();
    _noteFocusNode.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AmountEditorSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.transactionKind == 'transfer' &&
        oldWidget.fixedCurrencyCode?.toUpperCase() !=
            widget.fixedCurrencyCode?.toUpperCase()) {
      _rateStr = null;
      _rateManuallySet = false;
      _rateFetchAttemptedFor = null;
    }
    if (oldWidget.categoryId != widget.categoryId ||
        oldWidget.transactionKind != widget.transactionKind) {
      _loadRecentNotes();
    }
  }

  Future<void> _loadRecentNotes() async {
    final requestedCategory = widget.categoryId;
    final requestedKind = widget.transactionKind;
    final repo = ref.read(repositoryProvider);
    final notes = await NoteHistoryService.getHistoryNotes(
      repository: repo,
      ledgerId: widget.ledgerId,
      scope: ref.read(noteHistoryScopeProvider),
      sort: ref.read(noteHistorySortProvider),
      categoryId: widget.categoryId,
      categorySyncId: widget.categorySyncId,
      limit: ref.read(noteHistoryLimitProvider),
    ).catchError((_) => <NoteHistoryEntry>[]);
    if (!mounted ||
        requestedCategory != widget.categoryId ||
        requestedKind != widget.transactionKind) {
      return;
    }
    setState(() {
      _frequentNotes = notes;
    });
  }

  Future<void> _loadAccountCurrency(int accountId) async {
    final repo = ref.read(repositoryProvider);
    // getAccountCurrencyByAnyId: positive numbers query main table; negative numbers are shared ledger Owner resources
    // synthetic id (§7), query mirror table -- otherwise members selecting Owner foreign currency accounts would be silently
    // resolved to base currency (discovered during review).
    final currency =
        await repo.getAccountCurrencyByAnyId(accountId).catchError((_) => null);
    if (!mounted || _selectedAccountId != accountId) return;
    setState(() {
      _selectedAccountCurrency = currency;
    });
  }

  /// Transaction currency (currency priority linkage, rule 6): manually selected currency -> account list filtered by it, selected account
  /// currency must match. If account exists but its currency is still loading asynchronously, fallback to manually selected currency (instead of base
  /// currency, to prevent exchange rate row from flashing away during loading window).
  String _txCurrency() {
    if (widget.transactionKind == 'transfer' &&
        widget.fixedCurrencyCode != null) {
      return widget.fixedCurrencyCode!.toUpperCase();
    }
    if (_selectedAccountId != null) {
      return _selectedAccountCurrency ??
          _pickedCurrency ??
          ref.read(currentLedgerCurrencyProvider);
    }
    return _pickedCurrency ?? ref.read(currentLedgerCurrencyProvider);
  }

  /// Rate for this entry: manual/implicit > effective rate (effectiveRatesForLedgerProvider).
  double? _currentRate() {
    if (_rateManuallySet) {
      final rate = double.tryParse(_rateStr ?? '');
      return rate != null && rate.isFinite && rate > 0 ? rate : null;
    }
    final rates = ref.read(effectiveRatesForLedgerProvider).valueOrNull;
    final er = rates?[_txCurrency()];
    final rate = er == null ? null : double.tryParse(er.rate);
    return rate != null && rate.isFinite && rate > 0 ? rate : null;
  }

  /// 外币且本地无该币种汇率时,自动拉一次(v30:记账页是汇率的新消费场景,
  /// 用户可能从没进过资产页/汇率页 → exchange_rates 表为空;且手选币种不在
  //// usedCurrencies 里,常规 refresh 不会带上它 → extraQuotes 显式传入)。
  /// 同一币种只自动试一次,失败后由用户手填(L8 缺失阻断仍兜底)。
  void _maybeAutoFetchRate() {
    final base = ref.read(currentLedgerCurrencyProvider);
    final txCurrency = _txCurrency();
    if (txCurrency == base || _rateManuallySet || _fetchingRate) return;
    if (_rateFetchAttemptedFor == txCurrency) return;
    final ratesAsync = ref.read(effectiveRatesForLedgerProvider);
    final rates = ratesAsync.valueOrNull;
    if (rates == null) return; // provider not parsed yet, wait for result first
    if (rates.containsKey(txCurrency)) return; // rate already exists
    _rateFetchAttemptedFor = txCurrency;
    setState(() => _fetchingRate = true);
    refreshExchangeRatesFromUi(ref, force: true, extraQuotes: {txCurrency})
        .whenComplete(() {
      if (mounted) setState(() => _fetchingRate = false);
    });
  }

  Future<void> _pickCurrency() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final l10n = AppLocalizations.of(context);
    final base = ref.read(currentLedgerCurrencyProvider);
    final picked = await showCurrencyPickerSheet(
      context,
      selected: _txCurrency(),
      primaryColor: Theme.of(context).colorScheme.primary,
      title: l10n.txCurrencyPickerTitle,
      rateBase: base, // Display exchange rate of each currency against ledger base currency
    );
    if (picked == null || !mounted) return;
    setState(() {
      _pickedCurrency =
          picked.toUpperCase() == base ? null : picked.toUpperCase();
      // Implicit/manual rate becomes invalid after changing currency, reload effective rate
      _rateStr = null;
      _rateManuallySet = false;
      // 币种优先联动(第 6 条):切币种 → 账户重置为不选,账户列表按新币种刷新
      // (AccountSelector.filterCurrency 变化触发重载)
      _selectedAccountId = null;
      _selectedAccountCurrency = null;
    });
  }

  Widget _editorDialog(
          {required Widget title,
          required Widget content,
          required List<Widget> actions,
          Color? backgroundColor}) =>
      widget.cardLayout
          ? BeeDialog(title: title, content: content, actions: actions)
          : AlertDialog(
              title: title,
              content: content,
              actions: actions,
              backgroundColor: backgroundColor);

  Future<void> _editRate() async {
    final l10n = AppLocalizations.of(context);
    if (widget.cardLayout) {
      final entered = await showBeeDialog<String>(context,
          title: l10n.txRateLabel,
          child: BeeValidatedInput(
              label: l10n.txRateLabel,
              initial: _rateStr ?? _currentRate()?.toStringAsPrecision(6) ?? '',
              helper:
                  '1 ${_txCurrency()} = ? ${ref.read(currentLedgerCurrencyProvider)}',
              confirmLabel: l10n.commonConfirm,
              cancelLabel: l10n.commonCancel,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              validate: (text) {
                final value = double.tryParse(text);
                return value != null && value.isFinite && value > 0
                    ? null
                    : l10n.v4RateInvalid;
              },
              onCancel: () => Navigator.pop(context),
              onConfirm: (value) => Navigator.pop(context, value)));
      if (entered != null && mounted) {
        setState(() {
          _rateStr = entered;
          _rateManuallySet = true;
        });
      }
      return;
    }
    final ctrl = TextEditingController(
        text: _rateStr ?? _currentRate()?.toStringAsPrecision(6) ?? '');
    final entered = await showDialog<String>(
      context: context,
      builder: (dctx) => _editorDialog(
        title: Text(l10n.txRateLabel),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText:
                '1 ${_txCurrency()} = ? ${ref.read(currentLedgerCurrencyProvider)}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx),
            child: Text(AppLocalizations.of(dctx).commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dctx, ctrl.text.trim()),
            child: Text(AppLocalizations.of(dctx).commonConfirm),
          ),
        ],
      ),
    );
    if (entered == null || !mounted) return;
    final v = double.tryParse(entered);
    if (v == null || !v.isFinite || v <= 0) return;
    setState(() {
      _rateStr = entered;
      _rateManuallySet = true;
    });
  }

  /// 币种标(金额表达式最左):点开即选(币种优先联动:选后账户重置、账户
  /// 列表按新币种过滤)。转账不显示:转账币种恒=账户币种,选了也会被忽略。
  Widget _buildCurrencyChip(BuildContext context) {
    final transfer = widget.transactionKind == 'transfer';
    if (transfer && !widget.cardLayout) return const SizedBox.shrink();
    ref.watch(currentLedgerCurrencyProvider);
    final currency = _txCurrency();
    return RecordingCurrencyControl(
        currency: currency,
        onTap: transfer ? null : _pickCurrency,
        legacy: !widget.cardLayout,
        leading: widget.cardLayout
            ? null
            : currencyFlag(context, currency,
                width: 19, height: 14, radius: 4));
  }

  /// 折算预览(仅外币时出现,金额下方右对齐一行,反馈9):`≈ 86.40 CNY`。
  /// 汇率数字不展示(自动拉取内部使用);获取失败时本行变错误提示,可点手填(L8)。
  Widget _buildCurrencySection(BuildContext context,
      {bool compactInline = false}) {
    if (widget.transactionKind == 'transfer' && !widget.cardLayout) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final ledgerBase = ref.watch(currentLedgerCurrencyProvider);
    ref.watch(effectiveRatesForLedgerProvider);
    final txCurrency = _txCurrency();
    final isForeign = txCurrency != ledgerBase;
    if (!isForeign) return const SizedBox.shrink();

    final rate = _currentRate();
    if (rate == null && !_fetchingRate) {
      // Foreign currency without rate -> automatically fetch once (post-frame prevents side effects during build; idempotent within method to prevent duplicates)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeAutoFetchRate();
      });
    }
    final amount = _calc.effectiveTotal.abs();
    final preview =
        (rate != null && rate > 0 && amount.isFinite) ? (amount * rate) : null;
    final rateMissing = rate == null && !_fetchingRate;

    if (widget.cardLayout) {
      return RecordingConversionSummary(
          key: const ValueKey('recording-conversion'),
          label:
              compactInline ? '' : l10n.v4RecordingConvertedLabel(ledgerBase),
          value: preview != null
              ? (compactInline
                  ? l10n.txConvertedPreview(
                      preview.toStringAsFixed(2), ledgerBase)
                  : '≈ ${getCurrencySymbol(ledgerBase)}${preview.toStringAsFixed(2)}')
              : _fetchingRate
                  ? '…'
                  : (compactInline
                      ? '${l10n.txRateLabel} $ledgerBase'
                      : l10n.txRateMissingHint),
          isError: rateMissing,
          onTap: _editRate);
    }

    return RecordingConversionHint(
        text: preview != null
            ? l10n.txConvertedPreview(preview.toStringAsFixed(2), ledgerBase)
            : _fetchingRate
                ? '≈ … $ledgerBase'
                : l10n.txRateMissingHint,
        error: rateMissing,
        onTap: rateMissing ? _editRate : null);
  }

  String? _recordedAmountHint(double total) {
    if (!total.isFinite || total == 0) return null;
    if (total > 0 && !_calc.recordedAmountDiffersFromInput) return null;
    final symbol = getDistinctCurrencySymbol(_txCurrency());
    final amount = RecordingAmountCalculator.formatRecordedAmount(total);
    return AppLocalizations.of(context)
        .v4RecordingActualAmount('$symbol$amount');
  }

  void _append(String s) {
    setState(() => _calc.append(s));
    SystemSound.play(SystemSoundType.click);
  }

  void _backspace() {
    setState(() => _calc.backspace());
    SystemSound.play(SystemSoundType.click);
  }

  Future<void> _submit({required bool continueAdding}) async {
    if (_isSubmitting || !mounted || !widget.canSubmit) return;
    if (widget.cardLayout &&
        _selectedAccountId != null &&
        _selectedAccountCurrency == null) {
      return;
    }

    final total = _calc.effectiveTotal;
    if (!total.isFinite || total.abs() <= 0) return;

    setState(() => _isSubmitting = true);

    // v30: base currency snapshot. Foreign currency and invalid rate -> block (L8).
    final txCurrency = _txCurrency();
    final ledgerBase = ref.read(currentLedgerCurrencyProvider);
    double? nativeAmount;
    if (txCurrency == ledgerBase) {
      nativeAmount = total.abs();
    } else {
      final rate = _currentRate();
      if (rate == null || rate <= 0) {
        if (mounted) {
          setState(() => _isSubmitting = false);
          showBeeToast(context, AppLocalizations.of(context).txRateMissingHint,
              tone: BeeTone.warning);
        }
        return;
      }
      nativeAmount = total.abs() * rate;
    }
    if (!nativeAmount.isFinite) {
      setState(() => _isSubmitting = false);
      showBeeToast(context, AppLocalizations.of(context).v4RecordingSaveFailed,
          tone: BeeTone.error);
      return;
    }

    HapticFeedback.lightImpact();
    SystemSound.play(SystemSoundType.click);
    try {
      await widget.onSubmit((
        amount: total.abs(), // always positive
        continueAdding: continueAdding,
        note: _noteCtrl.text.isEmpty ? null : _noteCtrl.text,
        date: _date,
        accountId: _selectedAccountId,
        tagIds: _selectedTagIds,
        pendingAttachments: _pendingAttachments,
        excludeFromStats: _excludeFromStats,
        excludeFromBudget: (widget.transactionKind == 'expense' ||
                widget.transactionKind == 'transfer') &&
            _excludeFromBudget,
        currencyCode: txCurrency,
        nativeAmount: nativeAmount,
      ));
    } catch (e, st) {
      logger.error('Recording', 'Failed to save transaction', e, st);
      if (mounted) {
        showBeeToast(
            context, AppLocalizations.of(context).v4RecordingSaveFailed,
            tone: BeeTone.error);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  // Old _toggleSign is deprecated, sign is determined by category meaning

  // _setToday removed, changed to tapping calendar button to select date

  void _pickDate() async {
    // Close keyboard to prevent keyboard from popping up again after selecting date
    FocusManager.instance.primaryFocus?.unfocus();

    // Wait for keyboard to completely close
    await Future.delayed(const Duration(milliseconds: 100));

    if (!mounted) return;

    final showTime = ref.read(showTransactionTimeProvider);

    if (showTime) {
      // When show time feature is enabled, use two-step selector (date first, then time)
      final res = await showWheelDateTimePicker(
        context,
        initial: _date,
        maxDate: DateTime.now(),
      );
      if (res != null && mounted) setState(() => _date = res);
    } else {
      // Normal mode, select date only
      final res = await showWheelDatePicker(
        context,
        initial: _date,
        mode: WheelDatePickerMode.ymd,
        maxDate: DateTime.now(),
      );
      if (res != null && mounted) setState(() => _date = res);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;

    // If note box has focus and keyboard pops up, fixed add 100 padding
    final extraPadding =
        (_noteFieldHasFocus && keyboardHeight > 0) ? 100.0 : 0.0;

    void applyOp(String op) {
      _calc.applyOperator(op);
      HapticFeedback.selectionClick();
      SystemSound.play(SystemSoundType.click);
      setState(() {});
    }

    // Calculate equals: complete current operation, store result in input string, clear operation state
    void applyEquals() {
      if (!_calc.applyEquals()) return; // no operator, do not execute
      HapticFeedback.selectionClick();
      SystemSound.play(SystemSoundType.click);
      setState(() {});
    }

    String fmtDate(DateTime d) => '${d.year}/${d.month}/${d.day}';
    String fmtTime(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';
    final showTime = ref.watch(showTransactionTimeProvider);

    if (widget.cardLayout) {
      return _buildCardLayout(context, applyOp, applyEquals);
    }

    return SafeArea(
      top: false,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 100),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + extraPadding,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RecordingLegacyAmount(
                amount: _calc.legacyAmountText,
                currency: _buildCurrencyChip(context),
                authors: widget.editingTransactionId == null
                    ? null
                    : _TxAuthorAvatars(
                        editingTransactionId: widget.editingTransactionId!),
                accumulated: _calc.legacyAccumulatedText,
                operator: _calc.hasOperator
                    ? RecordingAmountCalculator.operatorGlyph(_calc.operator!)
                    : null,
                result: _calc.legacyResultText,
                recordedAmountHint: _recordedAmountHint(_calc.effectiveTotal),
                conversion: _buildCurrencySection(context)),
            const SizedBox(height: 10),
            RecordingNoteField(
                focusNode: _noteFocusNode,
                controller: _noteCtrl,
                hint: AppLocalizations.of(context).commonNoteHint,
                inline: false,
                historyLabel:
                    AppLocalizations.of(context).appearanceNoteHistory,
                onHistory: _frequentNotes.isEmpty
                    ? null
                    : () async {
                        await showDialog(
                            context: context,
                            builder: (context) => NotePickerDialog(
                                ledgerId: widget.ledgerId,
                                categoryId: widget.categoryId,
                                categorySyncId: widget.categorySyncId,
                                onNotePicked: (note) => setState(() {
                                      _noteCtrl.text = note;
                                      _noteCtrl.selection =
                                          TextSelection.collapsed(
                                              offset: note.length);
                                    })));
                      }),
            // Account selection (shown only when enabled)
            if (widget.showAccountPicker) ...[
              const SizedBox(height: 8),
              Consumer(
                builder: (context, ref, child) {
                  // Check if account feature is enabled
                  final accountFeatureAsync =
                      ref.watch(accountFeatureEnabledProvider);
                  return accountFeatureAsync.when(
                    data: (enabled) {
                      if (!enabled) return const SizedBox.shrink();

                      // Use new horizontal scrolling account selector
                      return AccountSelector(
                        selectedAccountId: _selectedAccountId,
                        ledgerId: widget.ledgerId,
                        // Currency priority linkage: account list only shows accounts with currently selected currency
                        filterCurrency: _txCurrency(),
                        // 账户隐藏(#240)E1 钉住:该笔交易本来挂的账户(编辑
                        // 态)若已被隐藏,选择器补回并打灰标,可原样保存。
                        pinnedAccountId: widget.initialAccountId,
                        onAccountSelected: (accountId) {
                          setState(() {
                            _accountChoiceTouched = true;
                            _selectedAccountId = accountId;
                            _selectedAccountCurrency = null; // async refresh
                          });
                          if (accountId != null) {
                            _loadAccountCurrency(accountId);
                          }
                        },
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                  );
                },
              ),
            ],
            // Tag and attachment selection area (single line)
            const SizedBox(height: 8),
            _buildTagAndAttachmentRow(),
            const SizedBox(height: 10),
            RecordingLegacyKeypad(
                onDigit: _append,
                onBackspace: _backspace,
                onOperator: applyOp,
                firstMultiplies: _mulKey1,
                secondDivides: _mulKey2,
                onToggleFirst: () => setState(() => _mulKey1 = !_mulKey1),
                onToggleSecond: () => setState(() => _mulKey2 = !_mulKey2),
                onDate: () {
                  SystemSound.play(SystemSoundType.click);
                  _pickDate();
                },
                dateLabel: fmtDate(_date),
                timeLabel: showTime ? fmtTime(_date) : null,
                calculating: _calc.hasOperator,
                saving: _isSubmitting,
                enabled:
                    (_calc.hasOperator || _calc.currentInputValue.abs() > 0) &&
                        !_isSubmitting,
                continueAdding: widget.allowContinueAdding,
                finishLabel: AppLocalizations.of(context).commonFinish,
                doubleTapLabel:
                    AppLocalizations.of(context).transactionDoubleTapHint,
                onFinish: () {
                  if (_calc.hasOperator) {
                    applyEquals();
                    return;
                  }
                  if (!widget.allowContinueAdding) {
                    _submit(continueAdding: false);
                    return;
                  }
                  if (_finishTapTimer != null) {
                    _finishTapTimer!.cancel();
                    _finishTapTimer = null;
                    _submit(continueAdding: true);
                    return;
                  }
                  _finishTapTimer =
                      Timer(const Duration(milliseconds: 300), () {
                    _finishTapTimer = null;
                    _submit(continueAdding: false);
                  });
                }),
          ],
        ),
      ),
    );
  }

  bool get _hasCardDraft =>
      widget.externalDraftChanged ||
      _calc.hasOperator ||
      _calc.currentInputValue != (widget.initialAmount ?? 0) ||
      _noteCtrl.text != (widget.initialNote ?? '') ||
      _selectedAccountId != widget.initialAccountId ||
      _pickedCurrency != widget.initialCurrencyCode?.toUpperCase() ||
      _date != widget.initialDate ||
      _pendingAttachments.isNotEmpty ||
      _excludeFromStats != widget.initialExcludeFromStats ||
      _excludeFromBudget != widget.initialExcludeFromBudget ||
      _selectedTagIds.length != (widget.initialTagIds?.length ?? 0) ||
      !_selectedTagIds.toSet().containsAll(widget.initialTagIds ?? []);

  Future<void> _confirmCardDiscard() async {
    if (_isSubmitting || _discardConfirmed) return;
    // Android may deliver the same back action after hiding the IME. Dismiss
    // inline editing first, keeping the draft and custom keypad in place.
    if (_noteFocusNode.hasFocus) {
      _noteFocusNode.unfocus();
      return;
    }
    final l10n = AppLocalizations.of(context);
    final discard = await showDialog<bool>(
        context: context,
        builder: (context) => _editorDialog(
              title: Text(l10n.v4RecordingDiscardTitle),
              content: Text(l10n.v4RecordingDiscardMessage),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(l10n.commonCancel)),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(l10n.commonConfirm)),
              ],
            ));
    if (discard != true || !mounted) return;
    setState(() => _discardConfirmed = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  void _clearCardAmount() => setState(_calc.clear);

  Future<void> showRecordingOptions() =>
      _showFlagsDialog(showCategoryPreferences: true);

  Future<void> _pickCardAccount() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showBeeSheet<void>(
      context,
      title: AppLocalizations.of(context).accountSelectTitle,
      child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .55,
          child: AccountSelector(
              expandedPicker: true,
              selectedAccountId: _selectedAccountId,
              ledgerId: widget.ledgerId,
              filterCurrency: _txCurrency(),
              pinnedAccountId: widget.initialAccountId,
              onAccountSelected: (id) {
                setState(() {
                  _accountChoiceTouched = true;
                  _selectedAccountId = id;
                  _selectedAccountCurrency = null;
                });
                if (id != null) _loadAccountCurrency(id);
                Navigator.pop(context);
              })),
    );
  }

  Future<void> _pickCardHistory() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showDialog<void>(
        context: context,
        builder: (_) => NotePickerDialog(
            useV4: true,
            ledgerId: widget.ledgerId,
            categoryId: widget.categoryId,
            categorySyncId: widget.categorySyncId,
            onNotePicked: (note) => setState(() {
                  _noteCtrl.text = note;
                  _noteCtrl.selection =
                      TextSelection.collapsed(offset: note.length);
                })));
  }

  Future<void> _pickCardTags() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result =
        await TagSelector.show(context, selectedTagIds: _selectedTagIds);
    if (result != null && mounted) setState(() => _selectedTagIds = result);
  }

  Future<void> _pickCardLedger() async {
    if (widget.onLedgerChanged == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final l10n = AppLocalizations.of(context);
    final selected = await showBeeSheet<int>(
      context,
      title: l10n.homeSwitchLedger,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .55,
        child: Consumer(
            builder: (context, ref, _) => ref.watch(ledgersStreamProvider).when(
                  skipLoadingOnReload: true,
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => Center(child: Text(l10n.commonFailed)),
                  data: (ledgers) => BeeLedgerPicker(
                      ledgers: ledgers
                          .map((ledger) => BeeLedgerChoice(
                              id: '${ledger.id}',
                              name: ledger.name,
                              currency: ledger.currency))
                          .toList(),
                      currentId: '${widget.ledgerId}',
                      searchLabel: l10n.commonSearch,
                      emptyLabel: l10n.ledgersEmpty,
                      currentLabel: l10n.commonCurrent,
                      onSelected: (id) =>
                          Navigator.pop(context, int.parse(id))),
                )),
      ),
    );
    if (!mounted || selected == null || selected == widget.ledgerId) return;
    if (_hasCardDraft) {
      final discard = await showDialog<bool>(
          context: context,
          builder: (context) => _editorDialog(
                  title: Text(
                      AppLocalizations.of(context).v4RecordingDiscardTitle),
                  content: Text(
                      AppLocalizations.of(context).v4RecordingDiscardMessage),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(AppLocalizations.of(context).commonCancel)),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child:
                            Text(AppLocalizations.of(context).commonConfirm)),
                  ]));
      if (discard != true || !mounted) return;
    }
    await widget.onLedgerChanged!(selected);
  }

  Widget _buildCardLayout(BuildContext context, ValueChanged<String> applyOp,
      VoidCallback applyEquals) {
    final l10n = AppLocalizations.of(context);
    final total = _calc.effectiveTotal;
    final valid = widget.canSubmit &&
        total.isFinite &&
        total.abs() > 0 &&
        !_isSubmitting &&
        (_selectedAccountId == null || _selectedAccountCurrency != null);
    final ledger = ref.watch(ledgerByIdProvider(widget.ledgerId)).valueOrNull;
    final accountsEnabled = widget.showAccountPicker &&
        (ref.watch(accountFeatureEnabledProvider).valueOrNull ?? false);
    final account = _selectedAccountId == null
        ? null
        : ref.watch(_recordingAccountProvider(_selectedAccountId!)).valueOrNull;
    final tags =
        (ref.watch(tagsForCurrentLedgerProvider).valueOrNull ?? <Tag>[])
            .where((tag) => _selectedTagIds.contains(tag.id))
            .toList();
    final savedAttachments = widget.editingTransactionId == null
        ? <TransactionAttachment>[]
        : ref
                .watch(transactionAttachmentsProvider(
                    widget.editingTransactionId!))
                .valueOrNull ??
            <TransactionAttachment>[];
    final attachmentCount =
        savedAttachments.length + _pendingAttachments.length;
    final amount = _calc.cardDisplayText;
    Widget meta(String key, String icon, String label, VoidCallback onTap,
            {Widget? child}) =>
        RecordingMetaControl(
            key: ValueKey(key),
            label: label,
            icon: icon,
            onTap: onTap,
            fontSize: MediaQuery.sizeOf(context).width <= 340 ? 11 : 12,
            child: child);
    final editingText = widget.systemKeyboardVisible;
    // Use the full safe viewport, so opening the IME never switches density and
    // removes a focused inline field on a tall phone.
    final compact = MediaQuery.sizeOf(context).height -
            MediaQuery.viewPaddingOf(context).vertical <
        720;
    final noteExpanded = !compact || _cardNoteExpanded;
    final recordedAmountHint = _recordedAmountHint(total);
    final isForeign = _txCurrency() != ref.watch(currentLedgerCurrencyProvider);
    final narrow = MediaQuery.sizeOf(context).width <= 340;
    final dateLabel =
        '${narrow ? '${_date.month}.${_date.day.toString().padLeft(2, '0')}' : DateFormat.MMMd(l10n.localeName).format(_date)}${ref.watch(showTransactionTimeProvider) ? ' ${_date.hour.toString().padLeft(2, '0')}:${_date.minute.toString().padLeft(2, '0')}' : ''}';
    Widget metadata(Widget? categoryAction) => RecordingDetailsCard(
          categoryAction: categoryAction,
          noteExpanded: noteExpanded,
          noteToggle: compact
              ? RecordingNoteToggle(
                  key: const ValueKey('recording-note-compact'),
                  label: l10n.commonNoteHint,
                  expanded: noteExpanded,
                  onTap: () {
                    if (noteExpanded) _noteFocusNode.unfocus();
                    setState(() => _cardNoteExpanded = !noteExpanded);
                    if (!noteExpanded) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _noteFocusNode.requestFocus();
                      });
                    }
                  })
              : null,
          note: RecordingNoteField(
              fieldKey: const ValueKey('recording-note'),
              focusNode: _noteFocusNode,
              controller: _noteCtrl,
              hint: l10n.commonNoteHint,
              onChanged: (_) => setState(() {}),
              historyLabel: l10n.appearanceNoteHistory,
              historyKey: const ValueKey('recording-note-history'),
              onHistory: _pickCardHistory),
          attachment: RecordingAttachmentControl(
              key: const ValueKey('recording-attachments'),
              label:
                  '${l10n.attachmentAdd}${attachmentCount == 0 ? '' : ' · $attachmentCount'}',
              count: attachmentCount,
              onTap: () => _handleAttachmentTap(savedAttachments)),
          account: accountsEnabled
              ? RecordingAccountControl(
                  key: const ValueKey('recording-account'),
                  label: account?.name ?? l10n.accountNone,
                  onTap: _pickCardAccount,
                  fontSize: narrow ? 11 : 12,
                  icon: account == null
                      ? null
                      : AccountTypeIcon(type: account.type, size: 18))
              : null,
          date: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: narrow ? 83 : 115),
              child: meta('recording-date', narrow ? '' : 'CalendarDays',
                  dateLabel, _pickDate)),
          tags: Align(
              alignment: Alignment.centerRight,
              widthFactor: noteExpanded ? null : 1,
              child: meta(
                  'recording-tags',
                  tags.isEmpty ? 'Tag' : '',
                  compact && !noteExpanded ? '' : l10n.tagSelectTitle,
                  _pickCardTags,
                  child: tags.isEmpty
                      ? null
                      : RecordingTagSummary(
                          count: tags.length,
                          first: BeeTag(
                              tag: _tagPresentation(tags.first),
                              compact: true)))),
        );

    final fallback = widget.moreCategoriesFallback;
    final details = fallback == null
        ? metadata(null)
        : ValueListenableBuilder<VoidCallback?>(
            valueListenable: fallback,
            builder: (context, action, child) => metadata(action == null
                ? null
                : RecordingMoreCategoriesButton(onPressed: action)));
    return PopScope(
      canPop: !_isSubmitting && (_discardConfirmed || !_hasCardDraft),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _confirmCardDiscard();
      },
      child: AbsorbPointer(
        absorbing: _isSubmitting,
        child: LayoutBuilder(builder: (context, constraints) {
          // SafeArea 已消费外层 padding，直接按当前剩余高度判断是否合并辅助行，
          // 同时覆盖系统键盘弹出与短屏叠加安全区且备注展开的场景。
          final mergeThreshold = noteExpanded ? 464.0 : 415.0;
          final singleAuxiliaryRow = editingText ||
              (compact &&
                  constraints.hasBoundedHeight &&
                  constraints.maxHeight < mergeThreshold);
          final compactConversion =
              singleAuxiliaryRow && recordedAmountHint != null && isForeign;
          final amountCard = RecordingAmountCard(
              compact: compact,
              singleAuxiliaryRow: singleAuxiliaryRow,
              currency: _buildCurrencyChip(context),
              symbol: _txCurrency() == 'USD'
                  ? 'US\$'
                  : getCurrencySymbol(_txCurrency()),
              ledger: RecordingLedgerControl(
                  key: const ValueKey('recording-ledger'),
                  name: ledger?.name ?? '',
                  onTap:
                      widget.onLedgerChanged == null ? null : _pickCardLedger),
              amount: amount,
              recordedAmountHint: recordedAmountHint,
              hint: !_calc.hasOperator || !total.isFinite
                  ? l10n.v4RecordingCalculationHint
                  : '= ${total.abs().toStringAsFixed(2)}',
              conversion: isForeign
                  ? _buildCurrencySection(context,
                      compactInline: compactConversion)
                  : null);
          return RecordingFrame(
              amount: amountCard,
              details: details,
              category: widget.categorySection ?? const SizedBox.shrink(),
              fitCategory: fallback != null,
              authors: widget.editingTransactionId == null
                  ? null
                  : _TxAuthorAvatars(
                      editingTransactionId: widget.editingTransactionId!),
              compact: compact,
              narrow: narrow,
              transfer: widget.transactionKind == 'transfer',
              keyboardVisible: editingText,
              compactSpacing: recordedAmountHint != null,
              transparentDock: PageSkinBackdropScope.contains(context),
              keypad: RecordingKeypad(
                  compact: compact,
                  onDigit: _append,
                  onOperator: applyOp,
                  onBackspace: _backspace,
                  onClear: _clearCardAmount,
                  deleteLabel: l10n.commonDelete),
              actions: RecordingActions(
                  showSaveNext: widget.allowContinueAdding,
                  saveNextLabel: l10n.v4RecordingSaveNext,
                  onSaveNext:
                      valid ? () => _submit(continueAdding: true) : null,
                  onEquals: applyEquals,
                  saving: _isSubmitting,
                  saveLabel: widget.canSubmit
                      ? l10n.commonSave
                      : widget.blockedSubmitLabel ??
                          l10n.v4RecordingSelectCategory,
                  onSave: valid ? () => _submit(continueAdding: false) : null));
        }),
      ),
    );
  }

  /// Build tag and attachment selection row (displayed in a single line)
  Widget _buildTagAndAttachmentRow() {
    // §7 共享账本:用按当前 ledger 过滤后的 tags(Editor 视角下走 SharedLedgerTags,
    // synthetic id 跟 tag picker 一致),否则编辑模式 tx 已选的 synthetic id 在
    // 主表里找不到,显示"无标签"。
    final allTagsAsync = ref.watch(tagsForCurrentLedgerProvider);
    final allTags = allTagsAsync.valueOrNull ?? [];

    // Get selected tag details
    final selectedTags =
        allTags.where((t) => _selectedTagIds.contains(t.id)).toList();

    // Get attachment count
    if (widget.editingTransactionId != null) {
      final attachmentsAsync = ref
          .watch(transactionAttachmentsProvider(widget.editingTransactionId!));
      // Also use valueOrNull to avoid flickering
      final attachments = attachmentsAsync.valueOrNull ?? [];
      final totalCount = attachments.length + _pendingAttachments.length;
      return _buildRowContent(selectedTags, totalCount, attachments);
    }
    return _buildRowContent(selectedTags, _pendingAttachments.length, []);
  }

  Future<void> _showFlagsDialog({bool showCategoryPreferences = false}) async {
    if (widget.transactionKind == 'transfer') return;
    final l10n = AppLocalizations.of(context);
    final primary = ref.read(displaySkinPrimaryColorProvider);
    final showBudget = widget.transactionKind == 'expense';

    bool stats = _excludeFromStats;
    bool budget = _excludeFromBudget;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final titleSize = 15.0.scaled(context, ref);
            final headingStyle = TextStyle(
              color: BeeTokens.textPrimary(context),
              fontSize: titleSize,
              fontWeight: FontWeight.w600,
            );
            final flags = RecordingFlagsForm(
              titleSize: titleSize,
              hintSize: 12.0.scaled(context, ref),
              options: [
                RecordingFlagOption(
                  title: l10n.txFlagExcludeFromStats,
                  hint: l10n.txFlagExcludeFromStatsHint,
                  value: stats,
                  onChanged: (value) {
                    setDialogState(() => stats = value);
                    setState(() => _excludeFromStats = value);
                  },
                ),
                if (showBudget)
                  RecordingFlagOption(
                    title: l10n.txFlagExcludeFromBudget,
                    hint: l10n.txFlagExcludeFromBudgetHint,
                    value: budget,
                    onChanged: (value) {
                      setDialogState(() => budget = value);
                      setState(() => _excludeFromBudget = value);
                    },
                  ),
              ],
            );
            return _editorDialog(
              backgroundColor: BeeTokens.surface(context),
              title: Text(
                showCategoryPreferences
                    ? l10n.txFlagMoreOptions
                    : l10n.txFlagDialogTitle,
                style:
                    headingStyle.copyWith(fontSize: 17.0.scaled(context, ref)),
              ),
              content: showCategoryPreferences
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _RecordingCategoryPreferenceControl<int>(
                          heading: l10n.v4RecordingCategoryColumns,
                          headingStyle: headingStyle,
                          hint: l10n.v4RecordingCategoryColumnsScope,
                          items: [
                            BeeSegment(4, l10n.v4RecordingCategoryColumnsFour),
                            BeeSegment(5, l10n.v4RecordingCategoryColumnsFive),
                          ],
                          preference: recordingCategoryColumnsProvider,
                          defaultValue: 4,
                          save: (ref, value) => ref
                              .read(recordingCategoryColumnsProvider.notifier)
                              .setColumns(value),
                        ),
                        const SizedBox(height: 14),
                        _RecordingCategoryPreferenceControl<
                            RecordingCategorySort>(
                          heading: l10n.v4RecordingCategorySort,
                          headingStyle: headingStyle,
                          hint: l10n.v4RecordingCategorySortHint,
                          items: [
                            BeeSegment(RecordingCategorySort.custom,
                                l10n.v4RecordingCategorySortCustom),
                            BeeSegment(RecordingCategorySort.count,
                                l10n.v4RecordingCategorySortCount),
                            BeeSegment(RecordingCategorySort.recent,
                                l10n.v4RecordingCategorySortRecent),
                          ],
                          preference: recordingCategorySortProvider,
                          defaultValue: RecordingCategorySort.custom,
                          save: (ref, value) => ref
                              .read(recordingCategorySortProvider.notifier)
                              .setSort(value),
                        ),
                        const Divider(height: 24),
                        Text(l10n.txFlagDialogTitle, style: headingStyle),
                        flags,
                      ],
                    )
                  : flags,
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    l10n.commonConfirm,
                    style: TextStyle(color: primary),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  BeeTagData _tagPresentation(Tag tag) {
    final hex = tag.color?.replaceFirst('#', '');
    final parsed = hex == null
        ? null
        : int.tryParse(hex.length == 6 ? 'ff$hex' : hex, radix: 16);
    return BeeTagData('${tag.id}', tag.name,
        parsed == null ? Theme.of(context).colorScheme.primary : Color(parsed));
  }

  Widget _buildRowContent(List<Tag> selectedTags, int attachmentCount,
      List<TransactionAttachment> savedAttachments) {
    final l10n = AppLocalizations.of(context);
    return RecordingTagAttachmentBar(
      tags: selectedTags
          .map((tag) => BeeTag(tag: _tagPresentation(tag), compact: true))
          .toList(),
      emptyLabel: l10n.tagSelectTitle,
      onTags: () async {
        final result =
            await TagSelector.show(context, selectedTagIds: _selectedTagIds);
        if (result != null) setState(() => _selectedTagIds = result);
      },
      attachmentCount: attachmentCount,
      onAttachments: () => _handleAttachmentTap(savedAttachments),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: _buildFlagIcon()),
    );
  }

  /// 账单标记旗标图标:点击打开标记弹窗。
  /// 可见性:转账(income/expense 均不适用)时整体不渲染。
  /// active 态(任一标记为真)用主题色 + 实心旗;否则与附件图标一致的次级灰 + 空心旗。
  List<Widget> _buildFlagIcon() {
    final kind = widget.transactionKind;
    final showStats = kind != 'transfer';
    final showBudget = kind == 'expense';
    // 两个开关都不适用(转账)→ 不显示旗标触发器
    if (!showStats && !showBudget) return const [];

    final active = _excludeFromStats || _excludeFromBudget;
    return [
      const SizedBox(width: 16),
      RecordingFlagControl(
          active: active,
          label: AppLocalizations.of(context).txFlagDialogTitle,
          onTap: _showFlagsDialog),
    ];
  }

  Future<void> _handleAttachmentTap(
      List<TransactionAttachment> savedAttachments) async {
    final totalCount = savedAttachments.length + _pendingAttachments.length;

    if (totalCount == 0) {
      // No attachments, add directly
      await _showAddAttachmentOptions();
    } else {
      // Has attachments, open preview page (supports adding and deleting)
      final result = await Navigator.push<List<File>?>(
        context,
        MaterialPageRoute(
          builder: (_) => AttachmentPreviewPage(
            attachments: savedAttachments,
            initialIndex: 0,
            allowDelete: true,
            allowAdd: totalCount < AttachmentService.maxAttachments,
            pendingFiles: _pendingAttachments,
            onPendingFilesChanged: (files) {
              if (mounted) setState(() => _pendingAttachments = files);
            },
            transactionId: widget.editingTransactionId,
          ),
        ),
      );
      // If new pending upload file list is returned, update state
      if (result != null) {
        setState(() {
          _pendingAttachments = result;
        });
      }
    }
  }

  Future<void> _showAddAttachmentOptions() async {
    final l10n = AppLocalizations.of(context);
    final service = ref.read(attachmentServiceProvider);
    if (widget.cardLayout) {
      final savedCount = widget.editingTransactionId == null
          ? 0
          : await ref.read(
              attachmentCountProvider(widget.editingTransactionId!).future);
      if (!mounted) return;
      final files = await pickAttachmentFiles(context, ref,
          remaining: AttachmentService.maxAttachments -
              savedCount -
              _pendingAttachments.length);
      if (files.isEmpty || !mounted) return;
      if (widget.editingTransactionId != null) {
        await service.saveAttachments(
            transactionId: widget.editingTransactionId!,
            sourceFiles: files,
            startIndex: savedCount);
        ref.read(attachmentListRefreshProvider.notifier).state++;
      } else {
        setState(
            () => _pendingAttachments = [..._pendingAttachments, ...files]);
      }
      return;
    }
    Future<void> camera() async {
      Navigator.pop(context);
      final file = await service.takePhoto();
      if (file != null && mounted) {
        if (widget.editingTransactionId != null) {
          await service.saveAttachment(
              transactionId: widget.editingTransactionId!,
              sourceFile: file,
              index: 0);
          ref.read(attachmentListRefreshProvider.notifier).state++;
        } else {
          setState(() => _pendingAttachments = [..._pendingAttachments, file]);
        }
      }
    }

    Future<void> gallery() async {
      Navigator.pop(context);
      final files = await service.pickFromGallery(
          maxCount: 9 - _pendingAttachments.length);
      if (files.isNotEmpty && mounted) {
        if (widget.editingTransactionId != null) {
          await service.saveAttachments(
              transactionId: widget.editingTransactionId!,
              sourceFiles: files,
              startIndex: 0);
          ref.read(attachmentListRefreshProvider.notifier).state++;
        } else {
          setState(
              () => _pendingAttachments = [..._pendingAttachments, ...files]);
        }
      }
    }

    await showModalBottomSheet<void>(
        context: context,
        builder: (_) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.camera_alt),
                  title: Text(l10n.attachmentTakePhoto),
                  onTap: camera),
              ListTile(
                  leading: const Icon(Icons.photo_library),
                  title: Text(l10n.attachmentChooseFromGallery),
                  onTap: gallery),
            ])));
  }
}
