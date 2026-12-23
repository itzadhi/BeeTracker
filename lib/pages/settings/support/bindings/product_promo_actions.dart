import 'dart:io' show Platform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../services/system/logger_service.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';

// ============================================================================
// Data + behavior (can be reused by any widget)
// ============================================================================

/// Product meta information (pure data, unrelated to UI)
class ProductPromo {
  /// Logo image asset path (`assets/images/xxx.png`)
  final String logoAsset;

  /// Main title (product name)
  final String title;

  /// Subtitle (one-sentence introduction)
  final String subtitle;

  /// Introduction body (used for the intro dialog, a few lines explaining what the product does). Each product has independent content,
  /// bound to the product, and cannot be placed in the shared ProductPromoTexts (otherwise the BeeDNS dialog
  /// would show the BeeAssets introduction, causing a mismatch).
  final String introBody;

  /// Brand primary color
  final Color brandColor;

  /// App Store ID (pure number, e.g. `6757992815`).
  /// **null = iOS not yet listed**, clicking on iOS devices triggers the "Beta Test Dialog".
  final String? appStoreId;

  /// TestFlight public join URL (`https://testflight.apple.com/join/XXXX`).
  /// **Coexists** with [appStoreId]: When listed, the main button jumps to the App Store, and this is used as a secondary button
  /// to let power users / users wanting the latest build install the pre-release via TestFlight. null = do not display
  /// TestFlight entry. Only displayed on iOS devices.
  final String? testFlightUrl;

  /// Google Play full URL.
  /// **null = Android not yet listed**, clicking on Android devices triggers the "Beta Test Dialog".
  final String? googlePlayUrl;

  /// Official website URL (complete, including https://). Needed in any state (used by the "Go to Website" button in the dialog).
  final String websiteUrl;

  /// Beta application email address (recipient)
  final String contactEmail;

  /// List of screenshot asset paths. Thumbnails are displayed horizontally in the intro dialog, tapping any opens a full-screen preview.
  /// When the list is empty, the dialog does not show the screenshot section.
  final List<String> screenshotAssets;
  final BeePromotionVisual visual;

  const ProductPromo({
    required this.logoAsset,
    required this.title,
    required this.subtitle,
    required this.introBody,
    required this.brandColor,
    this.appStoreId,
    this.testFlightUrl,
    this.googlePlayUrl,
    required this.websiteUrl,
    required this.contactEmail,
    this.screenshotAssets = const [],
    this.visual = BeePromotionVisual.bars,
  });
}

/// Localized copy for the introduction dialog (passed by the caller according to i18n).
/// All products share the same set of copy — only the parts where the product name is interpolated (emailSubject / emailBody)
/// are injected via placeholders. **Product-dimension content** (introBody / title / subtitle / brand
/// color) resides in the [ProductPromo] data class, not here.
class ProductPromoTexts {
  /// Beta application title (used for the subtitle in Android unlisted scenarios)
  final String betaDialogTitle;

  /// Beta application description (used for the expanded beta instructions + application conditions in unlisted scenarios)
  final String betaDialogMessage;

  /// "Application Email" label
  final String emailLabel;

  /// Copy success toast
  final String copiedToast;

  /// Toast when email app is unavailable
  final String mailUnavailableToast;

  /// "Apply for Beta" button (shown when Android is not listed)
  final String emailButton;

  /// "Go to Website" button (always shown)
  final String websiteButton;

  /// "Go to App Store" button (shown on listed platforms, primary action)
  final String openStoreButton;

  /// "TestFlight Beta" button (shown on iOS + when testFlightUrl is non-empty; App Store and
  /// TestFlight coexist, with the former as primary and latter as secondary)
  final String testFlightButton;
  final String emailSubject;
  final String emailBody;

