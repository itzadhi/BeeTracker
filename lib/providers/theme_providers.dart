import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:beecount_ui/beecount_ui.dart' show BeePageMaterial;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show Supabase, SupabaseClient, UserAttributes;
import '../models/note_history.dart';
import '../services/system/logger_service.dart';
import '../styles/header_skins.dart';
import '../skins/premium_skins.dart';
import '../theme.dart';
import '../providers.dart';
import 'recording_category_sort_provider.dart';

ThemeMode parseThemeMode(String? raw) {
  switch (raw) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    case 'system':
    default:
      return ThemeMode.system;
  }
}

String serializeThemeMode(ThemeMode mode) {
  switch (mode) {
    case ThemeMode.light:
      return 'light';
    case ThemeMode.dark:
      return 'dark';
    case ThemeMode.system:
      return 'system';
  }
}

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

/// Dedicated 4th appearance theme: warm dark orange bokeh background (`Bokeh`).
/// Kept separate from pure-black `Dark` and clean `Light`.
final bokehThemeProvider = StateProvider<bool>((ref) => false);

final themeModeInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('themeMode');
  if (saved != null) {
    final parsed = parseThemeMode(saved);
    if (ref.read(themeModeProvider) != parsed) {
      ref.read(themeModeProvider.notifier).state = parsed;
    }
  }
  final savedBokeh = prefs.getBool('bokehThemeEnabled') ?? false;
  if (ref.read(bokehThemeProvider) != savedBokeh) {
    ref.read(bokehThemeProvider.notifier).state = savedBokeh;
  }
  await restoreThemeModeFromAccount(ref);

  ref.listen<ThemeMode>(themeModeProvider, (prev, next) async {
    final value = serializeThemeMode(next);
    await prefs.setString('themeMode', value);
    if (isApplyingFromServer) return;
    await _syncThemeModeToAccount(ref, value);
  });

  ref.listen<bool>(bokehThemeProvider, (prev, next) async {
    await prefs.setBool('bokehThemeEnabled', next);
  });
});

SupabaseClient? _trySupabaseClient() {
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
}

Future<void> _syncThemeModeToAccount(Ref ref, String value) async {
  try {
    final client = _trySupabaseClient();
    final user = client?.auth.currentUser;
    if (client != null && user != null) {
      await client.auth.updateUser(
        UserAttributes(data: {'theme_mode': value}),
      );
      try {
        await client.from('profiles').upsert({
          'id': user.id,
          'theme_mode': value,
        });
      } catch (e, st) {
        logger.warning('theme_providers', 'profiles theme_mode upsert failed: $e', st);
      }
    }
  } catch (e) {
    logger.warning('theme_providers', 'Supabase theme_mode sync failed: $e');
  }
  _pushAppearanceToCloud(ref);
}

Future<void> restoreThemeModeFromAccount(Ref ref) async {
  try {
    final client = _trySupabaseClient();
    final user = client?.auth.currentUser;
    if (client == null || user == null) return;

    String? remoteMode;
    try {
      final row = await client
          .from('profiles')
          .select('theme_mode')
          .eq('id', user.id)
          .maybeSingle();
      remoteMode = row?['theme_mode'] as String?;
    } catch (_) {
      // Fallback to auth user metadata
    }
    remoteMode ??= user.userMetadata?['theme_mode'] as String?;
    if (remoteMode == null) return;

    final parsed = parseThemeMode(remoteMode);
    if (ref.read(themeModeProvider) != parsed) {
      runApplyingFromServer(() {
        ref.read(themeModeProvider.notifier).state = parsed;
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('themeMode', serializeThemeMode(parsed));
    }
  } catch (e) {
    logger.warning('theme_providers', 'restore theme_mode failed: $e');
  }
}

final primaryColorProvider =
    StateProvider<Color>((ref) => BeeTheme.accentPurple);

// Whether to hide amount display
final hideAmountsProvider = StateProvider<bool>((ref) => false);

// Font selection Provider - removed, using system default font only

// Theme color persistence initialization:
// - Load saved primary color on startup
// - Listen for primary color changes and write to local storage
final primaryColorInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getInt('primaryColor');
  if (saved != null && saved != 0xFFF8C91C) {
    ref.read(primaryColorProvider.notifier).state = Color(saved);
  } else {
    ref.read(primaryColorProvider.notifier).state = BeeTheme.accentPurple;
  }
  ref.listen<Color>(primaryColorProvider, (prev, next) async {
    // Synchronous capture —— there are awaits below; after await, the flag is already cleared by finally
    final fromServer = isApplyingFromServer;
    // The window must also be opened **synchronously**: the prefs write below requires await,
    // waiting until the push step is too late; during the empty window, the server's old color would be accepted downward.
    final endPush = fromServer ? null : beginThemePush();
    try {
      await _persistAndPushPrimary(ref, prefs, next, fromServer);
    } finally {
      endPush?.call();
    }
  });
});

