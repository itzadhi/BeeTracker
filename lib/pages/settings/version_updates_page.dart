import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../services/update/app_update_verifier.dart';
import '../../services/update/auto_update_preferences.dart';
import '../../theme.dart';

enum _UpdateCheckState {
  idle,
  checking,
  upToDate,
  available,
  failed,
}

/// Dedicated Version and Updates settings page for Wave Tracker.
class VersionUpdatesPage extends StatefulWidget {
  const VersionUpdatesPage({super.key});

  @override
  State<VersionUpdatesPage> createState() => _VersionUpdatesPageState();
}

class _VersionUpdatesPageState extends State<VersionUpdatesPage> {
  PackageInfo? _pkg;
  AutoUpdateSettings _auto = const AutoUpdateSettings();
  _UpdateCheckState _state = _UpdateCheckState.idle;
  AppVersionInfo? _latest;
  String? _statusMessage;
  DateTime? _lastChecked;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final pkg = await PackageInfo.fromPlatform();
    final auto = await AutoUpdatePreferences.load();
    if (!mounted) return;
    setState(() {
      _pkg = pkg;
      _auto = auto;
      _loading = false;
    });
  }

  bool get _isPlayInstall =>
      (_pkg?.installerStore ?? '').toLowerCase() == 'com.android.vending';

  String _installerLabel() {
    final store = (_pkg?.installerStore ?? '').toLowerCase();
    if (store == 'com.android.vending') return 'Google Play';
    if (store == 'com.beetracker.app') return 'Wave Tracker self-update';
    if (store == 'com.google.android.packageinstaller') {
      return 'Android Package Installer';
    }
    return store.isEmpty ? 'Direct install' : store;
  }

  Future<void> _checkForUpdates() async {
    if (_state == _UpdateCheckState.checking) return;
    setState(() {
      _state = _UpdateCheckState.checking;
      _statusMessage = null;
    });
    try {
      final base = Uri.parse(AppVersionInfo.endpointUrl);
      final uri = base.replace(queryParameters: {
        ...base.queryParameters,
        'ts': DateTime.now().millisecondsSinceEpoch.toString(),
      });
      final res = await http
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        if (!mounted) return;
        setState(() {
          _state = _UpdateCheckState.failed;
          _statusMessage = 'Update server returned HTTP ${res.statusCode}.';
        });
        return;
      }
      final info = AppVersionInfo.tryParse(jsonDecode(res.body));
      if (info == null) {
        if (!mounted) return;
        setState(() {
          _state = _UpdateCheckState.failed;
          _statusMessage = 'Received invalid update metadata.';
        });
        return;
      }
      final installedCode = int.tryParse(_pkg?.buildNumber ?? '0') ?? 0;
      final now = DateTime.now();
      final nextAuto = _auto.copyWith(
        lastAutoCheckIso: now.toUtc().toIso8601String(),
        lastAutoResult: info.isNewerThan(installedCode)
            ? 'Update ${info.latestVersion} available'
            : 'Up to date',
      );
      await AutoUpdatePreferences.save(nextAuto);
      if (!mounted) return;
      setState(() {
        _auto = nextAuto;
        _latest = info;
        _lastChecked = now;
        _state = info.isNewerThan(installedCode)
            ? _UpdateCheckState.available
            : _UpdateCheckState.upToDate;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = _UpdateCheckState.failed;
        _statusMessage = 'Could not reach update service. Check your connection.';
      });
    }
  }

  Future<void> _toggleAutoUpdate(bool next) async {
    if (!next) {
      final updated = await AutoUpdatePreferences.revokeConsent();
      if (!mounted) return;
      setState(() => _auto = updated);
      return;
    }
    final agreed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enable auto-update?'),
        content: const Text(
          'Wave Tracker will check for new versions in the background, '
          'download updates on Wi-Fi, verify their integrity and signing '
          'certificate, and install them when Android allows it (or notify '
          'you for one-tap install). The app may restart after updating. '
          'You can turn this off anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Enable'),
          ),
        ],
      ),
    );
    if (agreed != true) return;
    final appVer = '${_pkg?.version ?? 'unknown'}+${_pkg?.buildNumber ?? '0'}';
    final updated = await AutoUpdatePreferences.grantConsent(appVersion: appVer);
    if (!mounted) return;
    setState(() => _auto = updated);
  }

  Future<void> _updateOption(AutoUpdateSettings next) async {
    await AutoUpdatePreferences.save(next);
    if (!mounted) return;
    setState(() => _auto = next);
  }

  void _showDiagnostics() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final t = BeeTheme.tokensOf(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Why didn't it update?",
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                _diagRow(ctx, 'Install source', _installerLabel()),
                _diagRow(ctx, 'Auto-update consent',
                    _auto.enabled ? 'Granted (v${_auto.consentVersion ?? '1.0'})' : 'Off'),
                _diagRow(ctx, 'Wi-Fi only', _auto.wifiOnly ? 'On' : 'Off'),
                _diagRow(ctx, 'While charging only',
                    _auto.chargingOnly ? 'On' : 'Off'),
                _diagRow(ctx, 'Last result',
                    _auto.lastAutoResult ?? 'No checks yet'),
                const SizedBox(height: 8),
                Text(
                  'On Motorola devices, set Battery usage for Wave Tracker to '
                  'Unrestricted so SleepMode does not pause background checks.',
                  style: TextStyle(color: t.textSecondary, fontSize: 12.5),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _diagRow(BuildContext context, String label, String value) {
    final t = BeeTheme.tokensOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: t.textSecondary, fontSize: 13)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: t.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        title: const Text('Version and updates'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _SectionCard(
                  title: 'Current version',
                  children: [
                    _InfoRow(
                      label: 'Version',
                      value: '${_pkg?.version ?? '—'} (build ${_pkg?.buildNumber ?? '—'})',
                    ),
                    _InfoRow(label: 'Channel', value: 'Stable'),
                    _InfoRow(label: 'Install source', value: _installerLabel()),
                    const _InfoRow(
                      label: 'Signing key',
                      value: 'a78889ba…79ff659',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_isPlayInstall)
                  const _SectionCard(
                    title: 'Updates',
                    children: [
                      Text('Updates are managed by Google Play.'),
                    ],
                  )
                else ...[
                  _SectionCard(
                    title: 'Check for updates',
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _state == _UpdateCheckState.checking
                              ? null
                              : _checkForUpdates,
                          icon: _state == _UpdateCheckState.checking
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.system_update_rounded),
                          label: Text(
                            _state == _UpdateCheckState.checking
                                ? 'Checking...'
                                : 'Check for updates',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_lastChecked != null)
                        Text(
                          'Last checked: ${_lastChecked!.toLocal().toString().substring(0, 16)}',
                          style: TextStyle(color: t.textSecondary, fontSize: 12),
                        ),
                      if (_state == _UpdateCheckState.upToDate)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Wave Tracker is up to date.',
                            style: TextStyle(color: t.positive, fontSize: 13),
                          ),
                        ),
                      if (_state == _UpdateCheckState.available && _latest != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Version ${_latest!.latestVersion} available '
                          '(${formatApkSize(_latest!.apkSize)})'
                          '${_latest!.mandatory ? ' • Mandatory' : ''}',
                          style: TextStyle(
                            color: t.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _latest!.releaseNotes,
                          style: TextStyle(color: t.textSecondary, fontSize: 12.5),
                        ),
                      ],
                      if (_state == _UpdateCheckState.failed &&
                          _statusMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            _statusMessage!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _SectionCard(
                    title: 'Auto-update',
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Automatic updates'),
                        subtitle: Text(
                          _auto.enabled
                              ? 'Auto-update is on'
                              : 'Off (recommended opt-in)',
                        ),
                        value: _auto.enabled,
                        onChanged: _toggleAutoUpdate,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Wi-Fi only'),
                        value: _auto.wifiOnly,
                        onChanged: _auto.enabled
                            ? (v) => _updateOption(_auto.copyWith(wifiOnly: v))
                            : null,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Only while charging'),
                        value: _auto.chargingOnly,
                        onChanged: _auto.enabled
                            ? (v) =>
                                _updateOption(_auto.copyWith(chargingOnly: v))
                            : null,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Notify after update'),
                        value: _auto.notifyAfterUpdate,
                        onChanged: _auto.enabled
                            ? (v) => _updateOption(
                                _auto.copyWith(notifyAfterUpdate: v))
                            : null,
                      ),
                      if (_auto.consentedAtIso != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Consent recorded: ${_auto.consentedAtIso!.substring(0, 10)} '
                            '(v${_auto.consentVersion ?? '1.0'})',
                            style: TextStyle(color: t.textSecondary, fontSize: 12),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _showDiagnostics,
                          icon: const Icon(Icons.help_outline_rounded, size: 18),
                          label: const Text("Why didn't it update?"),
                        ),
                      ),
                    ],
                  ),
                  if (_auto.recentInstalls.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _SectionCard(
                      title: 'Recent updates',
                      children: [
                        for (final item in _auto.recentInstalls)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(item, style: TextStyle(color: t.textPrimary)),
                          ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: t.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: t.textSecondary, fontSize: 13)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: t.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
