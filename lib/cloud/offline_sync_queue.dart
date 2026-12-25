import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/system/logger_service.dart';

final syncErrorProvider = StateProvider<String?>((ref) => null);
final pendingSyncCountProvider = StateProvider<int>((ref) => 0);

class OfflineSyncQueue {
  static const _legacyPrefsKey = 'pending_sync_ledger_ids';
  static bool _flushing = false;
  static StreamSubscription<List<ConnectivityResult>>? _connSub;

  static String _keyForUser(String? userId) {
    final clean = (userId ?? '').trim();
    return clean.isEmpty
        ? _legacyPrefsKey
        : 'pending_sync_ledger_ids_$clean';
  }

  static Future<List<int>> getPendingLedgerIds({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_keyForUser(userId)) ?? const <String>[];
    return raw.map(int.tryParse).whereType<int>().toList();
  }

  static Future<void> enqueue(
    int ledgerId, {
    String? userId,
    void Function(int count)? onCountChanged,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _keyForUser(userId);
    final current = (prefs.getStringList(key) ?? const <String>[])
        .toSet()
      ..add(ledgerId.toString());
    await prefs.setStringList(key, current.toList());
    onCountChanged?.call(current.length);
  }

  static Future<void> remove(
    int ledgerId, {
    String? userId,
    void Function(int count)? onCountChanged,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _keyForUser(userId);
    final current = (prefs.getStringList(key) ?? const <String>[])
        .toSet()
      ..remove(ledgerId.toString());
    await prefs.setStringList(key, current.toList());
    onCountChanged?.call(current.length);
  }

  static Future<void> clearForUser(
    String? userId, {
    void Function(int count)? onCountChanged,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyForUser(userId));
    await prefs.remove(_legacyPrefsKey);
    onCountChanged?.call(0);
  }

  static void stopConnectivityListener() {
    _connSub?.cancel();
    _connSub = null;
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
    String? userId,
    bool Function()? isCancelled,
    void Function(int count)? onCountChanged,
    void Function(String? error)? onErrorChanged,
  }) async {
    if (_flushing) return;
    _flushing = true;
    try {
      final pending = await getPendingLedgerIds(userId: userId);
      onCountChanged?.call(pending.length);
      if (pending.isEmpty) {
        onErrorChanged?.call(null);
        return;
      }

      for (final ledgerId in pending) {
        if (isCancelled?.call() == true) return;
        bool uploaded = false;
        Object? lastError;
        for (int attempt = 0; attempt < 3; attempt++) {
          if (isCancelled?.call() == true) return;
          try {
            await uploadFn(ledgerId);
            uploaded = true;
            break;
          } catch (e) {
            lastError = e;
            if (attempt < 2) {
              await Future<void>.delayed(
                Duration(milliseconds: 500 * (1 << attempt)),
              );
            }
          }
        }
        if (isCancelled?.call() == true) return;
        if (uploaded) {
          await remove(ledgerId, userId: userId, onCountChanged: onCountChanged);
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