/// Disk write + widget refresh + upstream push after primaryColor change.
/// Extracted solely so the listener layer can use try/finally to hold the push window.
Future<void> _persistAndPushPrimary(
    Ref ref, SharedPreferences prefs, Color next, bool fromServer) async {
  {
    final colorValue = (next.a * 255).toInt() << 24 |
        (next.r * 255).toInt() << 16 |
        (next.g * 255).toInt() << 8 |
        (next.b * 255).toInt();
    await prefs.setInt('primaryColor', colorValue);
    // Push theme color to the server, letting the web client automatically follow via WS profile_change.
    // Synchronization direction is unidirectional: mobile → server → web; web local color changes are not pushed back.
    //
    // This value itself cannot be pushed back when pushed down from the server — otherwise it alternates with an in-flight
    // push from the peer, causing infinite color bouncing (see [runApplyingFromServer]).
    if (fromServer) return;
    try {
      final cloudProvider =
          await ref.read(beecountCloudProviderInstance.future);
      if (cloudProvider == null) return;
      final hex = _colorToHex(next);
      await cloudProvider.updateMyProfileThemeColor(hex: hex);
      logger.info('theme_providers', 'primary color pushed to server: $hex');
    } catch (e) {
      logger.warning(
          'theme_providers', 'push primary color failed (non-blocking): $e');
    }
  }
}

// ==================== Echo Suppression for Downward Apply ====================
//
// Theme color / skin listeners always push new values to the server (see the push block above and
// `_pushAppearanceToCloud`). The problem is that **downward apply also writes to the same provider**,
// so "server pushes down → local write → listener pushes back to server" forms a loop.
//
// Looking at it once, nothing goes wrong (server receives the same value and stops broadcasting), but when both ends have an in-flight push, they
// arrive alternately and trigger each other, causing the theme color to **bounce infinitely** between two colors — this is the cause of
// "BeeCount Cloud primary color keeps flashing for One-Year Zodiac theme".
//
// Color-bound skins don't show this: their resolution is constantly equal to boundPrimary, and writing the same value naturally doesn't trigger a push.
// The One-Year Zodiac theme at the time was not color-bound (later bound to honey gold), so it went through the server value branch, exposing the loop
// — now 19 classic skins still follow the theme color, and this suppression layer remains their defense.
//
// Suppresses upstream only, **does not suppress local persistence and desktop widget refresh** — those two actions must be performed regardless of where the value comes from.
bool _applyingFromServer = false;

/// True during downward apply. The listener uses this to decide whether "this value should be pushed back to the server".
bool get isApplyingFromServer => _applyingFromServer;

/// Wraps a downward write, ensuring provider changes produced during it are not pushed back to the server.
/// Must be a **synchronous** closure: Riverpod's listener triggers synchronously, and the flag becomes invalid after await.
T runApplyingFromServer<T>(T Function() body) {
  final prev = _applyingFromServer;
  _applyingFromServer = true;
  try {
    return body();
  } finally {
    _applyingFromServer = prev;
  }
}

// ==================== Local Theme Color "Push In-Flight" Window ====================
//
// Echo suppression solved "infinite bouncing", but **one** flash remains:
//
//   User switches skin → local write new color → push emitted asynchronously (not yet arrived at server)
//   → during this period, a syncMyProfile pulls the **old color** on the server
//   → resolution accepts it, jumps to old color → push arrives, server broadcasts back → jumps back to new color
//
// The choice just made by the local user is more credible than the old value on the server that we haven't overwritten yet.
// Therefore, during the push in-flight period, downward theme_color is completely ignored.
//
// Uses a counter instead of bool: switching skins changes both headerSkin and primaryColor,
// and the two listeners each push once, so the window needs to be stacked.
int _themePushInFlight = 0;

