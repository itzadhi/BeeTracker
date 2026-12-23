/// Auto-billing configuration parameters
/// Uniformly manages timeouts, retries, caching, and other configurations
class AutoBillingConfig {
    /// File wait timeout (milliseconds)
  /// Set uniformly to 3 seconds, covering the following scenarios:
  /// - AutoBillingService waiting for file write
  /// - ContentObserver time window for querying recent images
  /// - Accessibility service waiting for file readiness
  static const int fileWaitTimeout = 3000;

    /// Anti-duplicate processing time window (milliseconds)
  /// Screenshots of the same path are only processed once within this time
  static const int duplicateCheckWindow = 5000;

    /// Processed screenshot cache size
  /// Prevents excessive memory usage
  static const int maxProcessedCache = 100;

    /// Accessibility service anti-duplicate trigger interval (milliseconds)
  /// Avoids duplicate triggers from screenshot animation/editing interface
  static const int accessibilityDuplicateWindow = 3000;

    /// ContentObserver query time window (seconds)
  /// Queries images added within the last N seconds
  static const int contentObserverQueryWindow = 3;

    /// Validity period of the latest screenshot file (milliseconds)
  /// Screenshots older than this time are considered too old and not processed
  static const int latestScreenshotMaxAge = 5000;

    /// Accessibility service file wait delay (milliseconds)
  /// Delay time to wait for file writing on Android 10 and below
  static const int accessibilityFileWaitDelay = 1500;

    /// Accessibility service API screenshot delay (milliseconds)
  /// Delay before using takeScreenshot API on Android 11+, waiting for screenshot animation to complete
  static const int accessibilityApiDelay = 200;

    /// Interval for each file check (milliseconds)
  /// Check interval when looping and waiting for files
  static const int fileCheckInterval = 100;
}
