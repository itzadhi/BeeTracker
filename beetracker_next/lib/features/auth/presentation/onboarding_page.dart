import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import 'auth_controller.dart';

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key, this.initialEmail});

  final String? initialEmail;

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _nameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  int _step = 0; // 0: Name, 1: Password (if new email signup), 2: Avatar
  bool _obscure = true;
  bool _submitting = false;
  String? _selectedAvatar;
  String? _errorText;

  bool get _isAlreadySignedIn =>
      ref.read(authControllerProvider).isAuthenticated;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  (String label, double progress, String tip) _passwordStrength(String pwd) {
    if (pwd.isEmpty) return ('Weak', 0.1, 'Use at least 8 characters.');
    var score = 0;
    if (pwd.length >= 8) score++;
    if (RegExp(r'[A-Z]').hasMatch(pwd)) score++;
    if (RegExp(r'[0-9]').hasMatch(pwd)) score++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(pwd)) score++;

    if (score <= 1) {
      return ('Weak', 0.3, 'Tip: mix uppercase, numbers, or symbols.');
    }
    if (score <= 2) {
      return ('Medium', 0.65, 'Tip: add a symbol or extra length.');
    }
    return ('Strong', 1.0, 'Great password strength.');
  }

  Future<void> _next() async {
    setState(() => _errorText = null);
    if (_step == 0) {
      if (_nameCtrl.text.trim().isEmpty) {
        setState(() => _errorText = 'Please enter your name.');
        return;
      }
      setState(() => _step = _isAlreadySignedIn ? 2 : 1);
      return;
    }

    if (_step == 1) {
      if (_passwordCtrl.text.length < 6) {
        setState(() => _errorText = 'Minimum 6 characters required.');
        return;
      }
      setState(() => _step = 2);
      return;
    }

    await _finish();
  }

  Future<void> _finish() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      final ctrl = ref.read(authControllerProvider.notifier);
      if (_isAlreadySignedIn) {
        await ctrl.completeOnboarding(
          displayName: _nameCtrl.text.trim(),
          avatarUrl: _selectedAvatar,
        );
      } else {
        final email = widget.initialEmail?.trim() ?? '';
        if (email.isEmpty) {
          throw StateError('Missing email address for signup.');
        }
        await ctrl.signUpWithEmail(
          email: email,
          password: _passwordCtrl.text,
          displayName: _nameCtrl.text.trim(),
          avatarUrl: _selectedAvatar,
        );
        if (!mounted) return;
        if (!ref.read(authControllerProvider).isAuthenticated) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Verification email sent. Check your inbox to sign in.',
              ),
            ),
          );
          context.go('/login');
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorText = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _back() {
    if (_step == 0) {
      if (!_isAlreadySignedIn) context.go('/signup');
      return;
    }
    setState(() {
      _step = (_step == 2 && _isAlreadySignedIn) ? 0 : _step - 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final totalSteps = _isAlreadySignedIn ? 2 : 3;
    final currentIndex = (_step == 2 && _isAlreadySignedIn) ? 2 : _step + 1;
    final (strengthLabel, strengthVal, strengthTip) = _passwordStrength(
      _passwordCtrl.text,
    );

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.authPadding,
            vertical: 20,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: _back,
                    style: IconButton.styleFrom(
                      backgroundColor: colors.raised,
                      fixedSize: const Size(40, 40),
                    ),
                    icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: currentIndex / totalSteps,
                        minHeight: 4,
                        backgroundColor: colors.raised,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          colors.accentGreen,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              if (_step == 0) ...[
                Text(
                  'What should we call you?',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _nameCtrl,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _next(),
                  style: TextStyle(color: colors.textPrimary),
                  decoration: const InputDecoration(hintText: 'Full name'),
                ),
              ] else if (_step == 1) ...[
                Text(
                  'Create a password',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _passwordCtrl,
                  obscureText: _obscure,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _next(),
                  style: TextStyle(color: colors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Enter password',
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: strengthVal,
                    minHeight: 5,
                    backgroundColor: colors.raised,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      strengthLabel == 'Strong'
                          ? colors.accentGreen
                          : strengthLabel == 'Medium'
                          ? colors.warning
                          : colors.danger,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$strengthLabel · $strengthTip',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ] else ...[
                Text(
                  'Pick a profile badge',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children:
                      const [
                        'preset:bee',
                        'preset:wallet',
                        'preset:spark',
                        'preset:leaf',
                      ].map((preset) {
                        final selected = _selectedAvatar == preset;
                        return ChoiceChip(
                          label: Text(preset.split(':').last.toUpperCase()),
                          selected: selected,
                          onSelected: (_) => setState(() {
                            _selectedAvatar = selected ? null : preset;
                          }),
                        );
                      }).toList(),
                ),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 14),
                Text(
                  _errorText!,
                  style: TextStyle(color: colors.danger, fontSize: 13),
                ),
              ],
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _next,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.textPrimary,
                    foregroundColor: colors.background,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    ),
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          _step == 2 ? 'Finish' : 'Continue',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
