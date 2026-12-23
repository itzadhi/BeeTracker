import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/feature_highlight.dart';
import '../services/system/logger_service.dart';

/// State layer for feature highlight red dots. Design notes see [FeatureHighlight] doc comments.
///
/// **Does not enter appearance sync package** -- Red dots answer "has the person on this device seen this",
/// having seen it on an iPad does not mean the person in front of the phone has also seen it. Stored in local prefs only.

/// Feature IDs already clicked open. This is the **only** persistent state -- whether red dots light up is entirely determined by its
/// difference set with the current manifest, without mixing in version numbers.
const _kPrefSeen = 'featureHighlight.seen';

/// Feature IDs not yet viewed.
final unreadFeaturesProvider = StateProvider<Set<String>>((ref) => const {});

/// Startup initialization.
final featureHighlightInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final stored = prefs.getStringList(_kPrefSeen);

  if (stored == null) {
    // 第一次跑这套逻辑。两种人会走到这里,必须分开:
    //
    // - **全新安装**:清单里的东西对他而言不是「新功能」,是 App 本来的样子。
    //   全部预标记为已读,一个红点都不亮。
    // - **从没有红点功能的旧版升上来的老用户**:这批人恰恰是要引导的对象,
    //   什么都不标,清单里的功能照常亮。
    //
    // 靠 welcome_shown 区分 —— 老用户必然走过引导页,全新安装此刻还没走。
    final isUpgrade = prefs.getBool('welcome_shown') ?? false;
    final seed = isUpgrade ? <String>{} : {for (final f in kFeatureHighlights) f.id};
    await prefs.setStringList(_kPrefSeen, seed.toList());
    ref.read(unreadFeaturesProvider.notifier).state = unreadFrom(seed);
    logger.info('feature_highlight',
        isUpgrade ? 'Old user starting with red dots for the first time, manifest all lit' : 'Clean installation, manifest preset as read');
    return;
  }

  final seen = stored.toSet();
  final unread = unreadFrom(seen);
  ref.read(unreadFeaturesProvider.notifier).state = unread;
  if (unread.isNotEmpty) {
    logger.info('feature_highlight', 'Pending guidance: $unread');
  }
});

/// Visited an entry -- if it is a leaf anchor for certain features, mark those features as read.
/// Takes [WidgetRef] because callers are all pages (called in initState).
Future<void> markAnchorVisited(WidgetRef ref, String anchor) async {
  final consumed = featuresConsumedBy(anchor);
  if (consumed.isEmpty) return;
  final unread = ref.read(unreadFeaturesProvider);
  final next = unread.difference(consumed);
  if (next.length == unread.length) return; // Wasn't lit anyway, don't write to disk
  ref.read(unreadFeaturesProvider.notifier).state = next;
  final prefs = await SharedPreferences.getInstance();
  final seen = prefs.getStringList(_kPrefSeen)?.toSet() ?? <String>{};
  await prefs.setStringList(_kPrefSeen, {...seen, ...consumed}.toList());
  logger.info('feature_highlight', '「$anchor」visited, extinguished: ${unread.difference(next)}');
}

/// 某个锚点要不要亮红点。UI 直接 watch 这个。
final anchorHasUnreadProvider = Provider.family<bool, String>((ref, anchor) {
  final unread = ref.watch(unreadFeaturesProvider);
  if (unread.isEmpty) return false;
  return anchorHasUnread(anchor, unread);
});
