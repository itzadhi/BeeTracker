import 'package:flutter/foundation.dart';

enum SyncStatus { idle, syncing, synced, offline, error }

@immutable
final class SyncState {
  const SyncState({
    required this.status,
    required this.pendingCount,
    this.lastSyncedAt,
    this.errorMessage,
    this.heartbeatLatencyMs,
    this.heartbeatOnline = false,
  });

  const SyncState.initial() : this(status: SyncStatus.idle, pendingCount: 0);

  final SyncStatus status;
  final int pendingCount;
  final DateTime? lastSyncedAt;
  final String? errorMessage;
  final int? heartbeatLatencyMs;
  final bool heartbeatOnline;

  SyncState copyWith({
    SyncStatus? status,
    int? pendingCount,
    DateTime? lastSyncedAt,
    String? errorMessage,
    int? heartbeatLatencyMs,
    bool? heartbeatOnline,
    bool clearError = false,
  }) {
    return SyncState(
      status: status ?? this.status,
      pendingCount: pendingCount ?? this.pendingCount,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      heartbeatLatencyMs: heartbeatLatencyMs ?? this.heartbeatLatencyMs,
      heartbeatOnline: heartbeatOnline ?? this.heartbeatOnline,
    );
  }
}
