import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../services/data/category_service.dart';
import '../../../services/custom_icon_service.dart';
import '../../../data/db.dart';
import '../../../data/models/category_icon.dart';
import '../../../providers/theme_providers.dart';

/// Get category icon data. **Always read `category.icon` field only**, no longer infer by name.
///
/// Historically, this function used `getCategoryIconByName` (40 Chinese keyword regexes)
/// for fuzzy deduction when icon was empty — causing many issues (renaming/changing icons, recognizing only Chinese, web/server needing two replicated sets). v23
/// DB migration has already persisted all empty-icon categories to DB via byName once-off, so rendering paths
/// hereafter trust only the icon field. Completely eliminated the tumor of byName logic.
///
/// [category] Category object
/// [categoryName] Compatibility reserved: used when category is null but suggestive display is needed (fallback
///   is always `Icons.category`, no longer inferred by name)
IconData getCategoryIconData({Category? category, String? categoryName}) {
  if (category != null && category.icon != null && category.icon!.isNotEmpty) {
    return CategoryService.getCategoryIcon(category.icon);
  }
  // Icon is empty (theoretically shouldn't happen after v23, unless category was just created and hasn't gone through migration) →
  // uniformly fallback to Icons.category, consistent with getCategoryIcon(null) behavior.
  return CategoryService.getCategoryIcon(null);
}

/// Category icon component
/// Supports Material Icons and custom images
class CategoryIconWidget extends ConsumerWidget {
  final Category? category;
  final String? categoryName;
  final double size;
  final Color? color;
  final Color? backgroundColor;
  final bool showBackground;
  final Widget? fallback;
  final bool circular; // Whether to use fully circular (50% border radius), defaults to slight corner rounding (20%)

  const CategoryIconWidget({
    super.key,
    this.category,
    this.categoryName,
    this.size = 24,
    this.color,
    this.backgroundColor,
    this.showBackground = false,
    this.fallback,
    this.circular = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final primaryColor = ref.watch(displaySkinPrimaryColorProvider);
    final iconColor = color ?? primaryColor;

    // Check if there is a custom icon
    if (category != null &&
        category!.iconType == 'custom' &&
        category!.customIconPath != null) {
      return _buildCustomIcon(category!.customIconPath!, iconColor);
    }

    // Use Material Icon
    final iconData =
        getCategoryIconData(category: category, categoryName: categoryName);

    if (showBackground) {
      return Container(
        width: size * 1.5,
        height: size * 1.5,
        decoration: BoxDecoration(
          color: backgroundColor ?? iconColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(size * 0.375),
        ),
        child: Center(
          child: Icon(iconData, size: size, color: iconColor),
        ),
      );
    }

    return Icon(iconData, size: size, color: iconColor);
  }

  Widget _buildCustomIcon(String path, Color fallbackColor) {
    Widget wrap(String absolutePath) {
      final file = File(absolutePath);

      // Icon itself - no corner radius cropping, but fills 1:1 area
      final iconWidget = Image.file(
        file,
        width: size,
        height: size,
        fit: BoxFit.cover, // Fills the entire area, maintaining 1:1 aspect ratio
        errorBuilder: (_, __, ___) =>
            fallback ??
            Icon(
              Icons.category,
              size: size,
              color: fallbackColor,
            ),
      );

      if (showBackground) {
        // circular parameter affects only the shape of the background container
        final backgroundRadius = circular ? size * 0.75 : size * 0.375;
        return Container(
          width: size * 1.5,
          height: size * 1.5,
          decoration: BoxDecoration(
            color: backgroundColor ?? fallbackColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(backgroundRadius),
          ),
          child: Center(child: iconWidget),
        );
      }

      return iconWidget;
    }

    // Local-First: once custom_icons directory is cached in memory, render
    // synchronously without creating a new Future on every rebuild (no flicker).
    final syncPath = CustomIconService.resolveIconPathSync(path);
    if (syncPath != null) return wrap(syncPath);

    return FutureBuilder<String>(
      future: CustomIconService().resolveIconPath(path),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return fallback ??
              Icon(
                Icons.category,
                size: size,
                color: fallbackColor,
              );
        }
        return wrap(snapshot.data!);
      },
    );
  }
}

/// Create CategoryIconData from Category
CategoryIconData getCategoryIconDataFromCategory(Category category) {
  return CategoryIconData.fromCategory(category);
}
