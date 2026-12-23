import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/utils/inr_format.dart';
import '../../transactions/presentation/finance_providers.dart';
import 'auth_controller.dart';

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key, this.initialEmail});

  final String? initialEmail;

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  static const String _kDraftStep = 'onb_draft_step';
  static const String _kDraftName = 'onb_draft_name';
  static const String _kDraftEmail = 'onb_draft_email';
  static const String _kDraftAccount = 'onb_draft_account';
  static const String _kDraftBalance = 'onb_draft_balance';
  static const Set<String> _commonPasswords = {
    '12345678',
    'password',
    'qwerty123',
    '11111111',
    'abcdefgh',
    'password1',
  };

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _accountCtrl = TextEditingController(text: 'Cash');
  final _balanceCtrl = TextEditingController(text: '0');

  int _step =
      0; // 0: Name, 1: Email, 2: Password, 3: Avatar, 4: First-time setup
  bool _obscure = true;
  bool _submitting = false;
  String? _selectedAvatar;
  String? _errorText;

  bool get _isAlreadySignedIn =>
      ref.read(authControllerProvider).isAuthenticated;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    final profile = ref.read(authControllerProvider).profile;
    _nameCtrl.text = (profile?.displayName.isNotEmpty ?? false)
        ? profile!.displayName
        : (prefs.getString(_kDraftName) ?? '');
    _emailCtrl.text = widget.initialEmail?.trim().isNotEmpty == true
        ? widget.initialEmail!.trim()
        : (prefs.getString(_kDraftEmail) ?? '');
    _accountCtrl.text = prefs.getString(_kDraftAccount) ?? 'Cash';
    _balanceCtrl.text = prefs.getString(_kDraftBalance) ?? '0';

    if (_isAlreadySignedIn) {
      // Google or existing session: skip already-collected steps.
      _step = (_nameCtrl.text.trim().isEmpty) ? 0 : 3;
    } else {
      _step = (prefs.getInt(_kDraftStep) ?? 0).clamp(0, 4);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _accountCtrl.dispose();
    _balanceCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveDraft() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(_kDraftStep, _step);
    await prefs.setString(_kDraftName, _nameCtrl.text);
    await prefs.setString(_kDraftEmail, _emailCtrl.text);
    await prefs.setString(_kDraftAccount, _accountCtrl.text);
    await prefs.setString(_kDraftBalance, _balanceCtrl.text);
  }

  Future<void> _clearDraft() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.remove(_kDraftStep);
    await prefs.remove(_kDraftName);
    await prefs.remove(_kDraftEmail);
    await prefs.remove(_kDraftAccount);
    await prefs.remove(_kDraftBalance);
  }

  (String label, double progress, bool strongEnough, String tip)
  _passwordStrength(String pwd) {
    if (pwd.length < 8) {
      return ('Weak', 0.2, false, 'Minimum 8 characters required.');
    }
    if (_commonPasswords.contains(pwd.toLowerCase())) {
      return ('Weak', 0.2, false, 'Choose a less common password.');
    }
    var score = 1;
    if (RegExp(r'[A-Z]').hasMatch(pwd)) score++;
    if (RegExp(r'[0-9]').hasMatch(pwd)) score++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(pwd)) score++;
    if (score <= 2) {
      return ('Medium', 0.65, true, 'Tip: add a number or symbol.');
    }
    return ('Strong', 1.0, true, 'Strong password.');
  }

  Future<void> _pickAvatarImage() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      imageQuality: 85,
    );
    if (picked != null && mounted) {
      setState(() => _selectedAvatar = picked.path);
    }
  }

  Future<void> _next() async {
    setState(() => _errorText = null);
    if (_step == 0) {
      if (_nameCtrl.text.trim().isEmpty) {
        setState(() => _errorText = 'Please enter your name.');
        return;
      }
      setState(
        () => _step = _isAlreadySignedIn
            ? 3
            : (_emailCtrl.text.contains('@') ? 2 : 1),
      );
      await _saveDraft();
      return;
    }

    if (_step == 1) {
      final email = _emailCtrl.text.trim();
      if (!email.contains('@') || !email.contains('.')) {
        setState(() => _errorText = 'Enter a valid email address.');
        return;
      }
      setState(() => _step = 2);
      await _saveDraft();
      return;
    }

    if (_step == 2) {
      final (_, _, ok, tip) = _passwordStrength(_passwordCtrl.text);
      if (!ok) {
        setState(() => _errorText = tip);
        return;
      }
      setState(() => _step = 3);
      await _saveDraft();
      return;
    }

    if (_step == 3) {
      setState(() => _step = 4);
      await _saveDraft();
      return;
    }

    await _finish();
  }

  Future<void> _finish() async {
    if (_submitting) return;
    final accountName = _accountCtrl.text.trim();
    if (accountName.isEmpty) {
      setState(() => _errorText = 'Enter a name for your first account.');
      return;
    }
    final opening = double.tryParse(_balanceCtrl.text.trim()) ?? 0.0;
    if (opening < 0) {
      setState(() => _errorText = 'Opening balance cannot be negative.');
      return;
    }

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
        await ctrl.signUpWithEmail(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
          displayName: _nameCtrl.text.trim(),
          avatarUrl: _selectedAvatar,
        );
      }

      final userId = ref.read(authControllerProvider).userId;
      if (userId != null) {
        final repo = ref.read(financeRepositoryProvider);
        var ledgers = await repo.fetchLedgers(userId);
        if (ledgers.isEmpty) {
          await repo.createLedger(userId: userId, name: 'Personal');
          ledgers = await repo.fetchLedgers(userId);
        }
        if (ledgers.isNotEmpty) {
          await repo.createAccount(
            userId: userId,
            ledgerId: ledgers.first.id,
            name: accountName,
            type: 'cash',
            openingBalance: opening,
          );
        }
        ref.invalidate(ledgersProvider);
        ref.invalidate(homeSummaryProvider);
      }

      await _clearDraft();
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
      if (_isAlreadySignedIn && _step == 3) {
        _step = 0;
      } else if (_step == 2 && _emailCtrl.text.contains('@')) {
        _step = 0;
      } else {
        _step = _step - 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final (strengthLabel, strengthVal, _, strengthTip) = _passwordStrength(
      _passwordCtrl.text,
    );
    final openingVal = double.tryParse(_balanceCtrl.text.trim()) ?? 0.0;
    final progressValue = ((_step + 1) / 5).clamp(0.2, 1.0);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.authPadding,
            vertical: 20,
          ),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: _back,
                      style: IconButton.styleFrom(
                        backgroundColor: colors.raised,
                        fixedSize: const Size(48, 48),
                      ),
                      icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progressValue,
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
                    autofillHints: const [AutofillHints.name],
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) => _next(),
                    style: TextStyle(color: colors.textPrimary),
                    decoration: const InputDecoration(hintText: 'Full name'),
                  ),
                ] else if (_step == 1) ...[
                  Text(
                    'What is your email?',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) => _next(),
                    style: TextStyle(color: colors.textPrimary),
                    decoration: const InputDecoration(
                      hintText: 'you@example.com',
                    ),
                  ),
                ] else if (_step == 2) ...[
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
                    autofillHints: const [AutofillHints.newPassword],
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _next(),
                    style: TextStyle(color: colors.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Minimum 8 characters',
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
                ] else if (_step == 3) ...[
                  Text(
                    'Choose a profile icon',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _AvatarPresetOption(
                        icon: Icons.account_balance_wallet_outlined,
                        selected: _selectedAvatar == 'preset:wallet',
                        onTap: () =>
                            setState(() => _selectedAvatar = 'preset:wallet'),
                      ),
                      _AvatarPresetOption(
                        icon: Icons.savings_outlined,
                        selected: _selectedAvatar == 'preset:savings',
                        onTap: () =>
                            setState(() => _selectedAvatar = 'preset:savings'),
                      ),
                      _AvatarPresetOption(
                        icon: Icons.bolt_outlined,
                        selected: _selectedAvatar == 'preset:bolt',
                        onTap: () =>
                            setState(() => _selectedAvatar = 'preset:bolt'),
                      ),
                      _AvatarPresetOption(
                        icon: Icons.photo_library_outlined,
                        selected:
                            _selectedAvatar != null &&
                            !_selectedAvatar!.startsWith('preset:'),
                        onTap: _pickAvatarImage,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _next,
                    child: Text(
                      'Skip for now',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  ),
                ] else ...[
                  Text(
                    'Set up your first account',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Currency is set to Indian Rupee (INR ₹).',
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _accountCtrl,
                    textInputAction: TextInputAction.next,
                    style: TextStyle(color: colors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: 'Account name',
                      hintText: 'Cash or Bank',
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _balanceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: colors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: 'Opening balance (optional)',
                      prefixText: '₹ ',
                      hintText: '0.00',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Starting balance: ${InrFormat.format(openingVal, forceDecimals: true)}',
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  ),
                ],
                if (_errorText != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _errorText!,
                    style: TextStyle(color: colors.danger, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 28),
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
                            _step == 4 ? 'Finish Setup' : 'Continue',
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
      ),
    );
  }
}

class _AvatarPresetOption extends StatelessWidget {
  const _AvatarPresetOption({
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(32),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: colors.card,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? colors.accentGreen : colors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Icon(
          icon,
          color: selected ? colors.accentGreen : colors.textPrimary,
          size: 26,
        ),
      ),
    );
  }
}
