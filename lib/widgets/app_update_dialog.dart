import 'package:material_ui/material_ui.dart';

import '../services/update/app_update_verifier.dart';
import '../theme.dart';

typedef UpdateDownloadCallback = Future<String?> Function(
  void Function(double? progress, int received, int total) onProgress,
  void Function(String status) onStatus,
);

/// Displays either an optional "Update available" dialog (with 24h snooze)
/// or a blocking "Update required" dialog. When [onDownloadAndInstall] is
/// provided, tapping "Update now" downloads, verifies, and launches the
/// installer automatically with inline progress and retry support.
class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.info,
    required this.blocking,
    this.onUpdateNow,
    this.onDownloadAndInstall,
    this.onLater,
  });

  final AppVersionInfo info;
  final bool blocking;
  final VoidCallback? onUpdateNow;
  final UpdateDownloadCallback? onDownloadAndInstall;
  final VoidCallback? onLater;

  static Future<void> show(
    BuildContext context, {
    required AppVersionInfo info,
    required bool blocking,
    VoidCallback? onUpdateNow,
    UpdateDownloadCallback? onDownloadAndInstall,
    VoidCallback? onLater,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !blocking,
      builder: (_) => AppUpdateDialog(
        info: info,
        blocking: blocking,
        onUpdateNow: onUpdateNow,
        onDownloadAndInstall: onDownloadAndInstall,
        onLater: onLater,
      ),
    );
  }

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  bool _running = false;
  double? _progress;
  int _received = 0;
  int _total = 0;
  String _status = '';
  String? _error;

  Future<void> _startUpdate() async {
    final handler = widget.onDownloadAndInstall;
    if (handler == null) {
      widget.onUpdateNow?.call();
      return;
    }
    if (_running) return;
    setState(() {
      _running = true;
      _error = null;
      _progress = null;
      _received = 0;
      _total = widget.info.apkSize;
      _status = 'Preparing update...';
    });

    final error = await handler(
      (progress, received, total) {
        if (!mounted) return;
        setState(() {
          _progress = progress;
          _received = received;
          _total = total;
        });
      },
      (status) {
        if (!mounted) return;
        setState(() => _status = status);
      },
    );

    if (!mounted) return;
    if (error != null) {
      setState(() {
        _running = false;
        _error = error;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final title = widget.blocking ? 'Update required' : 'Update available';
    final sizeText = formatApkSize(widget.info.apkSize);
    final canDismiss = !widget.blocking && !_running;

    return PopScope(
      canPop: canDismiss,
      child: AlertDialog(
        backgroundColor: t.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: t.border),
        ),
        title: Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              color: t.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Version ${widget.info.latestVersion} · $sizeText',
                style: TextStyle(
                  color: t.textSecondary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                widget.info.releaseNotes,
                style: TextStyle(
                  color: t.textPrimary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              if (_running) ...[
                const SizedBox(height: 18),
                LinearProgressIndicator(
                  value: _progress,
                  color: t.positive,
                  backgroundColor: t.border,
                ),
                const SizedBox(height: 8),
                Text(
                  _total > 0 && _progress != null
                      ? '$_status ${(_progress! * 100).round()}% (${formatApkSize(_received)} / ${formatApkSize(_total)})'
                      : _status,
                  style: TextStyle(color: t.textSecondary, fontSize: 12.5),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (!widget.blocking && !_running)
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onLater?.call();
              },
              child: Text(
                'Later',
                style: TextStyle(color: t.textSecondary),
              ),
            ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: t.positive,
              foregroundColor: Colors.black,
              minimumSize: const Size(120, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _running ? null : _startUpdate,
            child: Text(
              _running
                  ? 'Updating...'
                  : _error != null
                      ? 'Retry'
                      : 'Update now',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