/// Whether any local theme color push has yet to land.
bool get isThemePushInFlight => _themePushInFlight > 0;

/// Synchronously opens a window indicating "local appearance changes have not yet landed on the server", returning a window-close callback (idempotent).
///
/// **Must be called in the listener's synchronous section**, cannot wait until the actual request is sent — between those are
/// two awaits for prefs writing and desktop widget redraw (widget rendering takes several hundred milliseconds),
/// and during this time when the window is not open, downward updates will still accept the server's old color.
///
/// Observed symptom: Maple (bound to maple red) → One-Year Zodiac, theme color jumps three times: "yellow → red → yellow".
/// The first jump is correctly restoring the user's manually chosen color, the second jump is being overridden by the maple red on the server
/// that hasn't been overwritten yet during this blank window, and the third jump is the broadcast after the push lands.
void Function() beginThemePush() {
  _themePushInFlight++;
  var closed = false;
  return () {
    // Idempotent: repeated closes will underflow the counter, after which the server color would never be accepted again
    if (closed) return;
    closed = true;
    _themePushInFlight--;
  };
}

/// Flutter [Color] → `#RRGGBB`. Ignores alpha, server only stores 6-digit hex.
String _colorToHex(Color color) {
  final r = (color.r * 255).toInt() & 0xff;
  final g = (color.g * 255).toInt() & 0xff;
  final b = (color.b * 255).toInt() & 0xff;
  return '#${r.toRadixString(16).padLeft(2, '0')}'
          '${g.toRadixString(16).padLeft(2, '0')}'
          '${b.toRadixString(16).padLeft(2, '0')}'
      .toUpperCase();
}

// 隐私模式持久化初始化：
// - 启动时加载保存的隐私模式状态
// - 监听隐私模式变化并写入本地
final hideAmountsInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getBool('hideAmounts');
  if (saved != null) {
    ref.read(hideAmountsProvider.notifier).state = saved;
  }
  ref.listen<bool>(hideAmountsProvider, (prev, next) async {
    await prefs.setBool('hideAmounts', next);
  });
});

/// 资产页「净值走势 / 资产构成」视图选择，持久化记住用户偏好（跨会话）。
enum AssetTrendView { trend, composition }

final assetTrendViewProvider =
    StateNotifierProvider<AssetTrendViewNotifier, AssetTrendView>(
        (ref) => AssetTrendViewNotifier());

class AssetTrendViewNotifier extends StateNotifier<AssetTrendView> {
  static const _key = 'assetTrendView';
  AssetTrendViewNotifier() : super(AssetTrendView.trend) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_key) == 'composition') {
      state = AssetTrendView.composition;
    }
  }

  Future<void> select(AssetTrendView v) async {
    if (state == v) return;
    state = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, v == AssetTrendView.composition ? 'composition' : 'trend');
  }
}

// Font selection persistence initialization - removed, using system default font only

// Header decoration style Provider
// Optional values: 'icons' (tiled icons), 'particles' (particle stars), 'honeycomb' (honeycomb hexes)
final headerDecorationStyleProvider = StateProvider<String>((ref) => 'icons');

// Amount display format Provider (defaults to showing full amount)
// false = full amount (e.g. 123,456.78)
// true = concise display (e.g. 12.3w)
final compactAmountProvider = StateProvider<bool>((ref) => false);

// Amount display format persistence initialization
final compactAmountInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getBool('compactAmount');
  if (saved != null) {
    ref.read(compactAmountProvider.notifier).state = saved;
  }
  ref.listen<bool>(compactAmountProvider, (prev, next) async {
    await prefs.setBool('compactAmount', next);
    _pushAppearanceToCloud(ref);
  });
});

/// Whether dynamic skin plays animations. When turned off, skins stop at their respective "static frames" —
/// that frame is picked at the moment of most complete composition, so the static version looks good on its own.
///
/// The reason for existence is **power consumption**: dynamic skins are continuously redrawn, causing the device to heat up with prolonged use.
/// When turned off, not a single frame is drawn, equivalent to a static skin.
final skinAnimationEnabledProvider = StateProvider<bool>((ref) => true);

final skinAnimationInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getBool('skinAnimationEnabled');
  if (saved != null) {
    ref.read(skinAnimationEnabledProvider.notifier).state = saved;
  }
  ref.listen<bool>(skinAnimationEnabledProvider, (prev, next) async {
    final fromServer = isApplyingFromServer;
    final endPush = fromServer ? null : beginThemePush();
    try {
      await prefs.setBool('skinAnimationEnabled', next);
      if (fromServer) return;
      _pushAppearanceToCloud(ref);
    } finally {
      endPush?.call();
    }
  });
});

/// Local-only page-card material. It does not change the Cloud appearance schema.
final skinCardOpacityProvider =
    StateProvider<double>((ref) => BeePageMaterial.defaultOpacity);
final skinCardBlurProvider =
    StateProvider<double>((ref) => BeePageMaterial.defaultBlur);

final skinCardMaterialInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final alpha = prefs.get('skinCardOpacity');
  final sigma = prefs.get('skinCardBlur');
  ref.read(skinCardOpacityProvider.notifier).state =
      BeePageMaterial.normalizeOpacity(
          alpha is num ? alpha.toDouble() : BeePageMaterial.defaultOpacity);
  ref.read(skinCardBlurProvider.notifier).state = BeePageMaterial.normalizeBlur(
      sigma is num ? sigma.toDouble() : BeePageMaterial.defaultBlur);
  Timer? pending;
  void schedule() {
    pending?.cancel();
    pending = Timer(const Duration(milliseconds: 150), () {
      // Capture both values before awaiting platform I/O.
      final opacity =
          BeePageMaterial.normalizeOpacity(ref.read(skinCardOpacityProvider));
      final blur =
          BeePageMaterial.normalizeBlur(ref.read(skinCardBlurProvider));
      unawaited(prefs.setDouble('skinCardOpacity', opacity));
      unawaited(prefs.setDouble('skinCardBlur', blur));
    });
  }

  ref.listen<double>(skinCardOpacityProvider, (_, __) => schedule());
  ref.listen<double>(skinCardBlurProvider, (_, __) => schedule());
  ref.onDispose(() => pending?.cancel());
});

/// Flush on gesture completion/reset so closing the sheet immediately is safe.
Future<void> saveSkinCardMaterial(WidgetRef ref) async {
  final opacity =
      BeePageMaterial.normalizeOpacity(ref.read(skinCardOpacityProvider));
  final blur = BeePageMaterial.normalizeBlur(ref.read(skinCardBlurProvider));
  final prefs = await SharedPreferences.getInstance();
  await prefs.setDouble('skinCardOpacity', opacity);
  await prefs.setDouble('skinCardBlur', blur);
}

// Show transaction time Provider (defaults to not showing)
// false = show date only
// true = show date and time (hour:minute)
final showTransactionTimeProvider = StateProvider<bool>((ref) => false);

// Show transaction time persistence initialization
final showTransactionTimeInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getBool('showTransactionTime');
  if (saved != null) {
    ref.read(showTransactionTimeProvider.notifier).state = saved;
  }
  ref.listen<bool>(showTransactionTimeProvider, (prev, next) async {
    await prefs.setBool('showTransactionTime', next);
    _pushAppearanceToCloud(ref);
  });
});

// Note display mode Provider (defaults to category first)
// 'category' = category name primary, note in parentheses in small gray text (current style)
// 'note'     = note primary, show note if available, category name if not
final noteDisplayModeProvider = StateProvider<String>((ref) => 'category');

// Note display mode persistence initialization
final noteDisplayModeInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('noteDisplayMode');
  if (saved != null) {
    ref.read(noteDisplayModeProvider.notifier).state = saved;
  }
  ref.listen<String>(noteDisplayModeProvider, (prev, next) async {
    await prefs.setString('noteDisplayMode', next);
    _pushAppearanceToCloud(ref);
  });
});

/// Default query scope for historical notes, maintaining original full-ledger behavior.
final noteHistoryScopeProvider =
    StateProvider<NoteHistoryScope>((ref) => NoteHistoryScope.allCategories);

