import '../../data/repositories/base_repository.dart';
import '../../l10n/app_localizations.dart';
import '../system/logger_service.dart';

/// Preset tag service
/// Used to generate system default tags
class TagSeedService {
  /// Preset tag color list
  static const List<String> _defaultColors = [
    '#FF5722', // Deep Orange
    '#E91E63', // Pink
    '#9C27B0', // Purple
    '#673AB7', // Deep Purple
    '#3F51B5', // Indigo
    '#2196F3', // Blue
    '#03A9F4', // Light Blue
    '#00BCD4', // Cyan
    '#009688', // Teal
    '#4CAF50', // Green
    '#8BC34A', // Light Green
    '#CDDC39', // Lime
    '#FFC107', // Amber
    '#FF9800', // Orange
    '#795548', // Brown
    '#607D8B', // Blue Grey
    '#F44336', // Red
    '#00E676', // Bright Green
    '#FF4081', // Pink Accent
    '#536DFE', // Indigo Accent
  ];

  /// Get preset tag definitions
  /// Returns a list of tags with name and color
  static List<({String name, String? color})> getDefaultTags(AppLocalizations l10n) {
    return [
      // Common Merchants
      (name: l10n.tagDefaultMeituan, color: '#FF5722'),
      (name: l10n.tagDefaultEleme, color: '#2196F3'),
      (name: l10n.tagDefaultTaobao, color: '#FF9800'),
      (name: l10n.tagDefaultJD, color: '#F44336'),
      (name: l10n.tagDefaultPDD, color: '#E91E63'),
      (name: l10n.tagDefaultStarbucks, color: '#009688'),
      (name: l10n.tagDefaultLuckin, color: '#795548'),
      (name: l10n.tagDefaultMcDonalds, color: '#FFC107'),
      (name: l10n.tagDefaultKFC, color: '#D32F2F'),
      (name: l10n.tagDefaultHema, color: '#00BCD4'),
      (name: l10n.tagDefaultSams, color: '#3F51B5'),
      (name: l10n.tagDefaultCostco, color: '#673AB7'),

      // Scenarios
      (name: l10n.tagDefaultBusinessTrip, color: '#607D8B'),
      (name: l10n.tagDefaultTravel, color: '#00E676'),
      (name: l10n.tagDefaultDining, color: '#FF4081'),
      (name: l10n.tagDefaultOnlineShopping, color: '#536DFE'),
      (name: l10n.tagDefaultDaily, color: '#8BC34A'),

      // Others
      (name: l10n.tagDefaultReimbursement, color: '#9C27B0'),
      (name: l10n.tagDefaultRefundable, color: '#CDDC39'),
      (name: l10n.tagDefaultRefunded, color: '#4CAF50'),

      // Billing Methods
      (name: l10n.tagDefaultVoiceBilling, color: '#FF9800'),
      (name: l10n.tagDefaultImageBilling, color: '#4CAF50'),
      (name: l10n.tagDefaultCameraBilling, color: '#2196F3'),
      (name: l10n.tagDefaultAiBilling, color: '#9C27B0'),
    ];
  }

  /// Generate default tags
  /// Skip if a tag with the same name already exists
  /// Returns the number of newly created tags
  ///
  /// Uses `repo.createTag` instead of direct `db.into(db.tags).insert` to ensure every newly
  /// created tag is recorded by ChangeTracker in the sync_changes log. Otherwise, these seed tags
  /// would never be pushed to the cloud and would not be visible on web or other devices (this was a previous bug).
  static Future<int> seedDefaultTags(
    BaseRepository repo,
    AppLocalizations l10n,
  ) async {
    logger.info('TagSeedService', 'Starting to generate default tags');

    final defaultTags = getDefaultTags(l10n);
    int createdCount = 0;

    for (int i = 0; i < defaultTags.length; i++) {
      final tagDef = defaultTags[i];

      // Check if a tag with the same name already exists — reusing repo query interface for consistency across local/cloud.
      final existing = await repo.getTagByName(tagDef.name);
      if (existing != null) {
        logger.debug('TagSeedService', 'Tag already exists, skipping: ${tagDef.name}');
        continue;
      }

      await repo.createTag(
        name: tagDef.name,
        color: tagDef.color,
        sortOrder: i,
      );

      createdCount++;
      logger.debug('TagSeedService', 'Created tag: ${tagDef.name}');
    }

    logger.info('TagSeedService', 'Default tags generation completed, created $createdCount new tags');
    return createdCount;
  }

  /// Get random color
  /// Used as default color when users manually create tags
  static String getRandomColor() {
    final index = DateTime.now().millisecondsSinceEpoch % _defaultColors.length;
    return _defaultColors[index];
  }

  /// Get color list
  /// Used for color picker
  static List<String> getColorPalette() {
    return List.unmodifiable(_defaultColors);
  }

  /// Billing method enums
  static const String billingTypeVoice = 'voice';
  static const String billingTypeImage = 'image';
  static const String billingTypeCamera = 'camera';
  static const String billingTypeAi = 'ai';

  /// Get tag name corresponding to the billing method
  static String? getBillingTagName(String billingType, AppLocalizations l10n) {
    switch (billingType) {
      case billingTypeVoice:
        return l10n.tagDefaultVoiceBilling;
      case billingTypeImage:
        return l10n.tagDefaultImageBilling;
      case billingTypeCamera:
        return l10n.tagDefaultCameraBilling;
      case billingTypeAi:
        return l10n.tagDefaultAiBilling;
      default:
        return null;
    }
  }

  /// Get list of all tag names corresponding to billing methods
  /// [billingTypes] List of billing methods, e.g., ['image', 'ai'] means AI-enabled image billing
  static List<String> getBillingTagNames(List<String> billingTypes, AppLocalizations l10n) {
    final tagNames = <String>[];
    for (final type in billingTypes) {
      final tagName = getBillingTagName(type, l10n);
      if (tagName != null) {
        tagNames.add(tagName);
      }
    }
    return tagNames;
  }
}
