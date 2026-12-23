import 'package:beecount_ui/beecount_ui.dart';
import '../../../../utils/format_utils.dart';
import '../../../../styles/tokens.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import '../../../../utils/currencies.dart';
import '../../../shared/selectors/ledger_picker_sheet.dart';
import 'dart:io' show File;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'mine_avatar.dart';
import '../../../../providers.dart';
import '../../../../utils/format_money.dart';
import '../../../../services/system/logger_service.dart';
import '../../../../services/ui/avatar_service.dart';
import '../../../../providers/avatar_providers.dart';
import '../../../../providers/sync_providers.dart' as sp;
import '../../../../l10n/app_localizations.dart';

/// Profile edits retain the existing avatar, nickname and cloud update services.
class _EditDisplayNameDialog extends StatefulWidget {
  const _EditDisplayNameDialog({required this.initial});

  final String initial;

  @override
  State<_EditDisplayNameDialog> createState() => _EditDisplayNameDialogState();
}

class _EditDisplayNameDialogState extends State<_EditDisplayNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  final _focus = FocusNode();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BeeDialog(
      title: Text(l10n.mineDisplayNameEditTitle),
      content: BeeField(
        label: l10n.mineDisplayNameHint,
        focusNode: _focus,
        controller: _controller,
        maxLength: 20,
        textInputAction: TextInputAction.done,
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) Navigator.pop(context, v);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonCancel),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) {
            final canSave = value.text.trim().isNotEmpty;
            return TextButton(
              onPressed: canSave
                  ? () => Navigator.pop(context, _controller.text)
                  : null,
              child: Text(l10n.commonSave),
            );
          },
        ),
      ],
    );
  }
}

/// Profile header for the mine page.
class MineProfileBinding extends ConsumerStatefulWidget {
  const MineProfileBinding({super.key});

  @override
  ConsumerState<MineProfileBinding> createState() => MineProfileBindingState();
}

class MineProfileBindingState extends ConsumerState<MineProfileBinding> {
  // Local optimistic state: immediately updated here when the user selects an image,
  // combined with setState to provide zero-latency UI response. After background
  // sync (avatar pulled from BeeCountCloud) hits the disk, it is automatically
  // propagated here via ref.watch(avatarPathProvider); _avatarPath is merely
  // an initial/optimistic override, and avatarPathProvider takes precedence during rendering.
  String? _avatarPath;
  bool _isLoadingAvatar = true;

  @override
  void initState() {
    super.initState();
    _loadAvatar();
  }

  Future<void> _loadAvatar() async {
    final path = await AvatarService.getAvatarPath();
    if (mounted) {
      setState(() {
        _avatarPath = path;
        _isLoadingAvatar = false;
      });
    }
  }

