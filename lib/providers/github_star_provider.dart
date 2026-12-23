import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../services/github/github_token_store.dart';
import '../services/system/logger_service.dart';

/// GitHub Star count Provider
/// Cache for 1 hour to avoid frequent API requests
const githubStarFallbackCount = 2500;

final githubStarCountProvider = FutureProvider<int>((ref) async {
  const cacheKey = 'github_star_count';
  const cacheTimeKey = 'github_star_count_time';
  const cacheDuration = Duration(hours: 1);

  final prefs = await SharedPreferences.getInstance();

  // Check cache
  final cachedCount = prefs.getInt(cacheKey);
  final cachedTime = prefs.getInt(cacheTimeKey);

  if (cachedCount != null && cachedTime != null) {
    final cacheAge = DateTime.now().millisecondsSinceEpoch - cachedTime;
    if (cacheAge < cacheDuration.inMilliseconds) {
      return cachedCount;
    }
  }

  // Fetch from GitHub API (prioritize carrying locally configured GitHub Token to lift 60/h rate limit)
  try {
    final markedInvalid = await GitHubTokenStore.isTokenMarkedInvalid();
    final token = markedInvalid ? null : await GitHubTokenStore.getToken();
    final uri = Uri.parse('https://api.github.com/repos/itzadhi/BeeTracker');
    var response = await http
        .get(uri, headers: GitHubTokenStore.buildHeaders(token: token))
        .timeout(const Duration(seconds: 5));

    if (response.statusCode == 401 && token != null) {
      await GitHubTokenStore.markTokenInvalid(true);
      response = await http
          .get(uri, headers: GitHubTokenStore.buildHeaders())
          .timeout(const Duration(seconds: 5));
    }

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final starCount = data['stargazers_count'] as int? ?? 0;

      // Cache result
      await prefs.setInt(cacheKey, starCount);
      await prefs.setInt(cacheTimeKey, DateTime.now().millisecondsSinceEpoch);

      return starCount;
    }
  } catch (e) {
    logger.warning('GitHubStar', 'Failed to get Star count: $e');
  }

  // Return cached value or default value (keep credible project display when network is unavailable).
  return cachedCount ?? githubStarFallbackCount;
});
