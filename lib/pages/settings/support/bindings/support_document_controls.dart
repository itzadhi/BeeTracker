import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../../providers/theme_providers.dart';
import '../../../../styles/tokens.dart';
import '../../../../utils/website_urls.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:beecount_business_ui/support.dart';
import 'support_frame.dart';
import 'support_platform.dart';

/// Help Center — Opens the documentation site in an embedded WebView (embed mode).
///
/// - URL with embed=1 (site hides external chrome like navbar/footer to avoid review risks)
///   + theme/primary (follows App dark mode and theme color) + language prefix (follows App language)
/// - Caching: Uses WebView's default HTTP caching — documentation site static resources have content-hash long cache headers,
///   both WKWebView (URLCache) and Android WebView (LOAD_DEFAULT) persist to disk, no self-built caching needed
/// - Domain whitelist: Only allows the official website domain, all external links are transferred to the system browser (second line of defense for review)
/// - Offline: Shows fallback page on load failure, with options to retry or open in browser
class SupportDocumentControls extends ConsumerStatefulWidget {
  const SupportDocumentControls(
      {super.key, this.initialUrl, this.title, this.privacy = false});
  final bool privacy;

  /// Optional: Specify the initial document URL to open (should be an embed mode link for this site). If not passed, opens the document
  /// home page (intro). The login page "Registration Guide" uses it to go directly to the corresponding document based on the current cloud backend.
  final String? initialUrl;

  /// Optional: Custom page title (defaults to "Help & Support" if not passed). When reusing this page to open other documents (such as release
  /// logs), pass the corresponding title.
  final String? title;

  @override
  ConsumerState<SupportDocumentControls> createState() =>
      _SupportDocumentControlsState();
}

class _SupportDocumentControlsState
    extends ConsumerState<SupportDocumentControls> {
  WebViewController? _controller;
  String _url = '';
  int _progress = 0;
  bool _failed = false;
  // iOS only: Whether currently away from the document home page (drives dynamic canPop).
  // Cannot use canGoBack() — real-device testing showed that after returning to the document home page, redundant entries remain
  // in the WKWebView history stack (redirect/replaceState noise), making canGoBack permanently true and preventing page exit.
  // Changed to directly compare URL path: user is at document home page → allow swipe-to-exit; not at home → yield to web page back.
  bool _awayFromHome = false;

  static String _hex(Color c) => [c.r, c.g, c.b]
      .map((v) => ((v * 255).round() & 0xff).toRadixString(16).padLeft(2, '0'))
      .join();

  static String _normPath(String url) {
    final path = Uri.tryParse(url)?.path ?? '';
    return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  }

  void _trackAwayFromHome(String? url) {
    if (url == null || !mounted) return;
    if (widget.privacy) return;
    final away = _normPath(url) != _normPath(_url);
    if (away != _awayFromHome) setState(() => _awayFromHome = away);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Initialization requires context (locale / dark mode / theme color), run on first didChangeDependencies call
    if (_controller != null) return;
    final locale = Localizations.localeOf(context);
    _url = widget.initialUrl ??
        (widget.privacy ? WebsiteUrls.privacy : WebsiteUrls.docsEmbed)(
          locale,
          dark: BeeTokens.isDark(context),
          primaryHex: _hex(ref.read(primaryColorProvider)),
        );
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(BeeTokens.scaffoldBackground(context))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageStarted: (_) {
          if (mounted) setState(() => _failed = false);
        },
        onPageFinished: (url) {
          if (mounted) setState(() => _progress = 100);
          _trackAwayFromHome(url);
        },
        // SPA's pushState navigation can only be tracked via onUrlChange
        // (on iOS via WKWebView.URL KVO, native swipe-to-back also triggers it)
        onUrlChange: (change) => _trackAwayFromHome(change.url),
        onWebResourceError: (error) {
          // Only main document load failure counts as a failure (sub-resource 404 does not affect reading)
          if (error.isForMainFrame == true && mounted) {
            setState(() => _failed = true);
          }
        },
        onNavigationRequest: (request) {
          // Domain whitelist: allow on-site, transfer external links to system browser (prevent embedded pages from leaking
          // external links like downloads/donations, which is the second line of defense for review compliance)
          final uri = Uri.tryParse(request.url);
          final host = uri?.host ?? '';
          if (host.isEmpty || host.endsWith('beejz.com')) {
            return NavigationDecision.navigate;
          }
          launchUrl(Uri.parse(request.url),
              mode: LaunchMode.externalApplication);
          return NavigationDecision.prevent;
        },
      ))
      ..loadRequest(Uri.parse(_url));
    _controller = controller;
  }

  Future<void> _openInBrowser() async {
    final locale = Localizations.localeOf(context);
    if (widget.privacy) {
      final lang = locale.languageCode == 'zh' ? '' : '/en';
      await launchUrl(Uri.parse('${WebsiteUrls.baseUrl}$lang/privacy'),
          mode: LaunchMode.externalApplication);
      return;
    }
    final current = await _controller?.currentUrl();
    // External opening uses non-embed normal document page: if current is an embed link (initial page or on-site navigation),
    // strip query to restore normal document URL; fallback to document home page only if current URL cannot be obtained.
    final String url;
    if (current == null) {
      url = WebsiteUrls.docs(locale);
    } else if (current.contains('embed=1')) {
      url = current.split('?').first;
    } else {
      url = current;
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return PopScope(
      // Platform diversion (conclusions after real-device trials and tribulations):
      // - Android: canPop is often false + query web history **in real-time** in the callback. Cannot use state
      //   synchronization scheme — reading canPop at the start of a gesture has a race condition, directly exiting the entire page
      // - iOS: Dynamic canPop. When canPop=false, Flutter routing gestures yield, and edge swipe-to-back
      //   falls back to WKWebView's native back gesture (back within web history); when history is empty,
      //   canPop=true, swipe left exits the page normally. Note that Flutter routing gesture priority is higher than
      //   WKWebView gesture, so iOS cannot keep interception enabled like Android (cannot swipe out of page),
      //   nor can it keep interception disabled (swipe left exits the entire page directly)
      canPop: ref.watch(supportPlatformProvider).isIOS
          ? (widget.privacy || !_awayFromHome)
          : false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final controller = _controller;
        if (controller != null && await controller.canGoBack()) {
          await controller.goBack();
          return;
        }
        if (!context.mounted) return;
        Navigator.of(context).pop();
      },
      child: SupportFrame(
        title: widget.title ??
            (widget.privacy ? l10n.aboutPrivacyPolicy : l10n.mineHelp),
        actions: widget.privacy
            ? const []
            : [
                BeeIconButton(
                    key: const ValueKey('support-document-open'),
                    label: l10n.helpCenterOpenInBrowser,
                    icon: const BeeLineIcon('ExternalLink', size: 20),
                    onPressed: _openInBrowser)
              ],
        body: BeeSupportDocument(
          view: _controller == null
              ? const SizedBox.shrink()
              : WebViewWidget(controller: _controller!),
          progress: _progress,
          failed: _failed,
          failureLabel: l10n.helpCenterLoadFailed,
          retryLabel: l10n.helpCenterRetry,
          browserLabel: l10n.helpCenterOpenInBrowser,
          onRetry: () {
            setState(() => _failed = false);
            _controller?.reload();
          },
          onBrowser: _openInBrowser,
        ),
      ),
    );
  }
}
