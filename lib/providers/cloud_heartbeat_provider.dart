import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/app_env.dart';

enum HeartbeatState { checking, healthy, offline }

class CloudHeartbeatStatus {
  const CloudHeartbeatStatus({
    required this.state,
    this.latencyMs,
    this.checkedAt,
  });

  final HeartbeatState state;
  final int? latencyMs;
  final DateTime? checkedAt;
}

class CloudHeartbeatNotifier extends StateNotifier<CloudHeartbeatStatus> {
  CloudHeartbeatNotifier()
      : super(const CloudHeartbeatStatus(state: HeartbeatState.checking)) {
    checkNow();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => checkNow());
  }

  Timer? _timer;
  bool _inFlight = false;

  Future<void> checkNow() async {
    if (_inFlight) return;
    _inFlight = true;
    final sw = Stopwatch()..start();
    try {
      final uri = Uri.parse('${AppEnv.apiBaseUrl}/api/health');
      final res = await http.get(uri).timeout(const Duration(seconds: 5));
      sw.stop();
      if (!mounted) return;
      if (res.statusCode == 200) {
        state = CloudHeartbeatStatus(
          state: HeartbeatState.healthy,
          latencyMs: sw.elapsedMilliseconds,
          checkedAt: DateTime.now(),
        );
      } else {
        state = CloudHeartbeatStatus(
          state: HeartbeatState.offline,
          checkedAt: DateTime.now(),
        );
      }
    } catch (_) {
      if (!mounted) return;
      state = CloudHeartbeatStatus(
        state: HeartbeatState.offline,
        checkedAt: DateTime.now(),
      );
    } finally {
      _inFlight = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final cloudHeartbeatProvider =
    StateNotifierProvider<CloudHeartbeatNotifier, CloudHeartbeatStatus>(
  (ref) => CloudHeartbeatNotifier(),
);
