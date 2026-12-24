import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/app_logger.dart';

class LogCenterPage extends StatefulWidget {
  const LogCenterPage({super.key});

  @override
  State<LogCenterPage> createState() => _LogCenterPageState();
}

class _LogCenterPageState extends State<LogCenterPage> {
  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final entries = AppLogger.entries.reversed.toList();

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('Diagnostics Logs'),
        actions: [
          IconButton(
            tooltip: 'Clear logs',
            onPressed: () {
              AppLogger.clear();
              setState(() {});
            },
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: entries.isEmpty
          ? Center(
              child: Text(
                'No runtime logs captured yet.',
                style: TextStyle(color: colors.textSecondary),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(AppTokens.pagePadding),
              itemCount: entries.length,
              itemBuilder: (_, idx) {
                final entry = entries[idx];
                return Card(
                  child: ListTile(
                    title: Text(
                      '[${entry.level.name.toUpperCase()}] ${entry.tag}',
                      style: TextStyle(
                        color: entry.level == LogLevel.error
                            ? colors.danger
                            : entry.level == LogLevel.warning
                            ? colors.warning
                            : colors.accentGreen,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      entry.message,
                      style: TextStyle(color: colors.textPrimary, fontSize: 13),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