/// Default sorting rule for historical notes, maintaining original behavior sorted by usage count.
final noteHistorySortProvider =
    StateProvider<NoteHistorySort>((ref) => NoteHistorySort.frequency);

/// Default value for historical notes display count, maintaining original behavior of showing at most 20 items.
const noteHistoryDefaultLimit = 20;

/// Minimum allowed value for historical notes display count, avoiding empty list configurations.
const noteHistoryMinLimit = 1;

/// Maximum allowed value for historical notes display count, avoiding loading too many candidates at once.
const noteHistoryMaxLimit = 100;

/// Current display count for historical notes.
final noteHistoryLimitProvider =
    StateProvider<int>((ref) => noteHistoryDefaultLimit);

/// Initializes historical notes preferences, persisting and syncing appearance configuration upon user modification.
final noteHistoryPreferencesInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final savedScope = prefs.getString('noteHistoryScope');
  final savedSort = prefs.getString('noteHistorySort');
  final savedLimit = prefs.getInt('noteHistoryLimit');

  // Use default values if missing in older versions or configuration is abnormal, and write back canonical values to ensure subsequent export completeness.
  var scope = NoteHistoryScope.allCategories;
  if (savedScope != null) {
    try {
      scope = NoteHistoryScope.values.byName(savedScope);
    } on ArgumentError {
      scope = NoteHistoryScope.allCategories;
    }
  }
  ref.read(noteHistoryScopeProvider.notifier).state = scope;

  var sort = NoteHistorySort.frequency;
  if (savedSort != null) {
    try {
      sort = NoteHistorySort.values.byName(savedSort);
    } on ArgumentError {
      sort = NoteHistorySort.frequency;
    }
  }
  ref.read(noteHistorySortProvider.notifier).state = sort;

  var limit = noteHistoryDefaultLimit;
  if (savedLimit != null &&
      savedLimit >= noteHistoryMinLimit &&
      savedLimit <= noteHistoryMaxLimit) {
    limit = savedLimit;
  }
  ref.read(noteHistoryLimitProvider.notifier).state = limit;

  // ref.listen does not trigger callbacks for initial values; actively write to store on first startup for config export use.
  await prefs.setString('noteHistoryScope', scope.name);
  await prefs.setString('noteHistorySort', sort.name);
  await prefs.setInt('noteHistoryLimit', limit);

  ref.listen<NoteHistoryScope>(noteHistoryScopeProvider, (prev, next) async {
    // Write local preference after user selection changes, and sync under BeeCount Cloud mode.
    await prefs.setString('noteHistoryScope', next.name);
    _pushAppearanceToCloud(ref);
  });
  ref.listen<NoteHistorySort>(noteHistorySortProvider, (prev, next) async {
    // Write local preference after user selection changes, and sync under BeeCount Cloud mode.
    await prefs.setString('noteHistorySort', next.name);
    _pushAppearanceToCloud(ref);
  });
  ref.listen<int>(noteHistoryLimitProvider, (prev, next) async {
    // Write local preference after user modifies count, and sync under BeeCount Cloud mode.
    await prefs.setInt('noteHistoryLimit', next);
    _pushAppearanceToCloud(ref);
  });
});

// Header decoration style persistence initialization
final headerDecorationStyleInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('headerDecorationStyle');
  if (saved != null) {
    ref.read(headerDecorationStyleProvider.notifier).state = saved;
  }
  ref.listen<String>(headerDecorationStyleProvider, (prev, next) async {
    await prefs.setString('headerDecorationStyle', next);
    _pushAppearanceToCloud(ref);
  });
});

// Header skin: decoration layer id following theme color; 'none' = pure theme color. See lib/styles/header_skins.dart.
// Local persistence + merged into appearance package, synced across devices via BeeCount Cloud.
final headerSkinProvider = StateProvider<String>((ref) => 'none');

/// Release toggle: unified page skins are enabled. Emergency pause can be passed at build time via
/// `--dart-define=BEECOUNT_SKINS_ENABLED=false`, without needing to clear or migrate user preferences.
final headerSkinsEnabledProvider = Provider<bool>((ref) =>
    const bool.fromEnvironment('BEECOUNT_SKINS_ENABLED', defaultValue: true));

