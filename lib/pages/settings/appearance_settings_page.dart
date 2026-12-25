import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_env.dart';
import '../../providers.dart';
import '../../providers/auth_state_machine.dart';
import '../../providers/avatar_providers.dart';
import '../../providers/feature_highlight_providers.dart';
import '../../providers/font_scale_provider.dart';
import '../../providers/security_providers.dart';
import '../../theme.dart';
import '../cloud/cloud_sync_page.dart';
import '../main/mine_page.dart';
import 'app_lock_settings_page.dart';
import 'automation_page.dart';
import 'data_management_page.dart';
import 'font_settings_page.dart';
import 'widget_management_page.dart';

class AppearanceSettingsPage extends ConsumerStatefulWidget {
  const AppearanceSettingsPage({super.key});

  @override
  ConsumerState<AppearanceSettingsPage> createState() =>
      _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState
    extends ConsumerState<AppearanceSettingsPage> {
  bool _busyAccountAction = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) markAnchorVisited(ref, 'personalize');
    });
  }

  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  String _initialsFrom(String? email, String displayName) {
    final source =
        displayName.trim().isNotEmpty ? displayName.trim() : (email ?? 'BT');
    final parts =
        source.split(RegExp(r'[\s@._-]+')).where((e) => e.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return source.substring(0, source.length >= 2 ? 2 : 1).toUpperCase();
  }

  Future<void> _confirmLogout() async {
    final t = BeeTheme.tokensOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.card,
        title: const Text('Log out'),
        content: const Text(
          'Are you sure you want to log out of your BeeTracker account?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyAccountAction = true);
    try {
      var outcome = await performOrderedSignOut(ref);
      if (outcome == SignOutOutcome.hasUnsyncedChanges && mounted) {
        final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Unsynced Changes'),
            content: const Text(
              'Some changes could not be synced while offline. Log out anyway and discard unsynced changes?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Log out anyway'),
              ),
            ],
          ),
        );
        if (discard == true && mounted) {
          outcome = await performOrderedSignOut(ref, forceDiscardPending: true);
        }
      }
      if (!mounted || outcome != SignOutOutcome.completed) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to log out: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyAccountAction = false);
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final t = BeeTheme.tokensOf(context);
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.card,
        title: const Text('Delete account'),
        content: const Text(
          'This permanently deletes your account, cloud backups, and profile data. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyAccountAction = true);
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final token = session?.accessToken;
      if (token == null || token.isEmpty) {
        throw Exception('Please sign in again before deleting your account.');
      }

      final uri = Uri.parse('${AppEnv.apiBaseUrl}/api/auth/delete-account');
      final res = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 20));

      if (res.statusCode != 200) {
        String msg = 'Server error (${res.statusCode})';
        try {
          final body = jsonDecode(res.body);
          if (body is Map && body['error'] != null) {
            msg = body['error'].toString();
          }
        } catch (_) {}
        throw Exception(msg);
      }

      await performOrderedSignOut(ref, forceDiscardPending: true);

      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete account: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyAccountAction = false);
    }
  }

  Future<void> _pickNoteDisplayMode() async {
    final t = BeeTheme.tokensOf(context);
    final current = ref.read(noteDisplayModeProvider);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: t.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            ListTile(
              title: Text('Category name',
                  style: TextStyle(color: t.textPrimary)),
              subtitle: Text('Show category as primary transaction label',
                  style: TextStyle(color: t.textSecondary, fontSize: 12)),
              trailing: current == 'category'
                  ? Icon(Icons.check_rounded, color: t.accent)
                  : null,
              onTap: () => Navigator.pop(ctx, 'category'),
            ),
            ListTile(
              title:
                  Text('Note text', style: TextStyle(color: t.textPrimary)),
              subtitle: Text('Show transaction note first when available',
                  style: TextStyle(color: t.textSecondary, fontSize: 12)),
              trailing: current == 'note'
                  ? Icon(Icons.check_rounded, color: t.accent)
                  : null,
              onTap: () => Navigator.pop(ctx, 'note'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) {
      ref.read(noteDisplayModeProvider.notifier).state = chosen;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final scheme = Theme.of(context).colorScheme;
    final mode = ref.watch(themeModeProvider);
    final bokehEnabled = ref.watch(bokehThemeProvider);
    final authUser = ref.watch(currentAuthUserProvider).valueOrNull;
    final avatarPath = ref.watch(avatarPathProvider).valueOrNull;
    final displayName = ref.watch(displayNameProvider);
    final hideAmounts = ref.watch(hideAmountsProvider);
    final compactAmount = ref.watch(compactAmountProvider);
    final showTxTime = ref.watch(showTransactionTimeProvider);
    final noteMode = ref.watch(noteDisplayModeProvider);
    final fontScale = ref.watch(effectiveFontScaleProvider);
    final appLockEnabled = ref.watch(appLockEnabledProvider);

    final email = authUser?.email;
    final name = displayName.trim().isNotEmpty
        ? displayName.trim()
        : (email?.split('@').first ?? 'BeeTracker User');
    final hasAvatarFile = avatarPath != null &&
        avatarPath.isNotEmpty &&
        File(avatarPath).existsSync();

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(
                children: [
                  Material(
                    color: t.raised,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.arrow_back_rounded,
                          color: t.textPrimary,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  MediaQuery.paddingOf(context).bottom + 24,
                ),
                children: [
                  Text(
                    'Settings',
                    style: TextStyle(
                      color: t.textPrimary,
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Profile Card
                  _SettingsCard(
                    tokens: t,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _open(const MinePage()),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: t.raised,
                                  image: hasAvatarFile
                                      ? DecorationImage(
                                          image: FileImage(File(avatarPath)),
                                          fit: BoxFit.cover,
                                        )
                                      : null,
                                ),
                                alignment: Alignment.center,
                                child: hasAvatarFile
                                    ? null
                                    : Text(
                                        _initialsFrom(email, name),
                                        style: TextStyle(
                                          color: t.textPrimary,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: t.textPrimary,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      email ?? 'Not signed in',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: t.textSecondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: t.textSecondary,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // Appearance Section
                  _SectionHeading(title: 'Appearance', tokens: t),
                  const SizedBox(height: 10),
                  _SettingsCard(
                    tokens: t,
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _AppearancePreviewTile(
                              key: const ValueKey('theme-tile-system'),
                              label: 'System',
                              mode: ThemeMode.system,
                              selected:
                                  !bokehEnabled && mode == ThemeMode.system,
                              tokens: t,
                              onTap: () {
                                ref.read(bokehThemeProvider.notifier).state =
                                    false;
                                ref.read(themeModeProvider.notifier).state =
                                    ThemeMode.system;
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _AppearancePreviewTile(
                              key: const ValueKey('theme-tile-light'),
                              label: 'Light',
                              mode: ThemeMode.light,
                              selected:
                                  !bokehEnabled && mode == ThemeMode.light,
                              tokens: t,
                              onTap: () {
                                ref.read(bokehThemeProvider.notifier).state =
                                    false;
                                ref.read(themeModeProvider.notifier).state =
                                    ThemeMode.light;
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _AppearancePreviewTile(
                              key: const ValueKey('theme-tile-dark'),
                              label: 'Dark',
                              mode: ThemeMode.dark,
                              selected: !bokehEnabled && mode == ThemeMode.dark,
                              tokens: t,
                              onTap: () {
                                ref.read(bokehThemeProvider.notifier).state =
                                    false;
                                ref.read(themeModeProvider.notifier).state =
                                    ThemeMode.dark;
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _AppearancePreviewTile(
                              key: const ValueKey('theme-tile-premium'),
                              label: 'Premium',
                              mode: ThemeMode.dark,
                              selected: bokehEnabled,
                              isBokeh: true,
                              tokens: t,
                              onTap: () {
                                ref.read(themeModeProvider.notifier).state =
                                    ThemeMode.dark;
                                ref.read(bokehThemeProvider.notifier).state =
                                    true;
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // Preferences Section (real project settings)
                  _SectionHeading(title: 'Preferences', tokens: t),
                  const SizedBox(height: 10),
                  _SettingsCard(
                    tokens: t,
                    children: [
                      _SettingsToggleRow(
                        icon: Icons.visibility_off_outlined,
                        label: 'Hide amounts',
                        value: hideAmounts,
                        tokens: t,
                        onChanged: (v) =>
                            ref.read(hideAmountsProvider.notifier).state = v,
                      ),
                      _SettingsToggleRow(
                        icon: Icons.compress_rounded,
                        label: 'Compact numbers',
                        value: compactAmount,
                        tokens: t,
                        onChanged: (v) =>
                            ref.read(compactAmountProvider.notifier).state = v,
                      ),
                      _SettingsToggleRow(
                        icon: Icons.schedule_rounded,
                        label: 'Show transaction time',
                        value: showTxTime,
                        tokens: t,
                        onChanged: (v) => ref
                            .read(showTransactionTimeProvider.notifier)
                            .state = v,
                      ),
                      _SettingsValueRow(
                        icon: Icons.text_fields_rounded,
                        label: 'Text size',
                        value: '${(fontScale * 100).round()}%',
                        tokens: t,
                        onTap: () => _open(const FontSettingsPage()),
                      ),
                      _SettingsValueRow(
                        icon: Icons.notes_rounded,
                        label: 'Note display',
                        value: noteMode == 'note' ? 'Note' : 'Category',
                        tokens: t,
                        onTap: _pickNoteDisplayMode,
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // App Settings Section (real project settings)
                  _SectionHeading(title: 'App settings', tokens: t),
                  const SizedBox(height: 10),
                  _SettingsCard(
                    tokens: t,
                    children: [
                      _SettingsValueRow(
                        icon: Icons.lock_outline_rounded,
                        label: 'App lock',
                        value: appLockEnabled ? 'On' : 'Off',
                        tokens: t,
                        onTap: () => _open(const AppLockSettingsPage()),
                      ),
                      _SettingsValueRow(
                        icon: Icons.cloud_done_outlined,
                        label: 'Cloud sync',
                        value: 'BeeTracker',
                        tokens: t,
                        onTap: () => _open(const CloudSyncPage()),
                      ),
                      _SettingsValueRow(
                        icon: Icons.notifications_none_rounded,
                        label: 'Reminders & recurring',
                        value: 'Manage',
                        tokens: t,
                        onTap: () => _open(const AutomationPage()),
                      ),
                      _SettingsValueRow(
                        icon: Icons.storage_rounded,
                        label: 'Data management',
                        value: 'Export',
                        tokens: t,
                        onTap: () => _open(const DataManagementPage()),
                      ),
                      _SettingsValueRow(
                        icon: Icons.widgets_outlined,
                        label: 'Home widgets',
                        value: 'Configure',
                        tokens: t,
                        onTap: () => _open(const WidgetManagementPage()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // Account Section
                  _SectionHeading(title: 'Account', tokens: t),
                  const SizedBox(height: 10),
                  _SettingsCard(
                    tokens: t,
                    children: [
                      _SettingsValueRow(
                        icon: Icons.logout_rounded,
                        label: 'Log out',
                        value: '',
                        tokens: t,
                        onTap: _busyAccountAction ? () {} : _confirmLogout,
                      ),
                      _SettingsValueRow(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete account',
                        value: '',
                        tokens: t,
                        dangerColor: scheme.error,
                        onTap:
                            _busyAccountAction ? () {} : _confirmDeleteAccount,
                      ),
                    ],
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

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.tokens});
  final String title;
  final BeeThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          color: tokens.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.tokens,
    required this.children,
    this.padding,
  });

  final BeeThemeTokens tokens;
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < children.length; i++) ...[
            if (i > 0 && padding == null)
              Divider(
                height: 1,
                thickness: 1,
                indent: 48,
                endIndent: 14,
                color: tokens.border,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _SettingsToggleRow extends StatelessWidget {
  const _SettingsToggleRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.tokens,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final BeeThemeTokens tokens;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: tokens.textPrimary, size: 20),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: tokens.accent,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: tokens.raised,
              trackOutlineColor:
                  WidgetStateProperty.all(Colors.transparent),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsValueRow extends StatelessWidget {
  const _SettingsValueRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.tokens,
    required this.onTap,
    this.dangerColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final BeeThemeTokens tokens;
  final VoidCallback onTap;
  final Color? dangerColor;

  @override
  Widget build(BuildContext context) {
    final titleColor = dangerColor ?? tokens.textPrimary;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: titleColor, size: 20),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: titleColor,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (value.isNotEmpty) ...[
              Text(
                value,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(width: 4),
            ],
            Icon(
              Icons.chevron_right_rounded,
              color: dangerColor ?? tokens.textSecondary,
              size: 19,
            ),
          ],
        ),
      ),
    );
  }
}

class _AppearancePreviewTile extends StatelessWidget {
  const _AppearancePreviewTile({
    super.key,
    required this.label,
    required this.mode,
    required this.selected,
    required this.tokens,
    required this.onTap,
    this.isBokeh = false,
  });

  final String label;
  final ThemeMode mode;
  final bool selected;
  final bool isBokeh;
  final BeeThemeTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            height: 82,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? tokens.accent : tokens.border,
                width: selected ? 2 : 1,
              ),
            ),
            padding: const EdgeInsets.all(4),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _buildPreviewBody(),
                ),
                if (selected)
                  Positioned(
                    left: 4,
                    bottom: 4,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: tokens.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 13,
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
              color: selected ? tokens.textPrimary : tokens.textSecondary,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewBody() {
    if (isBokeh) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/brand/app_bg_dark.webp',
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          ),
          const ColoredBox(color: Color(0x660B0705)),
          const _MiniPhoneMockup(
            bg: Colors.transparent,
            card: Color(0x55161210),
            pill: Color(0xFFFFFFFF),
          ),
        ],
      );
    }
    switch (mode) {
      case ThemeMode.light:
        return _MiniPhoneMockup(
          bg: BeeThemeTokens.light.bg,
          card: BeeThemeTokens.light.card,
          pill: BeeThemeTokens.light.textPrimary,
        );
      case ThemeMode.dark:
        return _MiniPhoneMockup(
          bg: BeeThemeTokens.dark.bg,
          card: BeeThemeTokens.dark.card,
          pill: BeeThemeTokens.dark.textPrimary,
        );
      case ThemeMode.system:
        return Row(
          children: [
            Expanded(
              child: _MiniPhoneMockup(
                bg: BeeThemeTokens.light.bg,
                card: BeeThemeTokens.light.card,
                pill: BeeThemeTokens.light.textPrimary,
                alignRight: true,
              ),
            ),
            Expanded(
              child: _MiniPhoneMockup(
                bg: BeeThemeTokens.dark.bg,
                card: BeeThemeTokens.dark.card,
                pill: BeeThemeTokens.dark.textPrimary,
                alignLeft: true,
              ),
            ),
          ],
        );
    }
  }
}

class _MiniPhoneMockup extends StatelessWidget {
  const _MiniPhoneMockup({
    required this.bg,
    required this.card,
    required this.pill,
    this.alignLeft = false,
    this.alignRight = false,
  });

  final Color bg;
  final Color card;
  final Color pill;
  final bool alignLeft;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Column(
        crossAxisAlignment: alignRight
            ? CrossAxisAlignment.end
            : alignLeft
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
        children: [
          Container(
            width: 14,
            height: 4,
            decoration: BoxDecoration(
              color: pill,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 12,
            width: double.infinity,
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }
}
