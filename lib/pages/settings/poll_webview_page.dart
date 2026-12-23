import 'dart:async';
import 'dart:convert';
import 'package:beecount_business_ui/support.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:beecount_ui/status_pill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/theme_providers.dart';
import '../../providers/voxpop_poll_providers.dart';
import '../../services/polls/voxpop_poll_service.dart';
import '../../skins/premium_skins.dart';
import '../../styles/header_skins.dart';
import '../../styles/tokens.dart';
import 'support/bindings/support_frame.dart';
import 'support/bindings/support_platform.dart';

/// Opens the voting entry from "Mine" or the home page:
/// - Only 1 ongoing poll → Directly opens the embedded voting WebView
/// - 2 or more ongoing polls simultaneously → Pops up a bottom list to select from before entering the corresponding poll
Future<void> openVoxPopPollEntry(
  BuildContext context,
  WidgetRef ref,
  List<VoxPopPoll> polls,
) async {
  if (polls.isEmpty) return;
  if (polls.length == 1) {
    await openVoxPopPollPage(context, polls.first);
    return;
  }
  final l10n = AppLocalizations.of(context);
  final pollState = ref.read(voxPopPollStateProvider);
  final picked = await showBeeSheet<VoxPopPoll>(
    context,
    title: l10n.pollSheetTitle(polls.length),
    child: Builder(
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final poll in polls)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  key: ValueKey('poll-sheet-item-${poll.id}'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.of(sheetContext).pop(poll),
                  child: BeeSurface(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                poll.title,
                                style: BeeTextTokens.strongTitle(sheetContext),
                              ),
                              if (poll.description.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  poll.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: BeeTextTokens.label(sheetContext),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Text(
                                formatPollDeadlineLabel(sheetContext, poll),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Theme.of(sheetContext).hintColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        BeeStatusPill(
                          label: pollState.isVoted(poll.id)
                              ? l10n.pollBadgeVoted
                              : l10n.pollBadgePending,
                          tone: pollState.isVoted(poll.id)
                              ? BeeTone.success
                              : BeeTone.warning,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  if (picked != null && context.mounted) {
    await openVoxPopPollPage(context, picked);
  }
}

Future<void> openVoxPopPollPage(BuildContext context, VoxPopPoll poll) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => PollWebViewPage(poll: poll)),
  );
}

String formatPollDeadlineLabel(BuildContext context, VoxPopPoll poll) {
  final l10n = AppLocalizations.of(context);
  final closeAt = poll.closeAt;
  if (closeAt == null) return l10n.pollMetaLongTerm;
  final date = DateTime.fromMillisecondsSinceEpoch(closeAt * 1000, isUtc: true);
  final formatted = DateFormat.yMMMd(l10n.localeName).format(date);
  return l10n.pollMetaDeadline(formatted);
}

/// In-app voting WebView (loads VoxPop `/embed/:id?chrome=app`).
///
/// - Follows App light/dark mode and theme color;
/// - Allows VoxPop same-origin and Cloudflare Turnstile verification domains, with other external links opening in the system browser;
/// - Receives submission receipt events via `BeePollBridge`, automatically marking the local device as participated;
/// - Provides a fallback entry for the external browser in the top right.
class PollWebViewPage extends ConsumerStatefulWidget {
  const PollWebViewPage({super.key, required this.poll});

  final VoxPopPoll poll;

  @override
  ConsumerState<PollWebViewPage> createState() => _PollWebViewPageState();
}

class _PollWebViewPageState extends ConsumerState<PollWebViewPage> {
  WebViewController? _controller;
  Uri? _embedUri;
  int _progress = 0;
  bool _failed = false;

  static String _hex(Color c) => [c.r, c.g, c.b]
      .map((v) => ((v * 255).round() & 0xff).toRadixString(16).padLeft(2, '0'))
      .join();

  bool _isAllowedHost(String host) {
    if (host.isEmpty) return true;
    final lower = host.toLowerCase();
    final initialHost = _embedUri?.host.toLowerCase() ?? '';
    if (initialHost.isNotEmpty && lower == initialHost) return true;
    if (lower == 'beejz.com' || lower.endsWith('.beejz.com')) return true;
    // Allow Cloudflare Turnstile challenge domain to load normally in the embedded page
    if (lower == 'challenges.cloudflare.com') return true;
    return false;
  }

  void _handleBridgeMessage(JavaScriptMessage message) {
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is Map && decoded['type'] == 'submitted') {
        final pollId = decoded['pollId']?.toString();
        if (pollId == null || pollId.isEmpty || pollId == widget.poll.id) {
          unawaited(ref
              .read(voxPopPollStateProvider.notifier)
              .markVoted(widget.poll.id));
        }
      }
    } catch (_) {
      // Ignore exception messages to avoid affecting page rendering
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final hasPageSkin =
        headerSkinById(ref.read(displayHeaderSkinProvider)) != null ||
            (ref.read(headerSkinsEnabledProvider) &&
                ref.read(premiumSkinsProvider).active);
    final uri = widget.poll.buildEmbedUri(
      dark: BeeTokens.isDark(context),
      primaryHex: _hex(ref.read(displaySkinPrimaryColorProvider)),
      transparentBackground: hasPageSkin,
    );
    _embedUri = uri;

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(hasPageSkin
          ? Colors.transparent
          : BeeTokens.scaffoldBackground(context))
      ..addJavaScriptChannel(
        'BeePollBridge',
        onMessageReceived: _handleBridgeMessage,
      )
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageStarted: (_) {
          if (mounted) setState(() => _failed = false);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _progress = 100);
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted) {
            setState(() => _failed = true);
          }
        },
        onNavigationRequest: (request) {
          final target = Uri.tryParse(request.url);
          final host = target?.host ?? '';
          if (_isAllowedHost(host)) {
            return NavigationDecision.navigate;
          }
          if (target != null) {
            unawaited(launchUrl(target, mode: LaunchMode.externalApplication));
          }
          return NavigationDecision.prevent;
        },
      ))
      ..loadRequest(uri);
    _controller = controller;
  }

  Future<void> _openInBrowser() async {
    await launchUrl(
      widget.poll.buildBrowserUri(),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: ref.watch(supportPlatformProvider).isIOS ? true : false,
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
        title: l10n.pollEntryTitle,
        actions: [
          BeeIconButton(
            key: const ValueKey('poll-open-in-browser'),
            label: l10n.helpCenterOpenInBrowser,
            icon: const BeeLineIcon('ExternalLink', size: 20),
            onPressed: _openInBrowser,
          ),
        ],
        body: BeeSupportDocument(
          view: _controller == null
              ? const SizedBox.shrink()
              : WebViewWidget(controller: _controller!),
          progress: _progress,
          failed: _failed,
          failureLabel: l10n.pollLoadFailed,
          retryLabel: l10n.helpCenterRetry,
          browserLabel: l10n.helpCenterOpenInBrowser,
          onRetry: () {
            setState(() {
              _failed = false;
              _progress = 0;
            });
            final uri = _embedUri;
            if (uri != null) {
              _controller?.loadRequest(uri);
            } else {
              _controller?.reload();
            }
          },
          onBrowser: _openInBrowser,
        ),
      ),
    );
  }
}