  const ProductPromoTexts({
    required this.betaDialogTitle,
    required this.betaDialogMessage,
    required this.emailLabel,
    required this.copiedToast,
    required this.mailUnavailableToast,
    required this.emailButton,
    required this.websiteButton,
    required this.openStoreButton,
    required this.testFlightButton,
    required this.emailSubject,
    required this.emailBody,
  });
}

/// Product promotion click launcher. **Pure logic**, callable by any widget.
///
/// By default, pops the "Intro Dialog" (product description + action button group), giving the user an intermediate step of view intro → decide →
/// action, making the feel smoother rather than shoving ads aggressively.
///
/// The dialog displays different primary actions based on platform + listing status:
/// - iOS + appStoreId non-empty / Android + googlePlayUrl non-empty → Main button "Go to App Store"
/// - Current platform unlisted → Main button "Apply for Beta" (expands email card + beta instructions)
/// - "Go to Website" is always shown as a secondary button
///
/// `directLaunchIfAvailable: true`: Listed platforms skip the intro dialog and jump directly to the store; unlisted
/// platforms still use the dialog (since there is nowhere to jump). **Reserved as a switch for future reversion to direct jumps**, defaulting to the dialog.
class ProductPromoLauncher {
  ProductPromoLauncher._();

  static Future<void> open(
    BuildContext context,
    ProductPromo info,
    ProductPromoTexts texts, {
    bool directLaunchIfAvailable = false,
  }) async {
    if (directLaunchIfAvailable) {
      final storeUri = _resolveStoreUri(info);
      if (storeUri != null) {
        await _tryOpenUrl(storeUri);
        return;
      }
      // Current platform is unlisted; even if direct launch is requested, it can only use the dialog (no store to jump to)
    }
    if (!context.mounted) return;
    await _showIntroDialog(context, info, texts);
  }

  static Future<void> _showIntroDialog(
    BuildContext context,
    ProductPromo info,
    ProductPromoTexts texts,
  ) async {
    // Is the current platform already listed on the store?
    final storeUri = _resolveStoreUri(info);
    final hasStore = storeUri != null;

    await showDialog<void>(
        context: context,
        builder: (ctx) => BeePromotionDialog(
              info: _promotionData(info),
              texts: _promotionTexts(texts),
              hasStore: hasStore,
              dualStore: _showTestFlightRow(info, hasStore),
              onStore: storeUri == null
                  ? null
                  : () async {
                      Navigator.of(ctx).pop();
                      await _tryOpenUrl(storeUri);
                    },
              onTestFlight: info.testFlightUrl == null
                  ? null
                  : () async {
                      Navigator.of(ctx).pop();
                      await _tryOpenUrl(Uri.parse(info.testFlightUrl!));
                    },
              onWebsite: () async {
                Navigator.of(ctx).pop();
                await _tryOpenUrl(Uri.parse(info.websiteUrl));
              },
              onCopyEmail: () {
                Clipboard.setData(ClipboardData(text: info.contactEmail));
                if (ctx.mounted) {
                  showBeeToast(ctx, texts.copiedToast, tone: BeeTone.success);
                }
              },
              onEmail: () async {
                await Clipboard.setData(ClipboardData(text: info.contactEmail));
                final uri = Uri(
                    scheme: 'mailto',
                    path: info.contactEmail,
                    query: _encodeMailtoQuery({
                      'subject': texts.emailSubject,
                      'body': texts.emailBody
                    }));
                final ok = await _tryOpenUrl(uri);
                if (!ctx.mounted) return;
                Navigator.of(ctx).pop();
                if (!ok && context.mounted) {
                  showBeeToast(context, texts.mailUnavailableToast,
                      tone: BeeTone.warning);
                }
              },
              onScreenshot: (index) => Navigator.of(ctx).push(PageRouteBuilder(
                  opaque: false,
                  barrierColor: Colors.black87,
                  transitionDuration: const Duration(milliseconds: 200),
                  pageBuilder: (_, __, ___) => _ScreenshotGalleryPage(
                      assets: info.screenshotAssets, initialIndex: index),
                  transitionsBuilder: (_, animation, __, child) =>
                      FadeTransition(opacity: animation, child: child))),
            ));
  }

