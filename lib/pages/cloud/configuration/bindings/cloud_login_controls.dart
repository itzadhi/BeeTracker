import 'package:beecount_ui/beecount_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;

import '../../../../providers.dart';
import '../../../../providers/theme_providers.dart';
import '../../../../services/system/logger_service.dart';
import '../../../../theme.dart';
import '../../../auth/signup_onboarding_page.dart';
import '../../../shared/branding/bee_artwork.dart';

class CloudLoginControls extends ConsumerStatefulWidget {
  const CloudLoginControls({super.key});

  @override
  ConsumerState<CloudLoginControls> createState() => _CloudLoginControlsState();
}

class _CloudLoginControlsState extends ConsumerState<CloudLoginControls> {
  final _emailCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  int _step = 0; // 0 = email, 1 = password
  String? _errorText;
  bool _busy = false;
  bool _showPwd = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  bool _isValidEmail(String s) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());
  }

  String _friendlyAuthError(Object e) {
    String? code;
    if (e is s.AuthApiException) code = e.code;
    if (code != null) {
      switch (code) {
        case 'invalid_credentials':
          return 'Invalid email or password.';
        case 'email_address_not_confirmed':
        case 'email_not_confirmed':
          return 'Please verify your email address before signing in.';
        case 'over_email_send_rate_limit':
          return 'Too many requests. Please wait a moment and try again.';
        case 'user_already_exists':
          return 'An account with this email already exists.';
      }
    }
    final msg = e.toString().toLowerCase();
    if (msg.contains('email') && msg.contains('not') && msg.contains('confirmed')) {
      return 'Please verify your email address before signing in.';
    }
    if (msg.contains('invalid') &&
        (msg.contains('login') ||
            msg.contains('credential') ||
            msg.contains('password'))) {
      return 'Invalid email or password.';
    }
    if (msg.contains('network') || msg.contains('timeout')) {
      return 'Network error. Please check your connection.';
    }
    return 'Sign in failed. Please try again.';
  }

  void _continueFromEmail() {
    if (!_isValidEmail(_emailCtrl.text)) {
      setState(() => _errorText = 'Please enter a valid email address.');
      return;
    }
    setState(() {
      _errorText = null;
      _step = 1;
    });
  }

  Future<void> _submitLogin() async {
    final email = _emailCtrl.text.trim();
    final pwd = _pwdCtrl.text;
    if (pwd.isEmpty) {
      setState(() => _errorText = 'Please enter your password.');
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final auth = await ref.read(authServiceProvider.future);
      await auth.signInWithEmail(email: email, password: pwd);
      if (!mounted) return;

      ref.invalidate(authServiceProvider);
      ref.invalidate(currentAuthUserProvider);
      ref.read(syncStatusRefreshProvider.notifier).state++;
      ref.invalidate(themeModeInitProvider);
      await ref.read(themeModeInitProvider.future);

      if (!mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e, st) {
      if (!mounted) return;
      final msg = _friendlyAuthError(e);
      logger.error('auth', 'Sign in failed for $email: $msg', e, st);
      setState(() => _errorText = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _emailCtrl.text.trim();
    if (!_isValidEmail(email)) {
      setState(() => _errorText = 'Enter a valid email to reset your password.');
      return;
    }
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      final auth = await ref.read(authServiceProvider.future);
      await auth.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      showBeeToast(
        context,
        'Password reset link sent to $email',
        tone: BeeTone.success,
      );
    } catch (e, st) {
      if (!mounted) return;
      logger.error('auth', 'Password reset failed', e, st);
      setState(() => _errorText = _friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSignup() async {
    final signedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const SignupOnboardingPage()),
    );
    if (signedIn == true && mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  if (_step == 1 || canPop)
                    Material(
                      color: t.raised,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          if (_step == 1) {
                            setState(() {
                              _step = 0;
                              _errorText = null;
                            });
                          } else {
                            Navigator.of(context).maybePop();
                          }
                        },
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(Icons.arrow_back_rounded,
                              color: t.textPrimary, size: 20),
                        ),
                      ),
                    ),
                  const Spacer(),
                  Text(
                    'Step ${_step + 1}/2',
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
              child: Center(
                child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(child: BeeIcon(color: t.accent, size: 56)),
                        const SizedBox(height: 18),
                        Text(
                          _step == 0
                              ? 'Sign in to BeeTracker'
                              : 'Enter your password',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: t.textPrimary,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _step == 0
                              ? 'Sync your ledgers, budgets, and settings across devices.'
                              : _emailCtrl.text.trim(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: t.textSecondary,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 28),
                        if (_step == 0) ...[
                          TextField(
                            key: const ValueKey('login-email-field'),
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            textInputAction: TextInputAction.next,
                            onSubmitted: (_) => _continueFromEmail(),
                            decoration: const InputDecoration(
                              labelText: 'Email address',
                              hintText: 'you@example.com',
                              prefixIcon: Icon(Icons.email_outlined),
                            ),
                          ),
                          const SizedBox(height: 18),
                          FilledButton(
                            key: const ValueKey('login-continue-btn'),
                            onPressed: _busy ? null : _continueFromEmail,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                            ),
                            child: const Text('Continue'),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                "Don't have an account?",
                                style: TextStyle(
                                  color: t.textSecondary,
                                  fontSize: 13.5,
                                ),
                              ),
                              TextButton(
                                key: const ValueKey('login-create-account-btn'),
                                onPressed: _busy ? null : _openSignup,
                                child: const Text('Sign up'),
                              ),
                            ],
                          ),
                        ] else ...[
                          TextField(
                            key: const ValueKey('login-password-field'),
                            controller: _pwdCtrl,
                            autofocus: true,
                            obscureText: !_showPwd,
                            onSubmitted: (_) => _submitLogin(),
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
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
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _busy ? null : _resetPassword,
                              child: const Text('Forgot password?'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          FilledButton(
                            key: const ValueKey('login-submit-btn'),
                            onPressed: _busy ? null : _submitLogin,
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
                                : const Text('Sign in'),
                          ),
                        ],
                        if (_errorText != null) ...[
                          const SizedBox(height: 14),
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}
