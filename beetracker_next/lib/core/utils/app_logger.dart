import 'dart:collection';

import 'package:flutter/foundation.dart';

enum LogLevel { info, warning, error }

@immutable
final class LogEntry {
  const LogEntry({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
  });

  final DateTime timestamp;
  final LogLevel level;
  final String tag;
  final String message;
}

/// Bounded, secret-redacting application logger. Never uses `print()`.
final class AppLogger {
  AppLogger._();

  static const int _maxEntries = 300;
  static final ListQueue<LogEntry> _entries = ListQueue<LogEntry>(_maxEntries);

  static List<LogEntry> get entries => List.unmodifiable(_entries);

  static void info(String tag, String message) =>
      _log(LogLevel.info, tag, message);

  static void warning(String tag, String message) =>
      _log(LogLevel.warning, tag, message);

  static void error(String tag, String message, [Object? err]) {
    final detail = err == null
        ? message
        : '$message (${_redact(err.toString())})';
    _log(LogLevel.error, tag, detail);
  }

  static void clear() => _entries.clear();

  static void _log(LogLevel level, String tag, String raw) {
    final sanitized = _redact(raw);
    if (_entries.length >= _maxEntries) {
      _entries.removeFirst();
    }
    final entry = LogEntry(
      timestamp: DateTime.now(),
      level: level,
      tag: tag,
      message: sanitized,
    );
    _entries.addLast(entry);
    if (kDebugMode) {
      debugPrint('[${level.name.toUpperCase()}][$tag] $sanitized');
    }
  }

  static String _redact(String input) {
    return input
        .replaceAll(
          RegExp(r'Bearer\s+[A-Za-z0-9\-_\.]+', caseSensitive: false),
          'Bearer [REDACTED]',
        )
        .replaceAll(
          RegExp(r'eyJ[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+'),
          '[JWT_REDACTED]',
        );
  }
}
