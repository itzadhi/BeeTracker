import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beecount_ui/beecount_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;

import '../../providers.dart';
import '../../providers/avatar_providers.dart';
import '../../services/system/logger_service.dart';
import '../../services/ui/avatar_service.dart';
import '../../theme.dart';
import '../../utils/password_strength.dart';

class SignupOnboardingPage extends ConsumerStatefulWidget {
  const SignupOnboardingPage({super.key});

  @override
  ConsumerState<SignupOnboardingPage> createState() =>
      _SignupOnboardingPageState();
}

class _SignupOnboardingPageState extends ConsumerState<SignupOnboardingPage> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();

  int _step = 0;
  bool _showPwd = false;
  bool _busy = false;
  String? _errorText;
  String? _uploadedAvatarPath;
  int? _selectedPreset;

  static const _presets = <({IconData icon, Color color, String label})>[
    (icon: Icons.savings_rounded, color: Color(0xFF5B3DF5), label: 'Vault'),
    (icon: Icons.bolt_rounded, color: Color(0xFF3DDC3D), label: 'Spark'),
    (icon: Icons.account_balance_wallet_rounded, color: Color(0xFF0EA5E9), label: 'Wallet'),
    (icon: Icons.eco_rounded, color: Color(0xFF10B981), label: 'Leaf'),
    (icon: Icons.rocket_launch_rounded, color: Color(0xFFF97316), label: 'Rocket'),
    (icon: Icons.star_rounded, color: Color(0xFFEAB308), label: 'Star'),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  bool _isValidEmail(String s) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());
  }

  void _goBack() {
    if (_busy) return;
    if (_step > 0) {
      setState(() {
        _step--;
        _errorText = null;
      });
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _nextStep() async {
    if (_busy) return;
    setState(() => _errorText = null);

    if (_step == 0) {
      final name = _nameCtrl.text.trim();
      if (name.length < 2) {
        setState(() => _errorText = 'Please enter at least 2 characters.');
        return;
      }
      setState(() => _step = 1);
      return;
    }

    if (_step == 1) {
      if (!_isValidEmail(_emailCtrl.text)) {
        setState(() => _errorText = 'Please enter a valid email address.');
        return;
      }
      setState(() => _step = 2);
      return;
    }

    if (_step == 2) {
      final strength = PasswordStrengthEvaluator.evaluate(
        _pwdCtrl.text,
        email: _emailCtrl.text,
        name: _nameCtrl.text,
      );
      if (!strength.isAcceptable) {
        setState(() => _errorText =
            'Please choose a stronger password (at least 8 characters and not a common password).');
        return;
      }
      setState(() => _step = 3);
      return;
    }

    await _completeSignup();
  }

  Future<void> _pickUploadAvatar() async {
    try {
      final path = await AvatarService.pickAndSaveAvatar();
      if (path != null && mounted) {
        setState(() {
          _uploadedAvatarPath = path;
          _selectedPreset = null;
        });
        ref.read(avatarRefreshProvider.notifier).state++;
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = 'Could not pick image: $e');
      }
    }
  }

  Future<Uint8List?> _renderPresetPng(int index) async {
    final preset = _presets[index];
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const size = 192.0;

    final paint = Paint()..color = preset.color;
    canvas.drawCircle(const Offset(size / 2, size / 2), size / 2, paint);

    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(preset.icon.codePoint),
        style: TextStyle(
          fontSize: 88,
          fontFamily: preset.icon.fontFamily,
          package: preset.icon.fontPackage,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset((size - tp.width) / 2, (size - tp.height) / 2),
    );

    final picture = recorder.endRecording();
    final img = await picture.toImage(size.toInt(), size.toInt());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  Future<void> _completeSignup({bool skipAvatar = false}) async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _pwdCtrl.text;

    setState(() {
      _busy = true;
      _errorText = null;
    });

    try {
      if (!skipAvatar && _selectedPreset != null) {
        final bytes = await _renderPresetPng(_selectedPreset!);
        if (bytes != null) {
          await AvatarService.saveAvatarFromBytes(bytes, extension: '.png');
          ref.read(avatarRefreshProvider.notifier).state++;
        }
      } else if (skipAvatar) {
        await AvatarService.deleteAvatar();
        ref.read(avatarRefreshProvider.notifier).state++;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('displayName', name);
      ref.read(displayNameProvider.notifier).state = name;

      final auth = await ref.read(authServiceProvider.future);
      await auth.signUpWithEmail(email: email, password: password);

      try {
        final client = s.Supabase.instance.client;
        if (client.auth.currentUser != null) {
          await client.auth.updateUser(
            s.UserAttributes(data: {'display_name': name}),
          );
          await client.from('profiles').upsert({
            'id': client.auth.currentUser!.id,
            'display_name': name,
          });
        }
      } catch (_) {}

      if (!mounted) return;
      ref.invalidate(authServiceProvider);
      ref.invalidate(currentAuthUserProvider);
      ref.read(syncStatusRefreshProvider.notifier).state++;

      final hasSession = s.Supabase.instance.client.auth.currentSession != null;
      showBeeToast(
        context,
        hasSession
            ? 'Welcome to BeeTracker, $name!'
            : 'Verification link sent to $email. Please check your inbox and sign in.',
        tone: BeeTone.success,
      );

      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop(hasSession);
      }
    } catch (e, st) {
      if (!mounted) return;
      logger.error('auth', 'Onboarding signup failed for $email', e, st);
      setState(() => _errorText = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyError(Object e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('already registered') || msg.contains('already exists')) {
      return 'An account with this email already exists.';
    }
    if (msg.contains('rate') && msg.contains('limit')) {
      return 'Too many requests. Please wait a moment and try again.';
    }
    if (msg.contains('network') || msg.contains('timeout')) {
      return 'Network error. Please check your connection.';
    }
    return 'Could not create account. Please try again.';
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final strength = PasswordStrengthEvaluator.evaluate(
      _pwdCtrl.text,
      email: _emailCtrl.text,
      name: _nameCtrl.text,
    );

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  Material(
                    color: t.raised,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _goBack,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(Icons.arrow_back_rounded,
                            color: t.textPrimary, size: 20),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        key: const ValueKey('signup-progress'),
                        value: (_step + 1) / 4,
                        minHeight: 6,
                        backgroundColor: t.raised,
                        valueColor: AlwaysStoppedAnimation<Color>(t.accent),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    '${_step + 1}/4',
                    style: TextStyle(
                      color: t.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_step == 0) ...[
                      Text(
                        "What's your name?",
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'This will be shown on your profile and shared ledgers.',
                        style: TextStyle(color: t.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 28),
                      TextField(
                        key: const ValueKey('signup-name-field'),
                        controller: _nameCtrl,
                        autofocus: true,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        onSubmitted: (_) => _nextStep(),
                        decoration: const InputDecoration(
                          labelText: 'Full name',
                          hintText: 'e.g. Aarav Sharma',
                        ),
                      ),
                    ] else if (_step == 1) ...[
                      Text(
                        "What's your email?",
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Used to sign in and sync your finances securely.',
                        style: TextStyle(color: t.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 28),
                      TextField(
                        key: const ValueKey('signup-email-field'),
                        controller: _emailCtrl,
                        autofocus: true,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        onSubmitted: (_) => _nextStep(),
                        decoration: const InputDecoration(
                          labelText: 'Email address',
                          hintText: 'you@example.com',
                        ),
                      ),
                    ] else if (_step == 2) ...[
                      Text(
                        'Create a password',
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Use at least 8 characters with a mix of letters, numbers, and symbols.',
                        style: TextStyle(color: t.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        key: const ValueKey('signup-password-field'),
                        controller: _pwdCtrl,
                        autofocus: true,
                        obscureText: !_showPwd,
                        onChanged: (_) => setState(() => _errorText = null),
                        onSubmitted: (_) => _nextStep(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _showPwd = !_showPwd),
                            icon: Icon(
                              _showPwd
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _PasswordStrengthMeter(strength: strength, tokens: t),
                    ] else ...[
                      Text(
                        'Choose a profile icon',
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Upload a photo, pick a preset, or skip for now.',
                        style: TextStyle(color: t.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 24),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickUploadAvatar,
                        icon: const Icon(Icons.upload_rounded),
                        label: Text(_uploadedAvatarPath != null
                            ? 'Photo selected (tap to change)'
                            : 'Upload photo'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Or pick a preset',
                        style: TextStyle(
                          color: t.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _presets.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.05,
                        ),
                        itemBuilder: (_, i) {
                          final preset = _presets[i];
                          final selected = _selectedPreset == i;
                          return InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => setState(() {
                              _selectedPreset = i;
                              _uploadedAvatarPath = null;
                            }),
                            child: Container(
                              decoration: BoxDecoration(
                                color: t.card,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: selected ? t.accent : t.border,
                                  width: selected ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CircleAvatar(
                                    radius: 22,
                                    backgroundColor: preset.color,
                                    child: Icon(preset.icon,
                                        color: Colors.white, size: 22),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    preset.label,
                                    style: TextStyle(
                                      color: t.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (_errorText != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .error
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _errorText!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    key: const ValueKey('signup-next-btn'),
                    onPressed: _busy ? null : _nextStep,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(_step < 3 ? 'Continue' : 'Create account'),
                  ),
                  if (_step == 3) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed:
                          _busy ? null : () => _completeSignup(skipAvatar: true),
                      child: const Text('Skip for now'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PasswordStrengthMeter extends StatelessWidget {
  const _PasswordStrengthMeter({
    required this.strength,
    required this.tokens,
  });

  final PasswordStrengthResult strength;
  final BeeThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (strength.level) {
      PasswordStrengthLevel.weak => scheme.error,
      PasswordStrengthLevel.medium => const Color(0xFFF59E0B),
      PasswordStrengthLevel.strong => tokens.positive,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Password strength',
                style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
              ),
              const Spacer(),
              Text(
                strength.label,
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: strength.score,
              minHeight: 6,
              backgroundColor: tokens.raised,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          if (strength.tips.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final tip in strength.tips)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '• $tip',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
