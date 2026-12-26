import 'package:beecount_ui/beecount_ui.dart';
import 'package:flutter_cloud_sync/flutter_cloud_sync.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cloud_sync_supabase/flutter_cloud_sync_supabase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;

import '../../../../providers.dart';
import '../../../../services/cloud/default_cloud_bootstrap.dart';
import '../../../../services/system/logger_service.dart';
import '../../../../theme.dart';
import '../../../auth/auth_ui_parts.dart';
import '../../../auth/signup_onboarding_page.dart';

class CloudLoginControls extends ConsumerStatefulWidget {
  const CloudLoginControls({super.key});

  @override
  ConsumerState<CloudLoginControls> createState() => _CloudLoginControlsState();
}

class _CloudLoginControlsState extends ConsumerState<CloudLoginControls>
    with WidgetsBindingObserver {
  final _emailCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  final _emailFocus = FocusNode();
  final _pwdFocus = FocusNode();

  String? _emailError;
  String? _pwdError;
  String? _formError;
  bool _busy = false;
  bool _awaitingOAuthReturn = false;
  bool _showPwd = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _emailFocus.addListener(() {
      if (!_emailFocus.hasFocus && mounted) {
        _validateEmail(setErrorState: true);
      }
    });
    _pwdFocus.addListener(() {
      if (!_pwdFocus.hasFocus && mounted && _pwdCtrl.text.isNotEmpty) {
        _validatePassword(setErrorState: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingOAuthReturn) {
      Future<void>.delayed(const Duration(milliseconds: 2000), () {
        if (!mounted || !_awaitingOAuthReturn) return;
        s.Session? session;
        try {
          session = s.Supabase.instance.client.auth.currentSession;
        } catch (e) {
          logger.warning(
            'auth',
            'OAuth return session check failed (type=${e.runtimeType})',
          );
        }
        if (session == null) {
          logger.warning(
            'auth',
            'Google OAuth resumed without session (deep link callback not received or cancelled)',
          );
          setState(() {
            _awaitingOAuthReturn = false;
            _busy = false;
            _formError =
                'Google sign-in did not complete. Please try again.';
          });
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _emailCtrl.dispose();
    _pwdCtrl.dispose();
    _emailFocus.dispose();
    _pwdFocus.dispose();
    super.dispose();
  }

  bool _isValidEmail(String s) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());
  }

  bool _validateEmail({bool setErrorState = true}) {
    final email = _emailCtrl.text.trim().toLowerCase();
    String? err;
    if (email.isEmpty) {
      err = 'Please enter your email.';
    } else if (!_isValidEmail(email)) {
      err = 'Please enter a valid email address.';
    }
    if (setErrorState && mounted) {
      setState(() => _emailError = err);
    }
    return err == null;
  }

  bool _validatePassword({bool setErrorState = true}) {
    final pwd = _pwdCtrl.text;
    String? err;
    if (pwd.isEmpty) {
      err = 'Please enter your password.';
    }
    if (setErrorState && mounted) {
      setState(() => _pwdError = err);
    }
    return err == null;
  }

  String _authErrorMeta(Object e) {
    if (e is s.AuthApiException) {
      return 'type=${e.runtimeType} status=${e.statusCode ?? 'none'} code=${e.code ?? 'none'}';
    }
    if (e is s.AuthRetryableFetchException) {
      return 'type=${e.runtimeType} status=${e.statusCode ?? 'none'}';
    }
    if (e is s.AuthException) {
      return 'type=${e.runtimeType} status=${e.statusCode ?? 'none'}';
    }
    if (e is PlatformException) {
      return 'type=${e.runtimeType} code=${e.code}';
    }
    return 'type=${e.runtimeType}';
  }

  String _friendlyAuthError(Object e) {
    if (e is s.AuthRetryableFetchException) {
      return 'Server is temporarily unavailable. Please try again shortly.';
    }
    if (e is s.AuthApiException) {
      switch (e.code) {
        case 'invalid_credentials':
          return 'Invalid email or password. If you signed up with Google, tap Continue with Google or use Forgot Password to set a password.';
        case 'email_address_not_confirmed':
        case 'email_not_confirmed':
          return 'Please verify your email address before logging in.';
        case 'over_email_send_rate_limit':
        case 'over_request_rate_limit':
          return 'Too many requests. Please wait a moment and try again.';
        case 'user_already_exists':
          return 'An account with this email already exists.';
        case 'provider_disabled':
          return 'Google sign-in is not configured on the server yet.';
        case 'session_expired':
        case 'refresh_token_not_found':
          return 'Your session expired. Please sign in again.';
      }
      final status = int.tryParse(e.statusCode ?? '');
      if (status != null && status >= 500) {
        return 'Authentication server is unavailable. Please try again later.';
      }
    }
    final msg = e.toString().toLowerCase();
    if (msg.contains('provider is not enabled') ||
        msg.contains('unsupported provider')) {
      return 'Google sign-in is not configured in Supabase yet.';
    }
    if (msg.contains('email') &&
        msg.contains('not') &&
        msg.contains('confirmed')) {
      return 'Please verify your email address before logging in.';
    }
    if (msg.contains('invalid') &&
        (msg.contains('login') ||
            msg.contains('credential') ||
            msg.contains('password'))) {
      return 'Invalid email or password. If you signed up with Google, tap Continue with Google or use Forgot Password to set a password.';
    }
    if (msg.contains('session') && msg.contains('expired')) {
      return 'Your session expired. Please sign in again.';
    }
    if (msg.contains('auth is not configured') ||
        msg.contains('must initialize the supabase instance')) {
      return 'Cloud authentication is not configured yet. Please check your connection and try again.';
    }
    if (msg.contains('handshakeexception') || msg.contains('certificate')) {
      return 'Secure connection failed. Please check your device date/time and network.';
    }
    if (msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('connection refused') ||
        msg.contains('network')) {
      return 'No internet connection. Please check your network.';
    }
    if (msg.contains('timeout')) {
      return 'Request timed out. Please check your connection and try again.';
    }
    return 'Unable to sign in right now. Please try again.';
  }

  Future<CloudAuthService> _ensureAuthReady() async {
    final auth = await ref.read(authServiceProvider.future);
    if (auth is NoopAuthService) {
      logger.warning(
        'auth',
        'Auth service was unconfigured; retrying default cloud bootstrap',
      );
      await DefaultCloudBootstrap.ensureDefaultCloudConfigured();
      ref.invalidate(activeCloudConfigProvider);
      ref.invalidate(activeCloudRuntimeProvider);
      ref.invalidate(authServiceProvider);
      return await ref.read(authServiceProvider.future);
    }
    return auth;
  }

  Future<void> _submitLogin() async {
    if (_busy) return;
    final okEmail = _validateEmail(setErrorState: true);
    final okPwd = _validatePassword(setErrorState: true);
    if (!okEmail || !okPwd) return;

    setState(() {
      _busy = true;
      _formError = null;
    });

    final normalizedEmail = _emailCtrl.text.trim().toLowerCase();
    var signedIn = false;
    try {
      final auth = await _ensureAuthReady();
      await auth.signInWithEmail(
        email: normalizedEmail,
        password: _pwdCtrl.text,
      );
      signedIn = true;
      TextInput.finishAutofillContext();
    } catch (e, st) {
      if (!mounted) return;
      final msg = _friendlyAuthError(e);
      logger.error('auth', 'Email login failed (${_authErrorMeta(e)})', e, st);
      setState(() => _formError = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    if (!signedIn || !mounted) return;
    try {
      ref.read(syncStatusRefreshProvider.notifier).state++;
      ref.invalidate(themeModeInitProvider);
      await ref.read(themeModeInitProvider.future);
    } catch (e, st) {
      logger.warning('auth', 'Post-login theme/sync refresh failed: $e', st);
    }
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _continueWithGoogle() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _awaitingOAuthReturn = true;
      _formError = null;
    });
    try {
      final auth = await _ensureAuthReady();
      if (auth is NoopAuthService) {
        throw StateError('Auth is not configured');
      }
      bool launched = true;
      if (auth is SupabaseAuthService) {
        launched = await auth.signInWithGoogle();
      } else {
        launched = await s.Supabase.instance.client.auth.signInWithOAuth(
          s.OAuthProvider.google,
          redirectTo: SupabaseAuthService.mobileOAuthDeepLink,
          authScreenLaunchMode: s.LaunchMode.externalApplication,
        );
      }
      if (!launched && mounted) {
        logger.warning(
          'auth',
          'Google OAuth browser launch returned false',
        );
        setState(() {
          _awaitingOAuthReturn = false;
          _busy = false;
          _formError =
              'Could not open Google sign-in. Check browser availability.';
        });
      }
    } catch (e, st) {
      if (!mounted) return;
      logger.error(
        'auth',
        'Google sign-in failed (${_authErrorMeta(e)})',
        e,
        st,
      );
      setState(() {
        _awaitingOAuthReturn = false;
        _busy = false;
        _formError = _friendlyAuthError(e);
      });
    }
  }

  Future<void> _resetPassword() async {
    if (_busy) return;
    if (!_validateEmail(setErrorState: true)) return;

    final email = _emailCtrl.text.trim().toLowerCase();
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      final auth = await _ensureAuthReady();
      await auth.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      showBeeToast(
        context,
        'Password reset email sent to $email',
        tone: BeeTone.success,
      );
    } catch (e, st) {
      if (!mounted) return;
      logger.error(
        'auth',
        'Password reset failed (${_authErrorMeta(e)})',
        e,
        st,
      );
      setState(() => _formError = _friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openSignup() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SignupOnboardingPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final errorColor = Theme.of(context).colorScheme.error;

    return Scaffold(
      backgroundColor: t.bg,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                    const AuthBackButton(),
                    const SizedBox(height: 24),
                    Text(
                      'Log in to Wave Tracker',
                      style: TextStyle(
                        color: t.textPrimary,
                        fontSize: 32,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 28),
                    AutofillGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AuthLabeledField(
                            fieldKey: const ValueKey('login-email-field'),
                            label: 'Email',
                            controller: _emailCtrl,
                            focusNode: _emailFocus,
                            hint: 'you@example.com',
                            errorText: _emailError,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            onChanged: (_) {
                              if (_emailError != null) {
                                _validateEmail(setErrorState: true);
                              }
                            },
                            onSubmitted: (_) => _pwdFocus.requestFocus(),
                          ),
                          const SizedBox(height: 18),
                          AuthLabeledField(
                            fieldKey: const ValueKey('login-password-field'),
                            label: 'Password',
                            controller: _pwdCtrl,
                            focusNode: _pwdFocus,
                            hint: 'Your password',
                            errorText: _pwdError,
                            obscureText: !_showPwd,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.password],
                            onChanged: (_) {
                              if (_pwdError != null) {
                                _validatePassword(setErrorState: true);
                              }
                            },
                            onSubmitted: (_) => _submitLogin(),
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => _showPwd = !_showPwd),
                              icon: Icon(
                                _showPwd
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                color: t.textSecondary,
                                size: 20,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    GestureDetector(
                      key: const ValueKey('login-forgot-password-btn'),
                      onTap: _busy ? null : _resetPassword,
                      child: Text(
                        'Forgot Password?',
                        style: TextStyle(
                          color: t.positive,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (_formError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _formError!,
                        style: TextStyle(color: errorColor, fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 20),
                    AuthPrimaryButton(
                      key: const ValueKey('login-submit-btn'),
                      label: 'Login',
                      loading: _busy,
                      onPressed: _submitLogin,
                    ),
                    const SizedBox(height: 20),
                    const AuthOrDivider(),
                    const SizedBox(height: 20),
                    AuthGoogleButton(
                      key: const ValueKey('login-google-btn'),
                      loading: _busy,
                      onPressed: _continueWithGoogle,
                    ),
                    const SizedBox(height: 24),
                    Center(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          Text(
                            "Don't have an account? ",
                            style: TextStyle(
                              color: t.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          GestureDetector(
                            key: const ValueKey('login-create-account-btn'),
                            onTap: _busy ? null : _openSignup,
                            child: Text(
                              'Sign up',
                              style: TextStyle(
                                color: t.positive,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
        ),
      ),
    );
  }
}
