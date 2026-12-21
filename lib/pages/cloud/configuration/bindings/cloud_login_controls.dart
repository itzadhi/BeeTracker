import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;
import '../../../../providers.dart';
import 'package:flutter_cloud_sync/flutter_cloud_sync.dart' hide SyncStatus;
import '../../../../styles/tokens.dart';
import '../../../../services/system/logger_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../utils/website_urls.dart';
import '../../../settings/help_center_page.dart';
import '../../../shared/scaffold/widgets/page_scaffold.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:beecount_business_ui/cloud_configuration.dart';

class CloudLoginControls extends ConsumerStatefulWidget {
  const CloudLoginControls({super.key});

  @override
  ConsumerState<CloudLoginControls> createState() => _CloudLoginControlsState();
}

class _CloudLoginControlsState extends ConsumerState<CloudLoginControls> {
  final emailCtrl = TextEditingController();
  final pwdCtrl = TextEditingController();
  String? errorText;
  bool busy = false;
  bool _showPwd = false;
  bool _rememberAccount = false;
  bool _isSignUp = false;

  @override
  void initState() {
    super.initState();
    // 延迟加载凭证，确保 provider 已初始化
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSavedCredentials();
    });
  }

  Future<void> _loadSavedCredentials() async {
    try {
      final cloudConfig = await ref.read(activeCloudConfigProvider.future);
      String? savedEmail;
      String? savedPassword;
      if (cloudConfig.type == CloudBackendType.supabase) {
        savedEmail = cloudConfig.supabaseEmail;
        savedPassword = cloudConfig.supabasePassword;
      } else if (cloudConfig.type == CloudBackendType.beecountCloud) {
        // BeeCount Cloud：跟 Supabase 一样，勾选"记住账号"时同时存邮箱+密码，
        // 作为 token 失效时的兜底登录途径（见 beecountCloudProviderInstance
        // 里的 fallback signInWithEmail）。
        savedEmail = cloudConfig.beecountCloudEmail;
        savedPassword = cloudConfig.beecountCloudPassword;
      } else {
        return;
      }

      if (savedEmail != null && savedEmail.isNotEmpty && mounted) {
        setState(() {
          emailCtrl.text = savedEmail!;
          if (savedPassword != null && savedPassword.isNotEmpty) {
            pwdCtrl.text = savedPassword;
            _rememberAccount = true;
          }
        });
      }
    } catch (e) {
      logger.warning('auth', '加载保存的账号密码失败: $e');
    }
  }

  Future<void> _saveCredentials(String email, String password) async {
    try {
      final cloudConfig = await ref.read(activeCloudConfigProvider.future);

      // Security: never persist plaintext passwords in SharedPreferences.
      // Session restoration uses Supabase's encrypted/token-based session.
      if (cloudConfig.type == CloudBackendType.supabase) {
        final updatedConfig = CloudServiceConfig(
          type: cloudConfig.type,
          name: cloudConfig.name,
          supabaseUrl: cloudConfig.supabaseUrl,
          supabaseAnonKey: cloudConfig.supabaseAnonKey,
          supabaseBucket:
              cloudConfig.supabaseBucket ?? 'beetracker-backups',
          supabaseEmail: _rememberAccount ? email : null,
          supabasePassword: null,
        );
        await ref
            .read(activeCloudRuntimeProvider.notifier)
            .saveOnly(updatedConfig);
        return;
      }

      if (cloudConfig.type == CloudBackendType.beecountCloud) {
        final updatedConfig = CloudServiceConfig(
          type: cloudConfig.type,
          name: cloudConfig.name,
          beecountCloudBaseUrl: cloudConfig.beecountCloudBaseUrl,
          beecountCloudApiPrefix: cloudConfig.beecountCloudApiPrefix,
          beecountCloudEmail: _rememberAccount ? email : null,
          beecountCloudPassword: null,
        );
        await ref
            .read(activeCloudRuntimeProvider.notifier)
            .saveOnly(updatedConfig);
      }
    } catch (e, st) {
      logger.error('auth', '保存账号密码失败', e, st);
    }
  }

  @override
  void dispose() {
    emailCtrl.dispose();
    pwdCtrl.dispose();
    super.dispose();
  }

  bool isValidEmail(String s) {
    final t = s.trim();
    final emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    return emailRe.hasMatch(t);
  }

  String? _supabaseCode(Object e) {
    try {
      if (e is s.AuthApiException) return e.code;
      if (e is s.AuthException) return null;
    } catch (_) {}
    final txt = e.toString().toLowerCase();
    final m = RegExp(r'code:\s*([a-z0-9_\-]+)').firstMatch(txt);
    return m?.group(1);
  }

  String friendlyAuthError(Object e) {
    final code = _supabaseCode(e);
    if (code != null) {
      switch (code) {
        case 'invalid_credentials':
          return AppLocalizations.of(context).authErrorInvalidCredentials;
        case 'email_address_not_confirmed':
        case 'email_not_confirmed':
          return AppLocalizations.of(context).authErrorEmailNotConfirmed;
        case 'over_email_send_rate_limit':
          return AppLocalizations.of(context).authErrorRateLimit;
      }
    }
    final msg = e.toString().toLowerCase();
    if (msg.contains('email') &&
        msg.contains('not') &&
        msg.contains('confirmed')) {
      return AppLocalizations.of(context).authErrorEmailNotConfirmed;
    }
    if (msg.contains('invalid') &&
        (msg.contains('login') ||
            msg.contains('credential') ||
            msg.contains('password'))) {
      return AppLocalizations.of(context).authErrorInvalidCredentials;
    }
    if (msg.contains('rate') && msg.contains('limit')) {
      return AppLocalizations.of(context).authErrorRateLimit;
    }
    if (msg.contains('network') || msg.contains('timeout')) {
      return AppLocalizations.of(context).authErrorNetworkIssue;
    }
    return AppLocalizations.of(context).authErrorLoginFailed;
  }

  /// 按当前云后端选注册指引文档的 topic:Supabase / BeeCount Cloud 各跳自己的
  /// 配置文档,其它(含加载中)兜底到云同步概览。

  static String _hex(Color c) => [c.r, c.g, c.b]
      .map((v) => ((v * 255).round() & 0xff).toRadixString(16).padLeft(2, '0'))
      .join();

  /// 打开「注册指引」:按当前云后端拼 embed 文档 URL,复用帮助中心内嵌 WebView
  /// 打开(隐藏外链、跟随暗黑与主题色、域名白名单、离线兜底)。
  void _openRegisterGuide() {
    final type = ref.read(activeCloudConfigProvider).value?.type;
    final url = WebsiteUrls.docsCloudSyncEmbed(
      cloudLoginRegisterDocTopic(type),
      Localizations.localeOf(context),
      dark: BeeTokens.isDark(context),
      primaryHex: _hex(ref.read(primaryColorProvider)),
    );
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => HelpCenterPage(initialUrl: url)),
    );
  }

  // 恢复流程改为登录后回到“我的”页由其触发，不再在登录页内执行

  Future<void> _submitAuth() async {
    final email = emailCtrl.text.trim();
    final pwd = pwdCtrl.text;
    if (!isValidEmail(email)) {
      setState(() => errorText = AppLocalizations.of(context).authInvalidEmail);
      return;
    }
    if (_isSignUp && pwd.length < 8) {
      setState(() => errorText = 'Password must be at least 8 characters.');
      return;
    }
    setState(() {
      busy = true;
      errorText = null;
    });
    try {
      final auth = await ref.read(authServiceProvider.future);
      if (_isSignUp) {
        await auth.signUpWithEmail(email: email, password: pwd);
        if (!mounted) return;
        showBeeToast(
          context,
          'Account created! Check your email to verify if required.',
          tone: BeeTone.success,
        );
      } else {
        await auth.signInWithEmail(email: email, password: pwd);
      }
      if (!context.mounted) return;

      await _saveCredentials(email, pwd);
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
      final msg = friendlyAuthError(e);
      logger.error('auth', 'Auth failed for $email: $msg', e, st);
      setState(() => errorText = msg);
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> _resetPassword() async {
    final email = emailCtrl.text.trim();
    if (!isValidEmail(email)) {
      setState(() => errorText = AppLocalizations.of(context).authInvalidEmail);
      return;
    }
    setState(() {
      busy = true;
      errorText = null;
    });
    try {
      final auth = await ref.read(authServiceProvider.future);
      await auth.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      showBeeToast(
        context,
        'Password reset email sent to $email',
        tone: BeeTone.success,
      );
    } catch (e, st) {
      if (!mounted) return;
      logger.error('auth', 'Password reset failed', e, st);
      setState(() => errorText = friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final config = ref.watch(activeCloudConfigProvider);
    final isSupabase =
        config.hasValue && config.value!.type == CloudBackendType.supabase;
    return V4PageScaffold(
        body: Column(children: [
      BeePageHeader(
        title: _isSignUp ? 'Sign Up' : l.authLogin,
        leading: Navigator.of(context).canPop() ? const BackButton() : null,
      ),
      Expanded(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(17),
              child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: config.hasValue &&
                            config.value!.type == CloudBackendType.webdav
                        ? BeeCloudConfiguredNotice(
                            title: l.webdavConfiguredTitle,
                            message: l.webdavConfiguredMessage,
                            backLabel: l.commonBack,
                            onBack: () => Navigator.of(context).pop())
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (isSupabase) ...[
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
                                  onSelectionChanged: busy
                                      ? null
                                      : (s) => setState(() {
                                            _isSignUp = s.first;
                                            errorText = null;
                                          }),
                                ),
                                const SizedBox(height: 16),
                              ],
                              BeeCloudLoginForm(
                                  emailController: emailCtrl,
                                  passwordController: pwdCtrl,
                                  emailLabel: l.authEmail,
                                  passwordLabel: l.authPassword,
                                  loginLabel:
                                      _isSignUp ? 'Create Account' : l.authLogin,
                                  rememberLabel: l.authRememberAccount,
                                  rememberHint: l.authRememberAccountHint,
                                  guideLabel: isSupabase
                                      ? 'Forgot password?'
                                      : '${l.authNoAccountYet}${l.authViewRegisterGuide}',
                                  rememberAccount: _rememberAccount,
                                  showPassword: _showPwd,
                                  busy: busy,
                                  error: errorText,
                                  onRemember: (value) =>
                                      setState(() => _rememberAccount = value),
                                  onTogglePassword: () =>
                                      setState(() => _showPwd = !_showPwd),
                                  onLogin: _submitAuth,
                                  onGuide: isSupabase
                                      ? _resetPassword
                                      : _openRegisterGuide),
                            ],
                          ),
                  )))),
    ]));
  }
}

String cloudLoginRegisterDocTopic(CloudBackendType? type) {
  switch (type) {
    case CloudBackendType.supabase:
      return 'supabase';
    case CloudBackendType.beecountCloud:
      return 'beecount-cloud';
    default:
      return 'overview';
  }
}