/// All visual and bound color schemes use this value; original headerSkinProvider continues to save/sync preferences.
final effectiveHeaderSkinProvider = Provider<String>((ref) =>
    ref.watch(headerSkinsEnabledProvider)
        ? ref.watch(headerSkinProvider)
        : kHeaderSkinNone);

/// Display colors follow the active paid skin; saved free preferences keep their original providers.
final displaySkinPrimaryColorProvider = Provider<Color>((ref) {
  final selected = ref.watch(premiumSkinsProvider).selectedSkin;
  if (selected == null || !ref.watch(headerSkinsEnabledProvider)) {
    return ref.watch(primaryColorProvider);
  }
  final brightness = switch (ref.watch(themeModeProvider)) {
    ThemeMode.dark => Brightness.dark,
    ThemeMode.light => Brightness.light,
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
  };
  return selected.colors(brightness).accent;
});

final displayHeaderSkinProvider = Provider<String>((ref) =>
    ref.watch(premiumSkinsProvider).active
        ? kHeaderSkinNone
        : ref.watch(effectiveHeaderSkinProvider));

final headerSkinInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('headerSkin');
  if (saved != null) {
    ref.read(headerSkinProvider.notifier).state = saved;
  }
  final savedUserColor = prefs.getInt('userChosenPrimaryColor');
  if (savedUserColor != null) {
    ref.read(userChosenPrimaryProvider.notifier).state = Color(savedUserColor);
  }
  // Startup correction: skin might have been synced from cloud, theme color may not necessarily follow bound color.
  final bound = boundPrimaryOf(ref.read(effectiveHeaderSkinProvider));
  if (bound != null && ref.read(primaryColorProvider) != bound) {
    ref.read(primaryColorProvider.notifier).state = bound;
  }
  ref.listen<String>(headerSkinProvider, (prev, next) async {
    final fromServer = isApplyingFromServer;
    // Same as primaryColor: window must be opened synchronously before the prefs await.
    // When switching skins, both listeners open once, stacking counters, and only after the last one closes is it considered landed.
    final endPush = fromServer ? null : beginThemePush();
    try {
      await prefs.setString('headerSkin', next);
      if (fromServer) return; // Skin pushed down from server is not pushed back
      _pushAppearanceToCloud(ref); // Opens another relay window internally
    } finally {
      endPush?.call();
    }
  });
  ref.listen<Color>(userChosenPrimaryProvider, (prev, next) async {
    await prefs.setInt('userChosenPrimaryColor', _colorToInt(next));
  });

  // Startup correction ②: Skin ID might point to a skin that has been **discontinued** (old value saved locally, or
  // synced from another older version device and pushed down). UI layer headerSkinById returning null will
  // automatically render as solid color, which looks fine, but if the invalid ID in the provider is not cleared:
  //   - It will continually be pushed to the server, and cloud will forever stay on the discontinued skin
  //   - No item can be selected in the skin selection page
  //
  // Must be placed **after** listener registration — downgrade result must go through normal upstream push to the server,
  // so that the invalid ID on the server gets overwritten, otherwise the next sync will push it back.
  final currentSkin = ref.read(headerSkinProvider);
  if (ref.read(headerSkinsEnabledProvider) &&
      currentSkin != kHeaderSkinNone &&
      headerSkinById(currentSkin) == null) {
    logger.info('theme_providers',
        'header skin "$currentSkin" no longer registered, falling back to none');
    ref.read(headerSkinProvider.notifier).state = kHeaderSkinNone;
    // Discontinued ones are mostly color-bound skins, and theme color still stays at its bound color. Since skin is gone,
    // return the color to the one manually chosen by the user — boundPrimaryOf no longer recognizes it,
    // so it cannot reach the branch in applyHeaderSkin that restores manually chosen colors.
    final userColor = ref.read(userChosenPrimaryProvider);
    if (ref.read(primaryColorProvider) != userColor) {
      ref.read(primaryColorProvider.notifier).state = userColor;
    }
  }
});

