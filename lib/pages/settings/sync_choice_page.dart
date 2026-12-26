import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

import '../../services/cloud/sync_mode_preferences.dart';
import '../../services/statement/statement_builder.dart';
import '../../theme.dart';

/// "Set up this device" / Settings > Sync screen letting users choose how much
/// history to download while keeping uploads and live sync always on.
class SyncChoicePage extends ConsumerStatefulWidget {
  const SyncChoicePage({super.key, this.isInitialSetup = false});

  final bool isInitialSetup;

  @override
  ConsumerState<SyncChoicePage> createState() => _SyncChoicePageState();
}

class _SyncChoicePageState extends ConsumerState<SyncChoicePage> {
  SyncDeviceSettings _settings = const SyncDeviceSettings();
  bool _loading = true;
  bool _saving = false;

  String _userId() {
    try {
      return supa.Supabase.instance.client.auth.currentUser?.id ?? 'local';
    } catch (_) {
      return 'local';
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await SyncModePreferences.load(_userId());
    if (!mounted) return;
    setState(() {
      _settings = loaded;
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await SyncModePreferences.save(
      _userId(),
      _settings.copyWith(setupCompleted: true),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Sync preferences saved for this device.')),
    );
    if (widget.isInitialSetup && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _pickCutoffDate() async {
    final initial =
        _settings.windowStartUtc?.toLocal() ??
        DateTime.now().subtract(const Duration(days: 90));
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDate: initial,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _settings = _settings.copyWith(
        mode: SyncHistoryMode.recentOnly,
        windowStartUtc: DateTime.utc(picked.year, picked.month, picked.day),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        foregroundColor: t.textPrimary,
        title: Text(
          widget.isInitialSetup ? 'Set up this device' : 'Sync Preferences',
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: t.positive))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Choose how much history to keep on this device. Uploading your new entries and changes is always on.',
                  style: TextStyle(color: t.textSecondary, fontSize: 13.5),
                ),
                const SizedBox(height: 16),
                _ModeCard(
                  t: t,
                  selected: _settings.mode == SyncHistoryMode.everything,
                  title: 'Everything (Recommended)',
                  subtitle:
                      'Download all records and keep syncing both ways. Best for full offline history and reports.',
                  onTap: () => setState(() {
                    _settings = _settings.copyWith(
                      mode: SyncHistoryMode.everything,
                      clearWindowStart: true,
                    );
                  }),
                ),
                const SizedBox(height: 10),
                _ModeCard(
                  t: t,
                  selected: _settings.mode == SyncHistoryMode.recentOnly,
                  title: 'Recent only',
                  subtitle:
                      'Keep only recent records on this device. Older records stay safe in the cloud and account balances stay exact via snapshots.',
                  onTap: () {
                    final cutoff = _settings.windowStartUtc ??
                        DateTime.now()
                            .toUtc()
                            .subtract(const Duration(days: 90));
                    setState(() {
                      _settings = _settings.copyWith(
                        mode: SyncHistoryMode.recentOnly,
                        windowStartUtc: cutoff,
                      );
                    });
                  },
                ),
                if (_settings.mode == SyncHistoryMode.recentOnly) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final days in [90, 180, 365])
                        ActionChip(
                          label: Text('Last ${days ~/ 30} mo'),
                          onPressed: () => setState(() {
                            _settings = _settings.copyWith(
                              windowStartUtc: DateTime.now()
                                  .toUtc()
                                  .subtract(Duration(days: days)),
                            );
                          }),
                        ),
                      ActionChip(
                        label: const Text('Custom date'),
                        onPressed: _pickCutoffDate,
                      ),
                    ],
                  ),
                  if (_settings.windowStartUtc != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Window starts: ${StatementBuilder.formatDate(StatementBuilder.toIstWallClock(_settings.windowStartUtc!))} (IST)',
                        style: TextStyle(color: t.textSecondary, fontSize: 12),
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                _ModeCard(
                  t: t,
                  selected: _settings.mode == SyncHistoryMode.uploadOnly,
                  title: 'Upload only',
                  subtitle:
                      'Do not download older records. Upload what this device has and sync new changes both ways from now on.',
                  onTap: () => setState(() {
                    _settings = _settings.copyWith(
                      mode: SyncHistoryMode.uploadOnly,
                      clearWindowStart: true,
                    );
                  }),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Wi-Fi only downloads',
                          style: TextStyle(color: t.textPrimary),
                        ),
                        value: _settings.wifiOnly,
                        onChanged: (v) => setState(
                          () => _settings = _settings.copyWith(wifiOnly: v),
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<AttachmentDownloadMode>(
                        initialValue: _settings.attachments,
                        dropdownColor: t.card,
                        decoration:
                            const InputDecoration(labelText: 'Attachments'),
                        items: const [
                          DropdownMenuItem(
                            value: AttachmentDownloadMode.never,
                            child: Text('Never download automatically'),
                          ),
                          DropdownMenuItem(
                            value: AttachmentDownloadMode.wifiOnly,
                            child: Text('Wi-Fi only'),
                          ),
                          DropdownMenuItem(
                            value: AttachmentDownloadMode.always,
                            child: Text('Always'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _settings =
                                _settings.copyWith(attachments: v));
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Note: Narrowing your window only uses "Remove from this device" — it never runs "Delete everywhere" on your cloud records.',
                        style: TextStyle(color: t.textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: t.positive,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _saving ? null : _save,
                  child: Text(
                    _saving ? 'Saving...' : 'Save Sync Choice',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.t,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final BeeThemeTokens t;
  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? t.positive : t.border,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? t.positive : t.textSecondary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: t.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(color: t.textSecondary, fontSize: 12.5),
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