  Future<void> _showProfileOptions() async {
    final l10n = AppLocalizations.of(context);

    final result = await showDialog<String>(
      context: context,
      builder: (context) => BeeDialog(
        title: Text(l10n.mineProfileEditTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BeeMenuRow(
              leading: const BeeLineIcon('PencilLine', size: 19),
              title: l10n.mineDisplayNameEditTitle,
              onTap: () => Navigator.pop(context, 'nickname'),
            ),
            BeeMenuRow(
              leading: const BeeLineIcon('ImagePlus', size: 19),
              title: l10n.mineAvatarFromGallery,
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            BeeMenuRow(
              leading: const BeeLineIcon('Camera', size: 19),
              title: l10n.mineAvatarFromCamera,
              onTap: () => Navigator.pop(context, 'camera'),
            ),
            if (_avatarPath != null)
              BeeMenuRow(
                danger: true,
                leading: const BeeLineIcon('Trash2', size: 19),
                title: l10n.mineAvatarDelete,
                onTap: () => Navigator.pop(context, 'delete'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.commonCancel),
          ),
        ],
      ),
    );

    if (result == null || !mounted) return;

    if (result == 'nickname') {
      await _showEditDisplayName();
      return;
    }

    try {
      if (result == 'gallery') {
        final path = await AvatarService.pickAndSaveAvatar();
        if (mounted && path != null) {
          setState(() => _avatarPath = path);
          ref.invalidate(avatarPathProvider);
          await _syncAvatarToCloud(path);
        }
      } else if (result == 'camera') {
        final path = await AvatarService.takePhotoAndSaveAvatar();
        if (mounted && path != null) {
          setState(() => _avatarPath = path);
          ref.invalidate(avatarPathProvider);
          await _syncAvatarToCloud(path);
        }
      } else if (result == 'delete') {
        await AvatarService.deleteAvatar();
        if (mounted) {
          setState(() => _avatarPath = null);
          ref.invalidate(avatarPathProvider);
        }
      }
    } catch (e) {
      if (!mounted) return;
      showBeeToast(context, '${AppLocalizations.of(context).commonError}: $e',
          tone: BeeTone.error);
    }
  }

  /// Syncs avatar to BeeCount Cloud (via /api/v1/profile/avatar).
  /// Failures are logged only, not blocking the user from using local avatars; skipped for iCloud/WebDAV/Supabase.
  Future<void> _syncAvatarToCloud(String absolutePath) async {
    try {
      final providerInstance =
          await ref.read(sp.beecountCloudProviderInstance.future);
      if (providerInstance == null) {
        logger.debug('avatar_sync', 'Non-BeeCount Cloud mode, skipping avatar cloud sync');
        return;
      }
      final file = File(absolutePath);
      if (!file.existsSync()) {
        logger.warning(
            'avatar_sync', 'upload skipped: file missing $absolutePath');
        return;
      }
      final bytes = await file.readAsBytes();
      final name = absolutePath.split('/').last;
      logger.info('avatar_sync',
          'upload start path=$absolutePath size=${bytes.length}B');
      final result = await providerInstance.uploadMyAvatar(
        bytes: bytes,
        fileName: name,
        mimeType:
            name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg',
      );
      // After a successful upload, immediately push the local remoteVersion to the server's
      // new version to prevent the next bootstrap from triggering a re-download of the
      // just-uploaded avatar.
      await AvatarService.setStoredRemoteVersion(result.avatarVersion);
      logger.info('avatar_sync',
          'upload done server_version=${result.avatarVersion} url=${result.avatarUrl}');
    } catch (e, st) {
      logger.warning('avatar_sync', 'upload failed (non-blocking): $e', st);
    }
  }

  /// Returns a greeting + illustration (sun/moon) + icon color based on local time:
  /// 5-11 Morning / 11-13 Noon / 13-18 Afternoon / 18-23 Evening / 23-5 Night.
  /// Daytime uses the sun (warm amber→orange), evening/night uses the moon (violet/indigo);
  /// icon color does not change with the theme.
  ({String text, IconData icon, Color color}) _greeting(AppLocalizations l10n) {
    final h = DateTime.now().hour;
    if (h >= 5 && h < 11) {
      return (
        text: l10n.mineGreetingMorning,
        icon: Icons.wb_twilight,
        color: const Color(0xFFF59E0B),
      );
    }
    if (h >= 11 && h < 13) {
      return (
        text: l10n.mineGreetingNoon,
        icon: Icons.wb_sunny,
        color: const Color(0xFFF59E0B),
      );
    }
    if (h >= 13 && h < 18) {
      return (
        text: l10n.mineGreetingAfternoon,
        icon: Icons.wb_sunny,
        color: const Color(0xFFF97316),
      );
    }
    if (h >= 18 && h < 23) {
      return (
        text: l10n.mineGreetingEvening,
        icon: Icons.nights_stay,
        color: const Color(0xFF8B5CF6),
      );
    }
    return (
      text: l10n.mineGreetingNight,
      icon: Icons.nightlight_round,
      color: const Color(0xFF818CF8),
    );
  }

  /// Edits user nickname. Saves to displayNameProvider — local persistence and (BeeCount Cloud
  /// mode only) cloud push are handled automatically by the provider's listener. v1 does not support
  /// clearing set nicknames: if trim is empty, no changes are made.
  ///
  /// The controller is held/released by the popup [_EditDisplayNameDialog] itself, not disposed via
  /// `finally { controller.dispose() }` in this async method — otherwise if the popup exit animation
  /// hasn't finished when cancelled and the TextField is still mounted, disposing the controller
  /// triggers a "used after disposed" red screen.
  Future<void> _showEditDisplayName() async {
    final current = ref.read(displayNameProvider);
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _EditDisplayNameDialog(initial: current),
    );
    if (result == null || !mounted) return;
    final name = result.trim();
    if (name.isEmpty || name == current) return; // v1: do not clear; no change, do not write
    ref.read(displayNameProvider.notifier).state = name;
    showBeeToast(context, AppLocalizations.of(context).mineDisplayNameSaved,
        tone: BeeTone.success);
  }

