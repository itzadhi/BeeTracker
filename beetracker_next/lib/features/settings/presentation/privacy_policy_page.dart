import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Privacy Policy')),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.pagePadding),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your data stays private',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '1. Local isolation: Each account stores data in its own SQLite database file and wipes it on logout or account switch.\n\n'
                    '2. Cloud security: Synced records are protected by per-user Row Level Security (RLS) policies on Supabase PostgreSQL.\n\n'
                    '3. Secrets: BeeTracker never embeds admin or service-role keys in the Android app.\n\n'
                    '4. Account deletion: You can permanently delete your account and cloud storage backups at any time from Settings.',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
