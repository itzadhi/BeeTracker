import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/system/logger_service.dart';

final syncErrorProvider = StateProvider<String?>((ref) => null);
final pendingSyncCountProvider = StateProvider<int>((ref) => 0);

class OfflineSyncQueue {
  static const _prefsKey = 'pending_sync_ledger_ids';
  static bool _flushing = false;
  static StreamSubscription<List<ConnectivityResult>>? _connSub;

  static Future<List<int>> getPendingLedgerIds() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_prefsKey) ?? const <String>[];
    return raw.map(int.tryParse).whereType<int>().toList();
  }

  static Future<void> enqueue(
    int ledgerId, {
    void Function(int count)? onCountChanged,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_prefsKey) ?? const <String>[])
        .toSet()
      ..add(ledgerId.toString());
    await prefs.setStringList(_prefsKey, current.toList());
    onCountChanged?.call(current.length);
  }

  static Future<void> remove(
    int ledgerId, {
    void Function(int count)? onCountChanged,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_prefsKey) ?? const <String>[])
        .toSet()
      ..remove(ledgerId.toString());
    await prefs.setStringList(_prefsKey, current.toList());
    onCountChanged?.call(current.length);
  }

  static void ensureConnectivityListener({
    required Future<void> Function() onOnline,
  }) {
    _connSub ??= Connectivity().onConnectivityChanged.listen((results) {
      final online =
          results.any((r) => r != ConnectivityResult.none);
      if (online) {
        unawaited(onOnline());
      }
    });
  }

  static Future<void> flush({
    required Future<void> Function(int ledgerId) uploadFn,
    void Function(int count)? onCountChanged,
    void Function(String? error)? onErrorChanged,
  }) async {
    if (_flushing) return;
    _flushing = true;
    try {
      final pending = await getPendingLedgerIds();
      onCountChanged?.call(pending.length);
      if (pending.isEmpty) {
        onErrorChanged?.call(null);
        return;
      }

      for (final ledgerId in pending) {
        bool uploaded = false;
        Object? lastError;
        for (int attempt = 0; attempt < 3; attempt++) {
          try {
            await uploadFn(ledgerId);
            uploaded = true;
            break;
          } catch (e) {
            lastError = e;
            if (attempt < 2) {
              await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
            }
          }
        }
        if (uploaded) {
          await remove(ledgerId, onCountChanged: onCountChanged);
          onErrorChanged?.call(null);
        } else {
          logger.warning(
            'OfflineSyncQueue',
            'Background sync failed for ledger $ledgerId: $lastError',
          );
          onErrorChanged?.call(
            'Changes saved locally. Cloud sync failed and will retry automatically.',
          );
        }
      }
    } finally {
      _flushing = false;
    }
  }
}