  @override
  Widget build(BuildContext context) {
    final avatarAsync = ref.watch(avatarPathProvider);
    final avatar = avatarAsync.valueOrNull ?? _avatarPath;
    final showAvatarLoading = _isLoadingAvatar && !avatarAsync.hasValue;
    final ledgerId = ref.watch(currentLedgerIdProvider);
    final ledger = ref.watch(currentLedgerProvider).valueOrNull;
    final counts = ref.watch(countsForLedgerProvider(ledgerId)).valueOrNull;
    final balance =
        ref.watch(currentBalanceProvider(ledgerId)).valueOrNull ?? 0.0;
    final hidden = ref.watch(hideAmountsProvider);
    final name = ref.watch(displayNameProvider);
    final l10n = AppLocalizations.of(context);
    final rawAvatar = showAvatarLoading
        ? const CircularProgressIndicator(strokeWidth: 2)
        : avatar == null
            ? const MineDefaultAvatar()
            : Image.file(File(avatar),
                key: ValueKey(avatar),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const MineDefaultAvatar());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      BeeProfile(
          profileLabel: l10n.mineProfileEditTitle,
          editLabel: l10n.mineDisplayNameEditTitle,
          nickname: name.isEmpty ? l10n.appTitle : name,
          greeting: name.isEmpty ? null : _greeting(l10n).text,
          subtitle: l10n.mineSlogan,
          clipAvatar: true,
          avatar: rawAvatar,
          badge: null,
          onEdit: _showEditDisplayName,
          onTap: _showProfileOptions),
      const SizedBox(height: 12),
      BeeLedgerBalance(
        ledger: ledger == null
            ? l10n.ledgersNew
            : translateLedgerName(context, ledger.name),
        amount: formatDisplayAmount(balance,
            currencyCode: ledger?.currency ?? 'INR',
            useCompactFormat: ref.watch(compactAmountProvider),
            isChineseLocale:
                Localizations.localeOf(context).languageCode == 'zh',
            signed: false),
        prefix: getCurrencySymbol(ledger?.currency ?? 'INR'),
        stats: '',
        balanceLabel: l10n.mineCurrentBalance,
        currencyLabel: ledger?.currency ?? 'INR',
        amountColor: balance < 0 ? BeeTokens.error(context) : null,
        days: '${counts?.dayCount ?? 0}',
        count: '${counts?.txCount ?? 0}',
        daysLabel: l10n.sharePosterUnitDay,
        countLabel: l10n.sharePosterUnitCount,
        onCountTap: () => ref.read(bottomTabIndexProvider.notifier).state = 0,
        hidden: hidden,
        privacyLabel: hidden ? l10n.v4AmountsShow : l10n.v4AmountsHide,
        onLedgerTap: () => showLedgerPicker(context),
        onPrivacyTap: () =>
            ref.read(hideAmountsProvider.notifier).state = !hidden,
      ),
    ]);
  }
}
