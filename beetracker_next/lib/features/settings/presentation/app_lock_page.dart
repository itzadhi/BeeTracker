import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_controller.dart';

class AppLockPage extends ConsumerStatefulWidget {
  const AppLockPage({super.key});

  @override
  ConsumerState<AppLockPage> createState() => _AppLockPageState();
}

class _AppLockPageState extends ConsumerState<AppLockPage> {
  static const String _prefKey = 'beetracker_app_lock_enabled';
  bool _enabled = false;
  bool _supported = false;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _enabled = prefs.getBool(_prefKey) ?? false;
    Future<void>.microtask(_checkSupport);
  }

  Future<void> _checkSupport() async {
    try {
      final supported = await LocalAuthentication().isDeviceSupported();
      if (mounted) setState(() => _supported = supported);
    } catch (_) {
      if (mounted) setState(() => _supported = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (value && _supported) {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Verify your identity to enable App Lock',
      );
      if (!ok) return;
    }
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(_prefKey, value);
    if (mounted) setState(() => _enabled = value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('App Lock')),
      body: Padding(
        padding: const EdgeInsets.all(AppTokens.pagePadding),
        child: Card(
          child: SwitchListTile(
            title: const Text('Require biometric or screen lock'),
            subtitle: Text(
              _supported
                  ? 'Protects your ledger when opening BeeTracker.'
                  : 'Device lock authentication is unavailable.',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            value: _enabled,
            onChanged: _toggle,
          ),
        ),
      ),
    );
  }
}