/// Theme color **manually chosen** by the user, recorded separately from skin-bound colors.
/// Not overwritten when selecting a bound-color skin, restored when switching back to normal skins,
/// so the user doesn't lose their custom-tuned color just by trying out an Autumn skin.
final userChosenPrimaryProvider =
    StateProvider<Color>((ref) => BeeTheme.accentPurple);

int _colorToInt(Color c) =>
    (c.a * 255).toInt() << 24 |
    (c.r * 255).toInt() << 16 |
    (c.g * 255).toInt() << 8 |
    (c.b * 255).toInt();

/// Switches header skin and handles **theme color binding**:
/// - Switch to bound-color skin: first record current color into [userChosenPrimaryProvider], then switch to skin color;
/// - Switch from bound-color skin back to normal skin: restore user's original manually chosen color.
///
/// Skin page and any place needing skin changes go through here; do not modify [headerSkinProvider] directly,
/// otherwise it will result in the fragmentation of "header autumn color, button honey yellow".
void applyHeaderSkin(WidgetRef ref, String skinId) =>
    applyHeaderSkinWith(ref.read, skinId);

/// Common reader for `Ref` / `WidgetRef` — their `read` signatures are identical, direct tear-off
/// passed in allows [applyHeaderSkinWith] to serve both UI and cloud sync apply sides.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// Implementation body of [applyHeaderSkin]. Cloud sync downward (`_applyAppearanceFromServer`) must
/// also go through here — directly writing [headerSkinProvider] would let self-contradictory states like
/// "is skin bound color, theme color, or old color" leak out, and superimposing server push-back causes the two colors to flash back and forth.
void applyHeaderSkinWith(ProviderReader read, String skinId) {
  if (!read(headerSkinsEnabledProvider)) return;
  if (skinId != kHeaderSkinNone && headerSkinById(skinId) == null) {
    skinId = kHeaderSkinNone;
  }
  final prevBound = boundPrimaryOf(read(headerSkinProvider));
  final nextBound = boundPrimaryOf(skinId);

  if (prevBound == null && nextBound != null) {
    // Before leaving free color scheme, remember the user's current color
    read(userChosenPrimaryProvider.notifier).state = read(primaryColorProvider);
  }
  read(headerSkinProvider.notifier).state = skinId;

  if (nextBound != null) {
    read(primaryColorProvider.notifier).state = nextBound;
  } else if (prevBound != null) {
    read(primaryColorProvider.notifier).state = read(userChosenPrimaryProvider);
  }
}

/// Packages current values of header_decoration_style / compact_amount / show_transaction_time
/// and pushes them to the server's /profile/me. Non-BeeCount Cloud mode providers
/// returning null are skipped directly. Fire-and-forget, failures only log a warning.
///
/// Using a full PATCH is intentional: the three belong to the same "appearance" group, any change resends the full amount, and the server
/// writes appearance_json as a complete replacement. The peer uses WS profile_change events to pull /profile/me
/// and apply the latest dict.
///
/// **Skins bound to theme colors must push the color up first before pushing appearance.** theme_color and
/// appearance are two fields and two broadcasts on the server, each triggering one apply on the peer. If
/// appearance lands first, the peer will go through apply under the combination of "new skin + still old color on server",
/// causing the color to first jump to the old color and then jump back to the bound color — what the user sees is flashing between two theme colors.
/// Serializing await here ensures that when the peer receives the header_skin change, the color on the server is already aligned.
void _pushAppearanceToCloud(Ref ref) {
  // Synchronously open window: during the time when neither skin nor color has landed on the server yet, downward receives the old value,
  // and accepting it will cause a flash (see [beginThemePush]).
  final endPush = beginThemePush();
  unawaited(() async {
    try {
      final cloudProvider =
          await ref.read(beecountCloudProviderInstance.future);
      if (cloudProvider == null) return;
      final bound = boundPrimaryOf(ref.read(effectiveHeaderSkinProvider));
      if (bound != null) {
        final hex = _colorToHex(bound);
        await cloudProvider.updateMyProfileThemeColor(hex: hex);
        logger.info('theme_providers',
            'bound skin color pushed before appearance: $hex');
      }
      final recordingSort =
          ref.read(recordingCategorySortProvider.notifier).configuredSort;
      final appearance = <String, dynamic>{
        'theme_mode': serializeThemeMode(ref.read(themeModeProvider)),
        'header_decoration_style': ref.read(headerDecorationStyleProvider),
        'compact_amount': ref.read(compactAmountProvider),
        'skin_animation': ref.read(skinAnimationEnabledProvider),
        'show_transaction_time': ref.read(showTransactionTimeProvider),
        'header_skin': ref.read(headerSkinProvider),
        'note_display_mode': ref.read(noteDisplayModeProvider),
        'note_history_scope': ref.read(noteHistoryScopeProvider).name,
        'note_history_sort': ref.read(noteHistorySortProvider).name,
        'note_history_limit': ref.read(noteHistoryLimitProvider),
        if (recordingSort != null)
          RecordingCategorySortPreference.preferenceKey: recordingSort.name,
      };
      await cloudProvider.updateMyProfileAppearance(appearance: appearance);
      logger.info(
          'theme_providers', 'pushed appearance to server: $appearance');
    } catch (e, st) {
      logger.warning(
          'theme_providers', 'push appearance failed (non-blocking): $e', st);
    } finally {
      endPush();
    }
  }());
}

