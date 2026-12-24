import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_controller.dart';
import '../../auth/presentation/auth_controller.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _busy = false;

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'Local cache will be cleared before returning to login.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).signOut();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
          'This permanently deletes your cloud account and all backed-up data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Delete',
              style: TextStyle(color: context.beeColors.danger),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(authControllerProvider.notifier).deleteAccount();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not delete account: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final profile = ref.watch(authControllerProvider.select((s) => s.profile));
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.pagePadding,
            vertical: 12,
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                onPressed: () => context.pop(),
                icon: Icon(Icons.arrow_back, color: colors.textPrimary),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Settings',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Appearance',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ThemeTile(
                      label: 'System',
                      selected: themeMode == ThemeMode.system,
                      mode: ThemeMode.system,
                      onTap: () => ref
                          .read(authControllerProvider.notifier)
                          .updateThemeAndSync(ThemeMode.system),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ThemeTile(
                      label: 'Light',
                      selected: themeMode == ThemeMode.light,
                      mode: ThemeMode.light,
                      onTap: () => ref
                          .read(authControllerProvider.notifier)
                          .updateThemeAndSync(ThemeMode.light),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ThemeTile(
                      label: 'Dark',
                      selected: themeMode == ThemeMode.dark,
                      mode: ThemeMode.dark,
                      onTap: () => ref
                          .read(authControllerProvider.notifier)
                          .updateThemeAndSync(ThemeMode.dark),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Profile',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: colors.raised,
                    child: Text(
                      profile?.initials ?? 'B',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile?.displayName ?? 'BeeTracker User',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          profile?.email ?? '',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Data & Tools',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.lock_outline_rounded,
                      color: colors.textPrimary,
                    ),
                    title: const Text('App Lock'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/app-lock'),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.notifications_none_rounded,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Reminders'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/reminders'),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.bug_report_outlined,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Diagnostics Logs'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/logs'),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.privacy_tip_outlined,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Privacy Policy'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/privacy'),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.storage_outlined,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Data Management'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/data-management'),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.book_outlined,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Ledgers'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/ledgers'),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.import_export_rounded,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Import & Export'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/import-export'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.logout_rounded,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Log out'),
                    enabled: !_busy,
                    onTap: _confirmSignOut,
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.delete_forever_outlined,
                      color: colors.danger,
                    ),
                    title: Text(
                      'Delete account',
                      style: TextStyle(color: colors.danger),
                    ),
                    enabled: !_busy,
                    onTap: _confirmDeleteAccount,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.label,
    required this.selected,
    required this.mode,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final ThemeMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        children: [
          Container(
            height: 76,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? colors.settingsPurple : colors.border,
                width: selected ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                if (mode == ThemeMode.system)
                  Row(
                    children: [
                      Expanded(
                        child: Container(color: const Color(0xFFF3F4F6)),
                      ),
                      Expanded(
                        child: Container(color: const Color(0xFF141414)),
                      ),
                    ],
                  )
                else
                  Container(
                    color: mode == ThemeMode.light
                        ? const Color(0xFFF3F4F6)
                        : const Color(0xFF141414),
                  ),
                if (selected)
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: colors.settingsPurple,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check,
                        size: 13,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
