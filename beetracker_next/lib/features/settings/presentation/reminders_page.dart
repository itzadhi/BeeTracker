import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_controller.dart';

class RemindersPage extends ConsumerStatefulWidget {
  const RemindersPage({super.key});

  @override
  ConsumerState<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends ConsumerState<RemindersPage> {
  static const String _kEnabled = 'beetracker_reminder_enabled';
  static const String _kHour = 'beetracker_reminder_hour';
  static const String _kMinute = 'beetracker_reminder_minute';

  late bool _enabled;
  late TimeOfDay _time;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _enabled = prefs.getBool(_kEnabled) ?? false;
    _time = TimeOfDay(
      hour: prefs.getInt(_kHour) ?? 20,
      minute: prefs.getInt(_kMinute) ?? 0,
    );
  }

  Future<void> _save() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(_kEnabled, _enabled);
    await prefs.setInt(_kHour, _time.hour);
    await prefs.setInt(_kMinute, _time.minute);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Reminders')),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.pagePadding),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Daily bookkeeping reminder'),
                  subtitle: Text(
                    'Stay consistent with your daily INR expenses.',
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  ),
                  value: _enabled,
                  onChanged: (v) async {
                    setState(() => _enabled = v);
                    await _save();
                  },
                ),
                Divider(height: 1, color: colors.divider),
                ListTile(
                  title: const Text('Reminder time'),
                  trailing: Text(
                    _time.format(context),
                    style: TextStyle(
                      color: colors.accentGreen,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: _time,
                    );
                    if (picked != null && mounted) {
                      setState(() => _time = picked);
                      await _save();
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
