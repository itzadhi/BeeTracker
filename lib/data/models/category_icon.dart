import 'dart:io';

import '../db.dart';
import '../../services/custom_icon_service.dart';

/// Icon type enum
enum CategoryIconType {
  material, // Flutter Material Icons (默认)
  custom, // 用户自定义图片
}

/// Category icon data wrapper
class CategoryIconData {
  final CategoryIconType type;
  final String? materialIcon; // type=material 时使用
  final String? customIconPath; // type=custom 时，本地路径

  const CategoryIconData({
    this.type = CategoryIconType.material,
    this.materialIcon,
    this.customIconPath,
  });

  /// Build from database Category record
  factory CategoryIconData.fromCategory(Category category) {
    final typeStr = category.iconType;
    CategoryIconType iconType;

    switch (typeStr) {
      case 'custom':
        iconType = CategoryIconType.custom;
        break;
      case 'material':
      default:
        iconType = CategoryIconType.material;
    }

    return CategoryIconData(
      type: iconType,
      materialIcon: category.icon,
      customIconPath: category.customIconPath,
    );
  }

  /// Create Material Icon type
  factory CategoryIconData.material(String iconName) {
    return CategoryIconData(
      type: CategoryIconType.material,
      materialIcon: iconName,
    );
  }

  /// Create custom icon type
  factory CategoryIconData.custom(String path) {
    return CategoryIconData(
      type: CategoryIconType.custom,
      customIconPath: path,
    );
  }

  /// Whether there is a valid icon
  bool get hasIcon =>
      materialIcon != null ||
      customIconPath != null;

  /// Whether it is a custom icon
  bool get isCustom => type == CategoryIconType.custom;

  /// Whether it is a Material icon
  bool get isMaterial => type == CategoryIconType.material;

  /// Get custom icon file (if it exists)
  /// Note: customIconPath is now a relative path and needs to be resolved to an absolute path
  Future<File?> getCustomIconFile() async {
    if (customIconPath == null) return null;
    final absolutePath = await CustomIconService().resolveIconPath(customIconPath!);
    return File(absolutePath);
  }

  /// Whether the custom icon file exists
  Future<bool> get customIconExists async {
    final file = await getCustomIconFile();
    if (file == null) return false;
    return file.exists();
  }

  /// Convert to database field value
  String get iconTypeValue {
    switch (type) {
      case CategoryIconType.custom:
        return 'custom';
      case CategoryIconType.material:
        return 'material';
    }
  }

  @override
  String toString() {
    return 'CategoryIconData(type: $type, materialIcon: $materialIcon, '
        'customIconPath: $customIconPath)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CategoryIconData &&
        other.type == type &&
        other.materialIcon == materialIcon &&
        other.customIconPath == customIconPath;
  }

  @override
  int get hashCode {
    return Object.hash(type, materialIcon, customIconPath);
  }
}
