import 'dart:async';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../utils/app_localizations_resolver.dart';

import '../system/logger_service.dart';

/// Public exchange rate source chain (.docs/multi-currency/04-exchange-rate-sources.md §④A; server source
/// coordination layer tries before the chain, this service only handles public net):
/// fastly → gcore → testingcf → cdn.jsdelivr → pages.dev → frankfurter v1.
/// 4s timeout per source; remembers source index on success, starts from it next time (adaptive domestic/overseas network).
/// Return direction: 1 base = x quote (invertRate is called by caller to take reciprocal before saving).
///
/// Successful sources are remembered and prioritized for retry — frankfurter (last, ~30 currencies) sticks until it fails
/// before falling back to the fawaz family (200+ currencies); this is an intentional tradeoff of "adaptive convergence", trading coverage for stability.
class RateFetchResult {
  final String rateDate;
  final String source;
  final Map<String, String> ratesBaseToQuote; // quote uppercase -> string
  const RateFetchResult({
    required this.rateDate,
    required this.source,
    required this.ratesBaseToQuote,
  });
}

class RateFetchException implements Exception {
  final String message;
  RateFetchException(this.message);
  @override
  String toString() => 'RateFetchException: $message';
}

class RateSource {
  final String id;
  final bool isFrankfurter;
  final String Function(String base) url;
  const RateSource(this.id, this.url, {this.isFrankfurter = false});
}

String _fawazPath(String host, String base) =>
    'https://$host/npm/@fawazahmed0/currency-api@latest/v1/currencies/${base.toLowerCase()}.min.json';

class ExchangeRateService {
  static const _prefKeyLastSource = 'rateSourceIndex';
  static const _timeout = Duration(seconds: 4);

  /// Source list order is priority; successful sources are remembered by SharedPreferences and prioritized for retry (see fetch).
  /// frankfurter is the last resort fallback: ~30 currencies, narrow coverage but stable; fawaz family 200+ currencies but CDN may jitter.
  static final List<RateSource> sources = [
    RateSource(
        'fastly.jsdelivr.net', (b) => _fawazPath('fastly.jsdelivr.net', b)),
    RateSource(
        'gcore.jsdelivr.net', (b) => _fawazPath('gcore.jsdelivr.net', b)),
    RateSource(
        'testingcf.jsdelivr.net', (b) => _fawazPath('testingcf.jsdelivr.net', b)),
    RateSource('cdn.jsdelivr.net', (b) => _fawazPath('cdn.jsdelivr.net', b)),
    RateSource(
        'currency-api.pages.dev',
        (b) =>
            'https://latest.currency-api.pages.dev/v1/currencies/${b.toLowerCase()}.min.json'),
    RateSource(
        'api.frankfurter.dev',
        (b) =>
            'https://api.frankfurter.dev/v1/latest?base=${b.toUpperCase()}',
        isFrankfurter: true),
  ];

  final Dio _dio;

  /// Concurrent debounce table: key = uppercase base. Different bases are independent and not reused.
  final Map<String, Future<RateFetchResult>> _inflight = {};

  ExchangeRateService({Dio? dio}) : _dio = dio ?? Dio() {
    _dio.options.connectTimeout = _timeout;
    _dio.options.receiveTimeout = _timeout;
  }

  /// Concurrent debounce: ongoing requests for the same base are directly reused (different bases are independent).
  ///
  /// Callers must be in background silent refresh scenarios; 6 sources × 4s sequential is worst case ~24s, do not await in UI synchronous paths.
  Future<RateFetchResult> fetch(String base) {
    final key = base.toUpperCase();
    final inflight = _inflight[key];
    if (inflight != null) return inflight;
    final f = _fetchChain(base).whenComplete(() {
      _inflight.remove(key); // Discard return value; Map.remove returns Future<V?>, returning it as whenComplete result causes circular wait.
    });
    _inflight[key] = f;
    return f;
  }

  Future<RateFetchResult> _fetchChain(String base) async {
    final prefs = await SharedPreferences.getInstance();
    final start =
        (prefs.getInt(_prefKeyLastSource) ?? 0).clamp(0, sources.length - 1);
    final errors = <String>[];
    for (var i = 0; i < sources.length; i++) {
      final idx = (start + i) % sources.length;
      final src = sources[idx];
      try {
        final resp = await _dio.get<Map<String, dynamic>>(src.url(base));
        final data = resp.data;
        if (data == null) throw RateFetchException('empty body');
        final result = src.isFrankfurter
            ? parseFrankfurter(base, data)
            : parseFawaz(base, data, source: src.id);
        await prefs.setInt(_prefKeyLastSource, idx);
        logger.info(
            'ExchangeRate',
            'Rate fetch successful source=${src.id} date=${result.rateDate} '
                'quotes=${result.ratesBaseToQuote.length}');
        return result;
      } catch (e) {
        errors.add('${src.id}: $e');
        logger.warning('ExchangeRate', 'Source failed, falling back: ${src.id}: $e');
      }
    }
    throw RateFetchException(resolveAppLocalizations(null)
        .rateFetchAllSourcesFailed(errors.join('; ')));
  }

  /// fawazahmed0:{"date":"2026-06-10","cny":{"usd":0.1477,...}} —— keys lowercase.
  static RateFetchResult parseFawaz(String base, Map<String, dynamic> data,
      {String source = 'fawazahmed0'}) {
    final date = data['date']?.toString() ?? '';
    final table = data[base.toLowerCase()];
    if (date.isEmpty || table is! Map) {
      throw RateFetchException(resolveAppLocalizations(null)
          .rateFetchSourcePayloadInvalid('fawazahmed0'));
    }
    final rates = <String, String>{
      for (final e in table.entries)
        if (e.value is num && (e.value as num) > 0)
          e.key.toString().toUpperCase(): e.value.toString(),
    };
    return RateFetchResult(rateDate: date, source: source, ratesBaseToQuote: rates);
  }

  /// frankfurter v1:{"base":"USD","date":"...","rates":{"CNY":6.77,...}} —— keys uppercase.
  static RateFetchResult parseFrankfurter(
      String base, Map<String, dynamic> data) {
    final date = data['date']?.toString() ?? '';
    final table = data['rates'];
    if (date.isEmpty || table is! Map) {
      throw RateFetchException(resolveAppLocalizations(null)
          .rateFetchSourcePayloadInvalid('frankfurter'));
    }
    final rates = <String, String>{
      for (final e in table.entries)
        if (e.value is num && (e.value as num) > 0)
          e.key.toString().toUpperCase(): e.value.toString(),
    };
    return RateFetchResult(
        rateDate: date,
        source: 'api.frankfurter.dev',
        ratesBaseToQuote: rates);
  }
}