  /// Use a "dual-track distribution" layout with TestFlight + AppStore buttons side by side?
  /// True only when iOS + has TF URL + is listed. Falls back to regular layout in other scenarios.
  static bool _showTestFlightRow(ProductPromo info, bool hasStore) {
    return Platform.isIOS && info.testFlightUrl != null && hasStore;
  }

  /// Returns the store URI if the current platform is already listed, otherwise returns null.
  static Uri? _resolveStoreUri(ProductPromo info) {
    if (Platform.isIOS && info.appStoreId != null) {
      return Uri.parse('https://apps.apple.com/app/id${info.appStoreId}');
    }
    if (Platform.isAndroid && info.googlePlayUrl != null) {
      return Uri.parse(info.googlePlayUrl!);
    }
    return null;
  }
}

/// App route adapter; the package owns paging, zoom and visual state.
class _ScreenshotGalleryPage extends StatelessWidget {
  const _ScreenshotGalleryPage(
      {required this.assets, required this.initialIndex});
  final List<String> assets;
  final int initialIndex;
  @override
  Widget build(BuildContext context) => BeePromotionGallery(
      assets: assets,
      initialIndex: initialIndex,
      onClose: () => Navigator.of(context).pop());
}

class ProductPromoCard extends StatelessWidget {
  const ProductPromoCard({super.key, required this.info, required this.texts});
  final ProductPromo info;
  final ProductPromoTexts texts;
  @override
  Widget build(BuildContext context) => BeePromotionCard(
      info: _promotionData(info),
      onOpen: () => ProductPromoLauncher.open(context, info, texts));
}

class ProductPromoCompact extends StatelessWidget {
  const ProductPromoCompact(
      {super.key, required this.info, required this.texts});
  final ProductPromo info;
  final ProductPromoTexts texts;
  @override
  Widget build(BuildContext context) => BeePromotionCompact(
      info: _promotionData(info),
      onOpen: () => ProductPromoLauncher.open(context, info, texts));
}

BeePromotionData _promotionData(ProductPromo value) => BeePromotionData(
    logoAsset: value.logoAsset,
    title: value.title,
    subtitle: value.subtitle,
    introBody: value.introBody,
    brandColor: value.brandColor,
    contactEmail: value.contactEmail,
    screenshotAssets: value.screenshotAssets,
    visual: value.visual);
BeePromotionTexts _promotionTexts(ProductPromoTexts value) => BeePromotionTexts(
    betaDialogTitle: value.betaDialogTitle,
    betaDialogMessage: value.betaDialogMessage,
    emailLabel: value.emailLabel,
    emailButton: value.emailButton,
    websiteButton: value.websiteButton,
    openStoreButton: value.openStoreButton,
    testFlightButton: value.testFlightButton);

Future<bool> _tryOpenUrl(Uri url) async {
  // mailto: canLaunchUrl frequently reports false positives on Android (package visibility +
  // when email app list is not in queries), but actual launchUrl can jump. Try launching directly,
  // then fallback on failure, which is more reliable than canLaunch detection.
  final modes = <LaunchMode>[
    LaunchMode.externalApplication,
    LaunchMode.externalNonBrowserApplication,
    LaunchMode.platformDefault,
  ];
  for (final mode in modes) {
    try {
      final ok = await launchUrl(url, mode: mode);
      if (ok) return true;
    } catch (e) {
      // Continue to fallback to the next mode
      logger.warning('ProductPromo', 'launchUrl mode=$mode failed, continuing: $e');
    }
  }
  logger.error('ProductPromo', 'All launch modes failed: $url');
  return false;
}

String _encodeMailtoQuery(Map<String, String> params) {
  return params.entries
      .map((e) =>
          '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value).replaceAll('+', '%20')}')
      .join('&');
}
