import 'package:beecount_ui/beecount_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../skins/premium_skins.dart';

String skinPurchaseLabel(
    BuildContext context, PremiumSkins runtime, PremiumSkinCollection pack) {
  if (!runtime.salesEnabledForPack(pack.id)) {
    return skinText(context, 'Not on sale yet', 'Not on sale yet');
  }
  final price = runtime.priceForPack(pack.id);
  if (price == null) {
    return skinText(context, 'Store unavailable', 'Store unavailable');
  }
  if (!runtime.canMakePayments) {
    return skinText(context, 'Purchases restricted on current device', 'Purchases restricted');
  }
  return AppLocalizations.of(context).skinUnlockPack(pack.skins.length, price);
}

String skinPurchaseFeedback(
    BuildContext context, SkinPurchaseResult result, bool owned) {
  return switch (result) {
    SkinPurchaseResult.pending => skinText(context, 'Waiting for payment completion, it will update automatically later',
        'Waiting for payment. Access updates automatically.'),
    SkinPurchaseResult.cancelled =>
      skinText(context, 'Purchase cancelled', 'Purchase cancelled.'),
    SkinPurchaseResult.launched => owned
        ? skinText(
            context, 'Unlocked, you can use this skin after applying.', 'Unlocked. Apply the skin when ready.')
        : skinText(context, 'Confirming purchase, you can restore later.',
            'Confirming the purchase. You can restore it later.'),
    _ => skinText(
        context, 'Store temporarily unavailable, please try again later.', 'The store is unavailable. Try again later.'),
  };
}

/// Both the collection heading and an unowned preview open the same actions.
class SkinStoreActions extends ConsumerWidget {
  const SkinStoreActions(
      {super.key, required this.pack, this.fromPreview = false});

  final PremiumSkinCollection pack;

  final bool fromPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      spacing: 4,
      children: [
        for (final action in _StoreAction.values)
          TextButton(
            key: ValueKey(
                'official-${action.name}-${fromPreview ? 'preview' : pack.id}'),
            style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                minimumSize: const Size(44, 44),
                visualDensity: VisualDensity.standard),
            onPressed: () => showBeeSheet<void>(context,
                title: action.label(context),
                child: _StoreActionBody(action, pack)),
            child: Text(action.label(context),
                style: const TextStyle(fontSize: 12)),
          ),
      ],
    );
  }
}

enum _StoreAction {
  restore,
  redeem;

  String label(BuildContext context) => switch (this) {
        restore => skinText(context, 'Restore purchases', 'Restore purchases'),
        redeem => skinText(context, 'Redeem gift code', 'Redeem an offer code'),
      };
}

enum _StoreStatus { ready, working, success, missing, unavailable }

class _StoreActionBody extends ConsumerStatefulWidget {
  const _StoreActionBody(this.action, this.pack);

  final _StoreAction action;
  final PremiumSkinCollection pack;

  @override
  ConsumerState<_StoreActionBody> createState() => _StoreActionBodyState();
}

class _StoreActionBodyState extends ConsumerState<_StoreActionBody> {
  late var status = restoring ? _StoreStatus.working : _StoreStatus.ready;

  bool get restoring => widget.action == _StoreAction.restore;

  @override
  void initState() {
    super.initState();
    if (restoring) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _run();
      });
    }
  }

  Future<void> _run() async {
    final runtime = ref.read(premiumSkinsProvider);
    if (runtime.collections.isEmpty) {
      setState(() => status = _StoreStatus.unavailable);
      return;
    }
    setState(() => status = _StoreStatus.working);
    var result = _StoreStatus.unavailable;
    try {
      final completed =
          restoring ? await runtime.restore() : await runtime.redeem();
      if (completed) {
        final found = restoring
            ? runtime.collections.any((pack) => runtime.ownsPack(pack.id))
            : runtime.ownsPack(widget.pack.id);
        result = found ? _StoreStatus.success : _StoreStatus.missing;
      }
    } catch (_) {
      // The retry/fallback message below also covers native presentation errors.
    }
    if (mounted) setState(() => status = result);
  }

  String _message(BuildContext context, PremiumSkins runtime) {
    final l = AppLocalizations.of(context);
    final requested = widget.pack.nameOf(context);
    final separator =
        Localizations.localeOf(context).languageCode == 'zh' ? '、' : ', ';
    final owned = runtime.collections
        .where((pack) => runtime.ownsPack(pack.id))
        .map((pack) => pack.nameOf(context))
        .join(separator);
    return switch (status) {
      _StoreStatus.ready => l.skinRedeemDetails,
      _StoreStatus.working => restoring
          ? skinText(context, 'Querying current Apple account purchase history...',
              'Checking purchases for this Apple Account…')
          : skinText(
              context, 'Waiting for App Store redemption result...', 'Waiting for the App Store…'),
      _StoreStatus.success => restoring
          ? [
              if (owned.isNotEmpty) l.skinRestoreOwned(owned),
              if (!runtime.ownsPack(widget.pack.id))
                l.skinRestoreMissingPack(requested),
            ].join(' ')
          : skinText(context, 'Verified collection entitlements, you can select skins to use.',
              'Collection access verified. Choose a skin to apply.'),
      _StoreStatus.missing => restoring
          ? l.skinRestoreMissingPack(requested)
          : skinText(context, 'Entitlements will be synced after successful redemption, or you can restore purchases from the skin list.',
              'After redeeming, access syncs automatically or via Restore Purchases.'),
      _StoreStatus.unavailable => restoring
          ? skinText(context, 'Temporarily unable to restore, please try again later.',
              'Could not restore purchases. Try again later.')
          : skinText(context, 'You can go to the App Store account page to redeem a gift code, then come back and restore purchases.',
              'Redeem in the App Store account page, then return to restore purchases.'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final runtime = ref.watch(premiumSkinsProvider);
    final done = status == _StoreStatus.success ||
        (!restoring && status == _StoreStatus.missing);
    final label = done
        ? MaterialLocalizations.of(context).okButtonLabel
        : restoring
            ? skinText(context, 'Check again', 'Check again')
            : skinText(context, 'Open App Store redemption', 'Open App Store redemption');
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (status == _StoreStatus.working)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(),
            ),
          Semantics(
            liveRegion: true,
            child: Text(_message(context, runtime),
                key: const ValueKey('official-store-message')),
          ),
          if (status != _StoreStatus.working) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: done ? () => Navigator.of(context).pop() : _run,
              child: Text(label),
            ),
          ],
        ],
      ),
    );
  }
}