// Income/expense color scheme Provider (defaults to red income, green expense)
// true = red income, green expense
// false = red expense, green income
// false = Green for income / Crimson for expense (default international/INR scheme).
// true  = Red for income / Green for expense (legacy opt-in).
final incomeExpenseColorSchemeProvider = StateProvider<bool>((ref) => false);

// Income/expense color scheme persistence initialization
final incomeExpenseColorSchemeInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getBool('incomeExpenseColorScheme');
  if (saved != null) {
    ref.read(incomeExpenseColorSchemeProvider.notifier).state = saved;
  }
  ref.listen<bool>(incomeExpenseColorSchemeProvider, (prev, next) async {
    await prefs.setBool('incomeExpenseColorScheme', next);
    // Push color scheme preference to server under BeeCount Cloud mode; web client updates in real time via WS
    // profile_change event. Non-Cloud mode provider returns null, skipped.
    unawaited(() async {
      try {
        final cloudProvider =
            await ref.read(beecountCloudProviderInstance.future);
        if (cloudProvider == null) return;
        await cloudProvider.updateMyProfileIncomeColorScheme(
          incomeIsRed: next,
        );
        logger.info('theme_providers',
            'income color scheme pushed to server: incomeIsRed=$next');
      } catch (e) {
        logger.warning('theme_providers',
            'push income color scheme failed (non-blocking): $e');
      }
    }());
  });
});

// User display name (nickname). Local truth stored in prefs 'displayName'; modifications under BeeCount Cloud mode
// are pushed to the server, while other cloud modes / pure local store locally only. Empty string = unset. v1 does not support "clearing set
// nickname" — will not push empty string to server, hence no need to modify backend / wrapper (wrapper throws on empty string anyway).
final displayNameProvider = StateProvider<String>((ref) => '');

// Display name persistence initialization: load prefs on startup + listen to changes and write back locally, and push under cloud mode.
// Completely mirrors the implementation of themeMode / compactAmount.
final displayNameInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('displayName');
  if (saved != null) {
    ref.read(displayNameProvider.notifier).state = saved;
  }
  ref.listen<String>(displayNameProvider, (prev, next) async {
    final fromServer = isApplyingFromServer;
    await prefs.setString('displayName', next);
    if (fromServer) return; // Nickname pushed down from server is not pushed back
    _pushDisplayNameToCloud(ref, next);
  });
});

/// Push display name to server's /profile/me (BeeCount Cloud mode only). Non-cloud mode
/// providers return null and skip directly; empty string not pushed (v1 doesn't support clearing, and wrapper throws on empty string).
/// Fire-and-forget, failures only log a warning.
void _pushDisplayNameToCloud(Ref ref, String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return;
  unawaited(() async {
    try {
      final cloudProvider =
          await ref.read(beecountCloudProviderInstance.future);
      if (cloudProvider == null) return;
      await cloudProvider.updateMyProfileDisplayName(displayName: trimmed);
      logger.info('theme_providers', 'display name pushed to server: $trimmed');
    } catch (e, st) {
      logger.warning(
          'theme_providers', 'push display name failed (non-blocking): $e', st);
    }
  }());
}
