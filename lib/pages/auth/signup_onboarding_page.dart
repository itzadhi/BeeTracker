import 'dart:async';
import 'dart:ui' as ui;

import 'package:beecount_ui/beecount_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cloud_sync_supabase/flutter_cloud_sync_supabase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;

import '../../providers.dart';
import '../../providers/auth_flow_provider.dart';
import '../../providers/avatar_providers.dart';
import '../../services/system/logger_service.dart';
import '../../services/ui/avatar_service.dart';
import '../../theme.dart';
import '../../utils/password_strength.dart';
import 'auth_ui_parts.dart';

class SignupOnboardingPage extends ConsumerStatefulWidget {
  const SignupOnboardingPage({
    super.key,
    this.resumeForSignedInUser = false,
    this.initialStep = 0,
    this.initialName = '',
    this.initialNeedsAvatar = true,
  });

  final bool resumeForSignedInUser;
  final int initialStep;
  final String initialName;
  final bool initialNeedsAvatar;

  @override
  ConsumerState<SignupOnboardingPage> createState() =>
      _SignupOnboardingPageState();
}

class _SignupOnboardingPageState extends ConsumerState<SignupOnboardingPage>
    with WidgetsBindingObserver {
  final _emailCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();

  final _emailFocus = FocusNode();
  final _nameFocus = FocusNode();
  final _pwdFocus = FocusNode();

  /// 0 = Signup entry (Google + Email), 1 = Name, 2 = Password, 3 = Profile icon
  int _step = 0;
  bool _isGoogleOnboarding = false;
  bool _needsAvatarStep = true;

  bool _showPwd = false;
  bool _busy = false;
  String? _fieldError;
  String? _formError;
  String? _uploadedAvatarPath;
  int? _selectedPreset;
  StreamSubscription<s.AuthState>? _authSub;

  static const _presets = <({IconData icon, Color color, String label})>[
    (icon: Icons.savings_rounded, color: Color(0xFF5B3DF5), label: 'Vault'),
    (icon: Icons.bolt_rounded, color: Color(0xFF3DDC3D), label: 'Spark'),
    (
      icon: Icons.account_balance_wallet_rounded,
      color: Color(0xFF0EA5E9),
      label: 'Wallet',
    ),
    (icon: Icons.eco_rounded, color: Color(0xFF10B981), label: 'Leaf'),
    (
      icon: Icons.rocket_launch_rounded,
      color: Color(0xFFF97316),
      label: 'Rocket',
    ),
    (icon: Icons.star_rounded, color: Color(0xFFEAB308), label: 'Star'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _step = widget.initialStep;
    if (widget.resumeForSignedInUser) {
      _isGoogleOnboarding = true;
      _needsAvatarStep = widget.initialNeedsAvatar;
      if (widget.initialName.isNotEmpty) {
        _nameCtrl.text = widget.initialName;
      }
    }
    _emailFocus.addListener(() {
      if (!_emailFocus.hasFocus && mounted && _step == 0) {
        _validateEmail();
      }
    });
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && mounted && _step == 1) {
        _validateName();
      }
    });
    _pwdFocus.addListener(() {
      if (!_pwdFocus.hasFocus && mounted && _step == 2 && _pwdCtrl.text.isNotEmpty) {
        _validatePassword();
      }
    });
    if (!widget.resumeForSignedInUser) {
      _listenGoogleReturn();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _busy && !_isGoogleOnboarding) {
      // If user returned from external OAuth browser without completing sign-in,
      // clear _busy after a short grace window for deep-link delivery.
      Future<void>.delayed(const Duration(milliseconds: 1500), () {
        if (!mounted || !_busy) return;
        s.Session? session;
        try {
          session = s.Supabase.instance.client.auth.currentSession;
        } catch (_) {}
        if (session == null) {
          setState(() => _busy = false);
        }
      });
    }
  }

  void _listenGoogleReturn() {
    try {
      _authSub = s.Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        final user = data.session?.user;
        if (data.event == s.AuthChangeEvent.signedIn &&
            user != null &&
            mounted &&
            _busy) {
          unawaited(_handleGoogleUserSignedIn(user));
        }
      });
    } catch (_) {}
  }

  Future<void> _handleGoogleUserSignedIn(s.User user) async {
    final meta = user.userMetadata ?? const <String, dynamic>{};
    final googleName = (meta['full_name'] ?? meta['name'])?.toString().trim();
    final googlePhoto =
        (meta['avatar_url'] ?? meta['picture'])?.toString().trim();

    if (googleName != null && googleName.isNotEmpty) {
      _nameCtrl.text = googleName;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('displayName', googleName);
      ref.read(displayNameProvider.notifier).state = googleName;
    }

    bool hasAvatar = false;
    if (googlePhoto != null && googlePhoto.startsWith('http')) {
      try {
        final res = await http
            .get(Uri.parse(googlePhoto))
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          final saved = await AvatarService.saveAvatarFromBytes(
            res.bodyBytes,
            extension: '.jpg',
          );
          if (saved != null) {
            hasAvatar = true;
            ref.read(avatarRefreshProvider.notifier).state++;
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _isGoogleOnboarding = true;
      _needsAvatarStep = !hasAvatar;
    });

    if (googleName == null || googleName.isEmpty) {
      setState(() => _step = 1);
    } else if (!hasAvatar) {
      setState(() => _step = 3);
    } else {
      _finishToHome(user.id, googleName);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    _emailCtrl.dispose();
    _nameCtrl.dispose();
    _pwdCtrl.dispose();
    _emailFocus.dispose();
    _nameFocus.dispose();
    _pwdFocus.dispose();
    super.dispose();
  }

  bool _isValidEmail(String s) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());
  }

  bool _validateEmail() {
    final email = _emailCtrl.text.trim();
    String? err;
    if (email.isEmpty) {
      err = 'Please enter your email.';
    } else if (!_isValidEmail(email)) {
      err = 'Please enter a valid email address.';
    }
    setState(() => _fieldError = err);
    return err == null;
  }

  bool _validateName() {
    final name = _nameCtrl.text.trim();
    String? err;
    if (name.length < 2) {
      err = 'Please enter at least 2 characters.';
    }
    setState(() => _fieldError = err);
    return err == null;
  }

  bool _validatePassword() {
    final strength = PasswordStrengthEvaluator.evaluate(
      _pwdCtrl.text,
      email: _emailCtrl.text,
      name: _nameCtrl.text,
    );
    String? err;
    if (!strength.isAcceptable) {
      err = 'Use at least 8 characters and avoid common passwords.';
    }
    setState(() => _fieldError = err);
    return err == null;
  }

  void _goBack() {
    if (_busy) return;
    setState(() {
      _fieldError = null;
      _formError = null;
    });
    if (_step == 3 && _isGoogleOnboarding) {
      if (_nameCtrl.text.trim().isEmpty) {
        setState(() => _step = 1);
      } else {
        Navigator.of(context).maybePop();
      }
      return;
    }
    if (_step > 0) {
      setState(() => _step--);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _nextStep() async {
    if (_busy) return;
    setState(() => _formError = null);

    if (_step == 0) {
      if (!_validateEmail()) return;
      setState(() {
        _fieldError = null;
        _step = 1;
      });
      return;
    }

    if (_step == 1) {
      if (!_validateName()) return;
      if (_isGoogleOnboarding) {
        final name = _nameCtrl.text.trim();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('displayName', name);
        ref.read(displayNameProvider.notifier).state = name;
        if (_needsAvatarStep) {
          setState(() {
            _fieldError = null;
            _step = 3;
          });
        } else {
          final uid = s.Supabase.instance.client.auth.currentUser?.id;
          _finishToHome(uid, name);
        }
        return;
      }
      setState(() {
        _fieldError = null;
        _step = 2;
      });
      return;
    }

    if (_step == 2) {
      if (!_validatePassword()) return;
      setState(() {
        _fieldError = null;
        _step = 3;
      });
      return;
    }

    await _completeSignup();
  }

  Future<void> _continueWithGoogle() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      final auth = await ref.read(authServiceProvider.future);
      if (auth is SupabaseAuthService) {
        final launched = await auth.signInWithGoogle();
        if (!launched && mounted) {
          setState(() {
            _busy = false;
            _formError =
                'Could not open Google sign-in. Check browser availability.';
          });
        }
      } else {
        await s.Supabase.instance.client.auth.signInWithOAuth(
          s.OAuthProvider.google,
          redirectTo: SupabaseAuthService.mobileOAuthDeepLink,
          authScreenLaunchMode: s.LaunchMode.externalApplication,
        );
      }
    } catch (e, st) {
      if (!mounted) return;
      logger.error('auth', 'Google signup failed', e, st);
      setState(() {
        _busy = false;
        _formError = _friendlyError(e);
      });
    }
  }

  Future<void> _pickUploadAvatar() async {
    try {
      final path = await AvatarService.pickAndSaveAvatar();
      if (path != null && mounted) {
        setState(() {
          _uploadedAvatarPath = path;
          _selectedPreset = null;
          _formError = null;
        });
        ref.read(avatarRefreshProvider.notifier).state++;
      }
    } catch (e) {
      if (mounted) {
        setState(() => _formError = 'Could not pick image: $e');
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
      _formError = null;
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

      if (!_isGoogleOnboarding && !widget.resumeForSignedInUser) {
        final auth = await ref.read(authServiceProvider.future);
        await auth.signUpWithEmail(email: email, password: password);
        TextInput.finishAutofillContext();
      }

      s.User? activeUser;
      try {
        activeUser = s.Supabase.instance.client.auth.currentUser;
      } catch (_) {}

      if (activeUser != null) {
        await markOnboardingProfileComplete(
          ref,
          userId: activeUser.id,
          displayName: name,
        );
      }

      if (!mounted) return;
      _finishToHome(activeUser?.id, name, email: email);
    } catch (e, st) {
      if (!mounted) return;
      logger.error('auth', 'Onboarding signup failed for $email', e, st);
      setState(() => _formError = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _finishToHome(String? uid, String name, {String? email}) {
    if (uid != null && uid.isNotEmpty) {
      unawaited(markOnboardingProfileComplete(
        ref,
        userId: uid,
        displayName: name,
      ));
    } else {
      ref.invalidate(authProfileBootstrapProvider);
    }
    ref.read(syncStatusRefreshProvider.notifier).state++;

    bool hasSession = false;
    try {
      hasSession = s.Supabase.instance.client.auth.currentSession != null;
    } catch (_) {}

    showBeeToast(
      context,
      hasSession
          ? 'Welcome to BeeTracker, $name!'
          : 'Verification link sent to ${email ?? _emailCtrl.text.trim()}. Please check your inbox and log in.',
      tone: BeeTone.success,
    );

    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(hasSession);
    }
  }

  String _friendlyError(Object e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('already registered') || msg.contains('already exists')) {
      return 'An account with this email already exists.';
    }
    if (msg.contains('provider is not enabled') ||
        msg.contains('unsupported provider')) {
      return 'Google sign-in is not configured in Supabase yet.';
    }
    if (msg.contains('rate') && msg.contains('limit')) {
      return 'Too many requests. Please wait a moment and try again.';
    }
    if (msg.contains('socketexception') ||
        msg.contains('network') ||
        msg.contains('failed host lookup') ||
        msg.contains('timeout')) {
      return 'No internet connection. Please check your network.';
    }
    return 'Could not create account. Please try again.';
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final errorColor = Theme.of(context).colorScheme.error;

    if (_step == 0) {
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
                AuthBackButton(onTap: _goBack),
                const SizedBox(height: 24),
                Text(
                  'Get your free account',
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 32,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 28),
                AuthGoogleButton(
                  key: const ValueKey('signup-google-btn'),
                  loading: _busy,
                  onPressed: _continueWithGoogle,
                ),
                const SizedBox(height: 22),
                const AuthOrDivider(),
                const SizedBox(height: 22),
                AuthLabeledField(
                  fieldKey: const ValueKey('signup-email-field'),
                  label: 'Email',
                  controller: _emailCtrl,
                  focusNode: _emailFocus,
                  hint: 'you@example.com',
                  errorText: _fieldError,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.email],
                  onChanged: (_) {
                    if (_fieldError != null) _validateEmail();
                  },
                  onSubmitted: (_) => _nextStep(),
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
                  key: const ValueKey('signup-next-btn'),
                  label: 'Continue with Email',
                  loading: _busy,
                  onPressed: _nextStep,
                ),
                const SizedBox(height: 24),
                Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      Text(
                        'Already have an account? ',
                        style: TextStyle(
                          color: t.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      GestureDetector(
                        key: const ValueKey('signup-login-link'),
                        onTap: _busy ? null : () => Navigator.of(context).pop(),
                        child: Text(
                          'Login',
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
              ],
            ),
          ),
        ),
      );
    }

    final strength = PasswordStrengthEvaluator.evaluate(
      _pwdCtrl.text,
      email: _emailCtrl.text,
      name: _nameCtrl.text,
    );

    return Scaffold(
      backgroundColor: t.bg,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
              child: Row(
                children: [
                  AuthBackButton(onTap: _goBack),
                  const SizedBox(width: 14),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        key: const ValueKey('signup-progress'),
                        value: _step / 3,
                        minHeight: 4,
                        backgroundColor: t.raised,
                        valueColor: AlwaysStoppedAnimation<Color>(t.positive),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '$_step/3',
                    style: TextStyle(
                      color: t.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_step == 1) ...[
                      Text(
                        "What's your name?",
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'This will be shown on your profile and shared ledgers.',
                        style: TextStyle(color: t.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 24),
                      AuthLabeledField(
                        fieldKey: const ValueKey('signup-name-field'),
                        label: 'Full name',
                        controller: _nameCtrl,
                        focusNode: _nameFocus,
                        hint: 'e.g. Aarav Sharma',
                        errorText: _fieldError,
                        autofocus: true,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.name],
                        onChanged: (_) {
                          if (_fieldError != null) _validateName();
                        },
                        onSubmitted: (_) => _nextStep(),
                      ),
                    ] else if (_step == 2) ...[
                      Text(
                        'Create a password',
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Minimum 8 characters with letters, numbers, and symbols.',
                        style: TextStyle(color: t.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 24),
                      AuthLabeledField(
                        fieldKey: const ValueKey('signup-password-field'),
                        label: 'Password',
                        controller: _pwdCtrl,
                        focusNode: _pwdFocus,
                        hint: 'Create a strong password',
                        errorText: _fieldError,
                        autofocus: true,
                        obscureText: !_showPwd,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.newPassword],
                        onChanged: (_) => setState(() => _fieldError = null),
                        onSubmitted: (_) => _nextStep(),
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
                      const SizedBox(height: 16),
                      _PasswordStrengthMeter(strength: strength, tokens: t),
                    ] else ...[
                      Text(
                        'Choose a profile icon',
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Upload a photo, pick a preset avatar, or skip for now.',
                        style: TextStyle(color: t.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _pickUploadAvatar,
                          icon: const Icon(Icons.upload_rounded, size: 18),
                          label: Text(_uploadedAvatarPath != null
                              ? 'Photo selected (tap to change)'
                              : 'Upload photo'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: t.inputFill,
                            foregroundColor: t.textPrimary,
                            side: BorderSide(color: t.inputBorder),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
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
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() {
                              _selectedPreset = i;
                              _uploadedAvatarPath = null;
                            }),
                            child: Container(
                              decoration: BoxDecoration(
                                color: t.card,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected ? t.positive : t.inputBorder,
                                  width: selected ? 1.8 : 1,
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
                    if (_formError != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _formError!,
                        style: TextStyle(color: errorColor, fontSize: 12.5),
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
                  AuthPrimaryButton(
                    key: const ValueKey('signup-continue-step-btn'),
                    label: _step < 3 ? 'Continue' : 'Finish',
                    loading: _busy,
                    onPressed: _nextStep,
                  ),
                  if (_step == 3) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed:
                          _busy ? null : () => _completeSignup(skipAvatar: true),
                      child: Text(
                        'Skip for now',
                        style: TextStyle(color: t.textSecondary),
                      ),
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
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.inputBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Password strength',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
                ),
              ),
              const SizedBox(width: 8),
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
              minHeight: 5,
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
