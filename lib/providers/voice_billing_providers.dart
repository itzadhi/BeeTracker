import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ai/providers/ai_constants.dart';
import '../ai/providers/ai_provider_manager.dart';
import '../services/system/logger_service.dart';

/// Voice billing trigger mode
enum VoiceTriggerMode {
  /// Auto detection: automatically determine completion via silence detection after recording
  auto,

  /// Hold to talk: long press to record, release to end (similar to WeChat voice messages)
  holdToTalk,
}

/// Trigger mode and string interconversion (used for persistence and multi-device sync)
extension VoiceTriggerModeCodec on VoiceTriggerMode {
  String get storageValue {
    switch (this) {
      case VoiceTriggerMode.auto:
        return 'auto';
      case VoiceTriggerMode.holdToTalk:
        return 'hold_to_talk';
    }
  }

  static VoiceTriggerMode fromStorage(String? value) {
    switch (value) {
      case 'hold_to_talk':
        return VoiceTriggerMode.holdToTalk;
      case 'auto':
      default:
        return VoiceTriggerMode.auto;
    }
  }
}

/// Voice billing settings data
class VoiceBillingSettings {
  /// Trigger mode
  final VoiceTriggerMode triggerMode;

  /// Silence judgment threshold in auto-detection mode (milliseconds)
  final int silenceTimeoutMs;

  const VoiceBillingSettings({
    this.triggerMode = VoiceTriggerMode.auto,
    this.silenceTimeoutMs = defaultSilenceTimeoutMs,
  });

  /// Default silence threshold (milliseconds): relaxed from historical 800ms to 1500ms, more friendly to natural pauses
  static const int defaultSilenceTimeoutMs = 1500;

  /// Adjustable lower bound of silence threshold (milliseconds)
  static const int minSilenceTimeoutMs = 500;

  /// Adjustable upper bound of silence threshold (milliseconds)
  static const int maxSilenceTimeoutMs = 4000;

  VoiceBillingSettings copyWith({
    VoiceTriggerMode? triggerMode,
    int? silenceTimeoutMs,
  }) {
    return VoiceBillingSettings(
      triggerMode: triggerMode ?? this.triggerMode,
      silenceTimeoutMs: silenceTimeoutMs ?? this.silenceTimeoutMs,
    );
  }
}

/// Voice billing settings Notifier
class VoiceBillingSettingsNotifier extends StateNotifier<VoiceBillingSettings> {
  final Completer<void> _loadCompleter = Completer<void>();

  VoiceBillingSettingsNotifier() : super(const VoiceBillingSettings()) {
    _load();
  }

  Future<void> ensureLoaded() => _loadCompleter.future;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = VoiceTriggerModeCodec.fromStorage(
      prefs.getString(AIConstants.keyVoiceTriggerMode),
    );
    final timeout = _clampTimeout(
      prefs.getInt(AIConstants.keyVoiceSilenceTimeoutMs) ??
          VoiceBillingSettings.defaultSilenceTimeoutMs,
    );

    // Complete the Completer first, then do the mounted check: otherwise, if the notifier is disposed before loading completes,
    // early return would skip complete, causing ensureLoaded()'s future to never complete and callers to hang permanently.
    if (!_loadCompleter.isCompleted) {
      _loadCompleter.complete();
    }
    if (!mounted) return;
    state = VoiceBillingSettings(triggerMode: mode, silenceTimeoutMs: timeout);
  }

  static int _clampTimeout(int value) => value.clamp(
        VoiceBillingSettings.minSilenceTimeoutMs,
        VoiceBillingSettings.maxSilenceTimeoutMs,
      );

  /// Set trigger mode
  Future<void> setTriggerMode(VoiceTriggerMode mode) async {
    state = state.copyWith(triggerMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        AIConstants.keyVoiceTriggerMode, mode.storageValue);
    _notifyConfigChanged();
  }

  /// Set silence judgment threshold (milliseconds), automatically clamped to legal range
  Future<void> setSilenceTimeoutMs(int value) async {
    final clamped = _clampTimeout(value);
    state = state.copyWith(silenceTimeoutMs: clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(AIConstants.keyVoiceSilenceTimeoutMs, clamped);
    _notifyConfigChanged();
  }

  Future<void> reload() => _load();

  void _notifyConfigChanged() {
    try {
      AIProviderManager.onConfigChanged?.call();
    } catch (e, st) {
      logger.warning('VoiceBillingSettings', 'onConfigChanged trigger failed: $e', st);
    }
  }
}

final voiceBillingSettingsProvider =
    StateNotifierProvider<VoiceBillingSettingsNotifier, VoiceBillingSettings>(
        (ref) {
  return VoiceBillingSettingsNotifier();
});
