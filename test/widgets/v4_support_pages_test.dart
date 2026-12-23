import 'dart:async';
import 'package:beetracker/data/db.dart';
import 'package:beetracker/data/repositories/local/local_repository.dart';
import 'package:beetracker/l10n/app_localizations.dart';
import 'package:beetracker/l10n/app_localizations_en.dart';
import 'package:beetracker/pages/settings/privacy_policy_page.dart';
import 'package:beetracker/pages/settings/shortcuts_guide_page.dart';
import 'package:beetracker/pages/settings/support/bindings/feedback_link.dart';
import 'package:beetracker/pages/settings/support/bindings/support_platform.dart';
import 'package:beetracker/providers.dart';
import 'package:beetracker/services/update/update_dialogs.dart';
import 'package:beetracker/services/platform/app_link_service.dart';
import 'package:beetracker/pages/settings/support/bindings/product_promo_actions.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart'
    as web;

class _Platform extends SupportPlatform {
  bool ios = false, google = false;
  Completer<String>? versionGate;
  Completer<Uri>? feedbackGate;
  final feedbackRequests = <(FeedbackKind, Locale)>[];
  final opened = <Uri>[];
  final copied = <String>[];
  final products = <ProductPromo>[];
  int updates = 0, shortcuts = 0;
  bool downloaded = false;
  @override
  bool get isIOS => ios;
  @override
  bool get isGooglePlay => google;
  @override
  Future<String> version() async =>
      versionGate == null ? 'dev-9.0.0 (QA)' : await versionGate!.future;
  @override
  Future<Uri> feedbackUri(FeedbackKind kind, Locale locale) {
    feedbackRequests.add((kind, locale));
    return feedbackGate?.future ??
        githubFeedbackUri(
          kind: kind,
          locale: locale,
          ciVersion: '4.0.1',
          readPackage: () async => PackageInfo(
              appName: 'QA',
              packageName: 'qa.app',
              version: '0.0.1',
              buildNumber: '412'),
          readDevice: () async => (osVersion: 'Android 15', model: 'QA model'),
        );
  }

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }

  @override
  Future<void> copy(String value) async {
    copied.add(value);
  }

  @override
  Future<void> openShortcuts() async {
    shortcuts++;
  }

  @override
  Future<void> product(
      BuildContext context, ProductPromo info, ProductPromoTexts texts) async {
    products.add(info);
    await showBeeDialog(context,
        title: info.title, child: Text(info.introBody));
  }

  @override
  Future<void> checkUpdate(BuildContext context,
      {required void Function(bool) setLoading,
      required void Function(double, String) setProgress,
      VoidCallback? onConfigureGitHubToken}) async {
    updates++;
    setLoading(true);
    setProgress(0, 'QA checking');
    await Future<void>.value();
    if (!context.mounted) return;
    setLoading(false);
    setProgress(0, '');
    downloaded = await UpdateDialogs.showDownloadConfirmDialog(
        context, '9.0.1', 'QA changes');
    setLoading(false);
    setProgress(0, '');
  }
}

class _Delegate extends web.PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();
  web.ProgressCallback? progress;
  web.PageEventCallback? started, finished;
  web.WebResourceErrorCallback? error;
  web.UrlChangeCallback? urlChanged;
  web.NavigationRequestCallback? request;
  @override
  Future<void> setOnProgress(web.ProgressCallback c) async {
    progress = c;
  }

  @override
  Future<void> setOnPageStarted(web.PageEventCallback c) async {
    started = c;
  }

  @override
  Future<void> setOnPageFinished(web.PageEventCallback c) async {
    finished = c;
  }

  @override
  Future<void> setOnWebResourceError(web.WebResourceErrorCallback c) async {
    error = c;
  }

  @override
  Future<void> setOnUrlChange(web.UrlChangeCallback c) async {
    urlChanged = c;
  }

  @override
  Future<void> setOnNavigationRequest(web.NavigationRequestCallback c) async {
    request = c;
  }
}

