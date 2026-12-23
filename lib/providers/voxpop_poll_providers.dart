import 'dart:io' show Platform;
import 'dart:ui' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/polls/voxpop_activity_store.dart';
import '../services/polls/voxpop_poll_service.dart';
import '../services/system/logger_service.dart';
import '../utils/app_channel.dart';

class VoxPopPollState {
  const VoxPopPollState({
    this.polls = const [],
    this.dismissedIds = const {},
    this.votedIds = const {},
    this.bannerCooldownAt,
    this.loaded = false,
  });

  final List<VoxPopPoll> polls;
  final Set<String> dismissedIds;
  final Set<String> votedIds;
  final DateTime? bannerCooldownAt;
  final bool loaded;

  /// All current unexpired ongoing polls (targeted priority first).
  List<VoxPopPoll> activePolls([DateTime? now]) {
    final current = now ?? DateTime.now();
    return VoxPopPollClient.sortPollsByPriority(
      polls.where((p) => !p.isExpiredAt(current)).toList(),
    );
  }

  /// Ongoing polls not yet participated in.
  List<VoxPopPoll> pendingPolls([DateTime? now]) =>
      activePolls(now).where((p) => !votedIds.contains(p.id)).toList();

  /// Maximum 1 banner poll currently displayed on the home page (respecting 24-hour cooldown and targeted priority).
  VoxPopPoll? homeBannerPoll([DateTime? now]) =>
      VoxPopPollStore.selectHomeBannerPoll(
        polls: polls,
        dismissedIds: dismissedIds,
        votedIds: votedIds,
        bannerCooldownAt: bannerCooldownAt,
        now: now ?? DateTime.now(),
      );

  bool isVoted(String pollId) => votedIds.contains(pollId);

  VoxPopPollState copyWith({
    List<VoxPopPoll>? polls,
    Set<String>? dismissedIds,
    Set<String>? votedIds,
    DateTime? bannerCooldownAt,
    bool clearCooldown = false,
    bool? loaded,
  }) =>
      VoxPopPollState(
        polls: polls ?? this.polls,
        dismissedIds: dismissedIds ?? this.dismissedIds,
        votedIds: votedIds ?? this.votedIds,
        bannerCooldownAt:
            clearCooldown ? null : (bannerCooldownAt ?? this.bannerCooldownAt),
        loaded: loaded ?? this.loaded,
      );
}

final voxPopPollClientProvider =
    Provider<VoxPopPollClient>((ref) => VoxPopPollClient());

final voxPopAppChannelProvider =
    Provider<String>((ref) => AppChannelConfig.resolve());

final voxPopPollStateProvider =
    StateNotifierProvider<VoxPopPollNotifier, VoxPopPollState>(
  (ref) => VoxPopPollNotifier(
    client: ref.read(voxPopPollClientProvider),
    channel: ref.read(voxPopAppChannelProvider),
    activityEnabled: AppChannelConfig.voxPopActivityEnabled &&
        (Platform.isIOS || Platform.isAndroid),
  ),
);

class VoxPopPollNotifier extends StateNotifier<VoxPopPollState> {
  VoxPopPollNotifier({
    required this.client,
    required this.channel,
    this.activityEnabled = false,
    DateTime Function()? clock,
  })  : _clock = clock ?? DateTime.now,
        super(const VoxPopPollState());

  final VoxPopPollClient client;
  final String channel;
  final bool activityEnabled;
  final DateTime Function() _clock;
  bool _fetching = false;

  Future<VoxPopPollStore> _store() async =>
      VoxPopPollStore(await SharedPreferences.getInstance());

  VoxPopActivityStore _activityStore(SharedPreferences prefs) =>
      VoxPopActivityStore(
        prefs,
        baseUrl: client.baseUrl,
        app: client.appSlug,
        channel: channel,
      );

  /// Immediately restore vote status from local cache without making network requests.
  Future<void> loadCached() async {
    try {
      final store = await _store();
      if (!mounted) return;
      state = state.copyWith(
        polls: store.readCachedPolls(),
        dismissedIds: store.readDismissedIds(),
        votedIds: store.readVotedIds(),
        bannerCooldownAt: store.readBannerCooldownAt(),
        loaded: true,
      );
    } catch (e) {
      logger.warning('VoxPop', 'Failed to load local poll status: $e');
    }
  }

  /// Locally record an App open (counted even when offline, anonymously summarized along the way during the next poll fetch).
  Future<void> recordAppOpen({required bool isColdStart}) async {
    if (!activityEnabled) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await _activityStore(prefs)
          .recordOpen(_clock(), isColdStart: isColdStart);
    } catch (e) {
      logger.warning('VoxPop', 'Failed to record local open count: $e');
    }
  }

  /// Fetch ongoing polls from VoxPop according to throttle policy; along the way, carry Plan B zero-ID cycle and open count, remaining silent on network disconnection.
  Future<void> refreshIfNeeded({
    required Locale locale,
    bool force = false,
  }) async {
    if (_fetching) return;
    _fetching = true;
    try {
      final store = await _store();
      if (!state.loaded && mounted) {
        state = state.copyWith(
          polls: store.readCachedPolls(),
          dismissedIds: store.readDismissedIds(),
          votedIds: store.readVotedIds(),
          bannerCooldownAt: store.readBannerCooldownAt(),
          loaded: true,
        );
      }
      final now = _clock();
      if (!store.shouldFetch(now, force: force)) return;
      final lang = locale.languageCode == 'en' ? 'en' : 'zh';
      final activityStore =
          activityEnabled ? _activityStore(store.prefs) : null;
      VoxPopActivityBatch? activity;
      try {
        activity = await activityStore?.prepare(now);
      } catch (e) {
        logger.warning('VoxPop', 'Failed to prepare activity batch: $e');
      }
      final feed = await client.fetchActivePolls(
        channel: channel,
        lang: lang,
        activity: activity,
      );
      final ack = feed.activityAck;
      if (ack != null && ack == activity?.id) {
        try {
          await activityStore?.acknowledge(ack);
        } catch (e) {
          logger.warning('VoxPop', 'Failed to save activity batch confirmation: $e');
        }
      }
      final polls = feed.polls;
      await store.writeCachedPolls(polls, now);
      if (!mounted) return;
      state = state.copyWith(
        polls: polls,
        dismissedIds: store.readDismissedIds(),
        votedIds: store.readVotedIds(),
        bannerCooldownAt: store.readBannerCooldownAt(),
        loaded: true,
      );
    } catch (e) {
      logger.info('VoxPop', 'Silently skipping poll check: $e');
    } finally {
      _fetching = false;
    }
  }

  Future<void> dismissBanner(String pollId) async {
    final now = _clock();
    final store = await _store();
    final dismissed = await store.recordDismissed(pollId, now);
    if (!mounted) return;
    state = state.copyWith(
      dismissedIds: dismissed,
      bannerCooldownAt: now,
    );
  }

  Future<void> markVoted(String pollId) async {
    final now = _clock();
    final store = await _store();
    final voted = await store.recordVoted(pollId, now);
    if (!mounted) return;
    state = state.copyWith(
      votedIds: voted,
      bannerCooldownAt: now,
    );
  }
}
