import 'package:beecount_ui/beecount_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cloud_sync/flutter_cloud_sync.dart' hide SyncStatus;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;

import '../../../../l10n/app_localizations.dart';
import '../../../../providers.dart';
import '../../../../services/system/logger_service.dart';
import '../../../shared/branding/bee_artwork.dart';
import '../../../shared/scaffold/widgets/page_scaffold.dart';

class CloudLoginControls extends ConsumerStatefulWidget {
  const CloudLoginControls({super.key});

  @override
  ConsumerState<CloudLoginControls> createState() => _CloudLoginControlsState();
}

class _CloudLoginControlsState extends ConsumerState<CloudLoginControls> {
  final _emailCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  String? _errorText;
  bool _busy = false;
  bool _showPwd = false;
  bool _isSignUp = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  bool _isValidEmail(String s) {
    final t = s.trim();
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t);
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
    if (msg.contains('already registered') || msg.contains('already exists')) {
      return 'An account with this email already exists.';
    }
    if (msg.contains('network') || msg.contains('timeout')) {
      return 'Network error. Please check your connection.';
    }
    return 'Authentication failed. Please try again.';
  }

  Future<void> _submitAuth() async {
    final email = _emailCtrl.text.trim();
    final pwd = _pwdCtrl.text;
    if (!_isValidEmail(email)) {
      setState(() => _errorText = AppLocalizations.of(context).authInvalidEmail);
      return;
    }
    if (_isSignUp && pwd.length < 8) {
      setState(() => _errorText = 'Password must be at least 8 characters.');
      return;
    }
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
      if (_isSignUp) {
        await auth.signUpWithEmail(email: email, password: pwd);
        if (!mounted) return;
        showBeeToast(
          context,
          'Verification link sent to $email. Please check your inbox.',
          tone: BeeTone.success,
        );
      } else {
        await auth.signInWithEmail(email: email, password: pwd);
      }
      if (!mounted) return;

      ref.invalidate(authServiceProvider);
      ref.invalidate(currentAuthUserProvider);
      ref.read(syncStatusRefreshProvider.notifier).state++;
      ref.read(bottomTabIndexProvider.notifier).state = 0;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e, st) {
      if (!mounted) return;
      final msg = _friendlyAuthError(e);
      logger.error('auth', 'Auth failed for $email: $msg', e, st);
      setState(() => _errorText = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _emailCtrl.text.trim();
    if (!_isValidEmail(email)) {
      setState(() => _errorText = 'Enter your email above to reset your password.');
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

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final canPop = Navigator.of(context).canPop();

    return V4PageScaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (canPop)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Center(child: BeeIcon(size: 64, color: cs.primary)),
                  const SizedBox(height: 16),
                  Text(
                    'BeeTracker',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isSignUp
                        ? 'Create your account to sync expenses in INR'
                        : 'Sign in to sync your expenses across devices',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        label: Text('Sign In'),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        label: Text('Sign Up'),
                      ),
                    ],
                    selected: {_isSignUp},
                    onSelectionChanged: _busy
                        ? null
                        : (s) => setState(() {
                              _isSignUp = s.first;
                              _errorText = null;
                            }),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _emailCtrl,
                    enabled: !_busy,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    decoration: InputDecoration(
                      labelText: l.authEmail,
                      hintText: 'you@example.com',
                      prefixIcon: const Icon(Icons.mail_outline_rounded),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _pwdCtrl,
                    enabled: !_busy,
                    obscureText: !_showPwd,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _busy ? null : _submitAuth(),
                    autofillHints: _isSignUp
                        ? const [AutofillHints.newPassword]
                        : const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: l.authPassword,
                      hintText: _isSignUp ? 'Minimum 8 characters' : 'Enter password',
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      suffixIcon: IconButton(
                        icon: Icon(_showPwd
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined),
                        onPressed: () => setState(() => _showPwd = !_showPwd),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  if (!_isSignUp)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _busy ? null : _resetPassword,
                        child: const Text('Forgot password?'),
                      ),
                    )
                  else
                    const SizedBox(height: 12),
                  if (_errorText != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: cs.error.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: cs.error.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        _errorText!,
                        style: TextStyle(color: cs.error, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  FilledButton(
                    onPressed: _busy ? null : _submitAuth,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _busy
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: cs.onPrimary,
                            ),
                          )
                        : Text(
                            _isSignUp ? 'Create Account' : 'Sign In',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String cloudLoginRegisterDocTopic(CloudBackendType? type) => 'supabase';
