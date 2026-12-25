import 'package:material_ui/material_ui.dart';

import '../services/update/app_update_verifier.dart';
import '../theme.dart';

/// Displays either an optional "Update available" dialog (with 24h snooze)
/// or a blocking "Update required" dialog when mandatory or below minimum.
class AppUpdateDialog extends StatelessWidget {
  const AppUpdateDialog({
    super.key,
    required this.info,
    required this.blocking,
    required this.onUpdateNow,
    this.onLater,
  });

  final AppVersionInfo info;
  final bool blocking;
  final VoidCallback onUpdateNow;
  final VoidCallback? onLater;

  static Future<void> show(
    BuildContext context, {
    required AppVersionInfo info,
    required bool blocking,
    required VoidCallback onUpdateNow,
    VoidCallback? onLater,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !blocking,
      builder: (_) => AppUpdateDialog(
        info: info,
        blocking: blocking,
        onUpdateNow: onUpdateNow,
        onLater: onLater,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final title = blocking ? 'Update required' : 'Update available';
    final sizeText = formatApkSize(info.apkSize);

    return PopScope(
      canPop: !blocking,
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
                'Version ${info.latestVersion} · $sizeText',
                style: TextStyle(
                  color: t.textSecondary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                info.releaseNotes,
                style: TextStyle(
                  color: t.textPrimary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (!blocking)
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                onLater?.call();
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
            onPressed: onUpdateNow,
            child: const Text(
              'Update now',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