class _WebController extends web.PlatformWebViewController {
  _WebController(super.params) : super.implementation();
  Uri? loaded;
  String? current;
  bool history = false;
  int backs = 0, reloads = 0;
  web.JavaScriptMode? js;
  _Delegate? delegate;
  @override
  Future<void> setJavaScriptMode(web.JavaScriptMode mode) async {
    js = mode;
  }

  @override
  Future<void> setBackgroundColor(Color color) async {}
  @override
  Future<void> setPlatformNavigationDelegate(
      web.PlatformNavigationDelegate value) async {
    delegate = value as _Delegate;
  }

  @override
  Future<void> loadRequest(web.LoadRequestParams params) async {
    loaded = params.uri;
    current = loaded.toString();
  }

  @override
  Future<String?> currentUrl() async => current;
  @override
  Future<bool> canGoBack() async => history;
  @override
  Future<void> goBack() async {
    backs++;
    history = false;
  }

  @override
  Future<void> reload() async {
    reloads++;
  }
}

class _WebWidget extends web.PlatformWebViewWidget {
  _WebWidget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) =>
      const Center(child: Text('QA original document surface'));
}

class _Web extends web.WebViewPlatform {
  _WebController? controller;
  @override
  web.PlatformWebViewController createPlatformWebViewController(
          web.PlatformWebViewControllerCreationParams params) =>
      controller = _WebController(params);
  @override
  web.PlatformNavigationDelegate createPlatformNavigationDelegate(
          web.PlatformNavigationDelegateCreationParams params) =>
      _Delegate(params);
  @override
  web.PlatformWebViewWidget createPlatformWebViewWidget(
          web.PlatformWebViewWidgetCreationParams params) =>
      _WebWidget(params);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final l = AppLocalizationsEn();
  late BeeDatabase db;
  late LocalRepository repo;
  late _Platform platform;
  late _Web browser;
  late GlobalKey<NavigatorState> navigator;
  final launched = <String>[];
  setUp(() async {
    SharedPreferences.setMockInitialValues({'auto_sync': false});
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    repo = LocalRepository(db);
    platform = _Platform();
    browser = _Web();
    web.WebViewPlatform.instance = browser;
    navigator = GlobalKey<NavigatorState>();
    launched.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            (call) async {
      final arguments = call.arguments as Map;
      launched.add(arguments['url'] as String);
      return true;
    });
  });
  tearDown(() async {
    await db.close();
  });
  Future<void> host(WidgetTester t, Widget child,
      {double scale = 1,
      Brightness brightness = Brightness.light,
      Locale locale = const Locale('en')}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          repositoryProvider.overrideWithValue(repo),
          supportPlatformProvider.overrideWithValue(platform),
        ],
        child: MaterialApp(
            navigatorKey: navigator,
            theme: beeTheme(brightness: brightness),
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (context, body) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: body!),
            home: child)));
    await t.pump();
  }

  void check(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (t) async {
      try {
        await body(t);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
      }
    });
  }

  Future<void> tap(WidgetTester t, Key key, {bool settle = true}) async {
    final finder = find.byKey(key);
    await t.ensureVisible(finder);
    await t.tap(finder);
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  check('six shortcut rows copy original builders, never launch records',
      (t) async {
    platform.ios = true;
    await host(t, const ShortcutsGuidePage());
    await t.pumpAndSettle();
    final urls = [
      AppLinkBuilder.voice(),
      AppLinkBuilder.image(),
      AppLinkBuilder.camera(),
      AppLinkBuilder.newExpense(),
      AppLinkBuilder.newIncome(),
      AppLinkBuilder.newTransfer()
    ];
    for (final url in urls) {
      await tap(t, ValueKey('support-shortcut-$url'));
    }
    expect(platform.copied, urls);
    expect(platform.opened, isEmpty);
    expect(find.byType(SelectableText), findsOneWidget);
    expect(
        find.text('beetracker://add?amount=100&type=expense&category=餐饮&note=午餐'),
        findsOneWidget);
    await tap(t, const ValueKey('support-open-shortcuts'));
    expect(platform.shortcuts, 1);
  });
  check('Android shortcut steps and seven original auto-add parameters remain',
      (t) async {
    await host(t, const ShortcutsGuidePage());
    await t.pumpAndSettle();
    expect(find.text(l.androidShortcutStep4), findsOneWidget);
    expect(find.byKey(const ValueKey('support-open-shortcuts')), findsNothing);
    for (final name in [
      'amount',
      'type',
      'category',
      'note',
      'account',
      'tags',
      'date'
    ]) {
      expect(find.text(name), findsOneWidget);
    }
  });
  check(
      'privacy keeps source URL, progress, main-frame failure, retry and browser fallback',
      (t) async {
    await host(t, const PrivacyPolicyPage());
    await t.pump();
    final webview = browser.controller!;
    const expected = 'https://count.beejz.com/en/privacy';
    expect(webview.loaded.toString(),
        startsWith('$expected?embed=1&theme=light&primary='));
    expect(webview.js, web.JavaScriptMode.unrestricted);
    webview.delegate!.progress!(50);
    await t.pump();
    expect(
        t
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        .5);
    webview.delegate!.error!(web.WebResourceError(
        errorCode: 404, description: 'QA image failed', isForMainFrame: false));
    await t.pump();
    expect(find.text(l.helpCenterLoadFailed), findsNothing);
    webview.delegate!.error!(web.WebResourceError(
        errorCode: -1, description: 'QA main failed', isForMainFrame: true));
    await t.pump();
    expect(find.text(l.helpCenterLoadFailed), findsOneWidget);
    await tap(t, const ValueKey('support-document-browser'));
    expect(launched.last, expected);
    await tap(t, const ValueKey('support-document-retry'));
    expect(webview.reloads, 1);
    expect(find.text(l.helpCenterLoadFailed), findsNothing);
    expect(
        await webview.delegate!.request!(const web.NavigationRequest(
            url: 'https://count.beejz.com/en/docs/test', isMainFrame: true)),
        web.NavigationDecision.navigate);
    expect(
        await webview.delegate!.request!(const web.NavigationRequest(
            url: 'https://example.org/qa', isMainFrame: true)),
        web.NavigationDecision.prevent);
    expect(launched.last, 'https://example.org/qa');
  });
  check('iOS privacy direct pop remains enabled', (t) async {
    platform.ios = true;
    await host(t, const PrivacyPolicyPage());
    await t.pump();
    browser.controller!.delegate!.urlChanged!(
        web.UrlChange(url: 'https://count.beejz.com/en/privacy/next'));
    await t.pump();
    expect(
        t.widget<PopScope>(find.byWidgetPredicate((w) => w is PopScope)).canPop,
        isTrue);
  });
  check('Android document back consumes actual web history before route pop',
      (t) async {
    await host(t, const Scaffold(body: Text('QA root')));
    navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyPage()));
    await t.pumpAndSettle();
    browser.controller!.history = true;
    await t.pageBack();
    await t.pumpAndSettle();
    expect(browser.controller!.backs, 1);
    expect(find.byType(PrivacyPolicyPage), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.byType(PrivacyPolicyPage), findsNothing);
  });
  for (final locale in [const Locale('zh'), const Locale('en')]) {
    for (final name in ['shortcuts', 'document-error']) {
      check('${locale.languageCode} $name 320 140% dark fits', (t) async {
        t.view.physicalSize = const Size(320, 568);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final page = switch (name) {
          'shortcuts' => const ShortcutsGuidePage(),
          _ => const PrivacyPolicyPage()
        };
        await host(t, page,
            scale: 1.4, brightness: Brightness.dark, locale: locale);
        await t.pumpAndSettle();
        if (name == 'document-error') {
          browser.controller!.delegate!.error!(web.WebResourceError(
              errorCode: -1, description: 'QA failure', isForMainFrame: true));
          await t.pumpAndSettle();
        }
        expect(t.takeException(), isNull);
      });
    }
  }
}
