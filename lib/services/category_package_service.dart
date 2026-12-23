import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import '../utils/app_localizations_resolver.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:yaml/yaml.dart';

import '../data/db.dart';
import '../data/repositories/base_repository.dart';
import 'system/logger_service.dart';

/// Category package service
/// Responsible for packaging, importing, and exporting category configurations and custom icons
class CategoryPackageService {
  static const String _tag = 'CategoryPackage';
  static const int _version = 1;

  /// Export category package
  /// Returns zip file path
  static Future<String> exportPackage({
    required BaseRepository repository,
    required String outputPath,
    String? filterKind, // Optional: only export specified type 'expense' or 'income'
  }) async {
    logger.info(_tag, 'Starting category package export, filterKind=$filterKind');

    final archive = Archive();

    // 1. Get all categories
    final allCategories = await repository.getAllCategories();
    List<Category> categories = allCategories;

    // Filter by type
    if (filterKind != null) {
      categories = allCategories.where((c) => c.kind == filterKind).toList();
    }

    // 2. Build category configuration
    final categoryItems = <Map<String, dynamic>>[];
    final customIconFiles = <String>[]; // Custom icon filenames to be packaged

    // Build category ID to name mapping (used to get parent category name)
    final categoryMap = {for (var c in allCategories) c.id: c};

    for (final category in categories) {
      String? parentName;
      if (category.parentId != null && categoryMap.containsKey(category.parentId)) {
        parentName = categoryMap[category.parentId]!.name;
      }

      final item = <String, dynamic>{
        'name': category.name,
        'kind': category.kind,
        'icon': category.icon,
        'sort_order': category.sortOrder,
        'level': category.level,
        'icon_type': category.iconType,
      };

      if (parentName != null) {
        item['parent_name'] = parentName;
      }

      if (category.customIconPath != null && category.customIconPath!.isNotEmpty) {
        item['custom_icon_path'] = category.customIconPath;
        // Extract filename
        final fileName = path.basename(category.customIconPath!);
        if (!customIconFiles.contains(fileName)) {
          customIconFiles.add(fileName);
        }
      }

      if (category.communityIconId != null && category.communityIconId!.isNotEmpty) {
        item['community_icon_id'] = category.communityIconId;
      }

      categoryItems.add(item);
    }

    // 3. Generate YAML configuration
    final config = {
      'version': _version,
      'exported_at': DateTime.now().toIso8601String(),
      'categories': categoryItems,
    };

    final yamlContent = _toYaml(config);
    final yamlBytes = utf8.encode(yamlContent);
    archive.addFile(ArchiveFile('categories.yaml', yamlBytes.length, yamlBytes));

    logger.info(_tag, 'Added config file: ${categories.length} categories');

    // 4. Add custom icon files
    if (customIconFiles.isNotEmpty) {
      final appDir = await getApplicationDocumentsDirectory();
      final iconDir = Directory('${appDir.path}/custom_icons');

      for (final fileName in customIconFiles) {
        final file = File('${iconDir.path}/$fileName');
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          archive.addFile(ArchiveFile('custom_icons/$fileName', bytes.length, bytes));
          logger.debug(_tag, 'Added icon: $fileName');
        } else {
          logger.warning(_tag, 'Icon file not found: $fileName');
        }
      }

      logger.info(_tag, 'Added ${customIconFiles.length} custom icons');
    }

    // 5. Compress and save
    final zipData = ZipEncoder().encode(archive);
    if (zipData == null) {
      throw Exception(resolveAppLocalizations(null).categoryPackageCompressFailed);
    }

    final outputFile = File(outputPath);
    await outputFile.writeAsBytes(zipData);

    logger.info(_tag, 'Category package exported: $outputPath');
    return outputPath;
  }

  /// Import category package
  /// [mode]: 'merge' (keep existing), 'replace' (clear unused)
  static Future<CategoryImportResult> importPackage({
    required String filePath,
    required BaseRepository repository,
    required String mode,
  }) async {
    logger.info(_tag, 'Starting category package import: $filePath, mode=$mode');

    final file = File(filePath);
    if (!await file.exists()) {
      throw Exception(resolveAppLocalizations(null).categoryPackageFileMissing);
    }

    final bytes = await file.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    // 1. Read configuration file
    final configFile = archive.findFile('categories.yaml');
    if (configFile == null) {
      throw Exception(resolveAppLocalizations(null).categoryPackageMissingYaml);
    }

    final yamlContent = utf8.decode(configFile.content as List<int>);
    final config = loadYaml(yamlContent);

    if (config is! Map) {
      throw Exception(resolveAppLocalizations(null).categoryPackageInvalidFormat);
    }

    final version = config['version'] as int? ?? 1;
    logger.debug(_tag, 'Config version: $version');

    final categoriesData = config['categories'] as List?;
    if (categoriesData == null || categoriesData.isEmpty) {
      return CategoryImportResult(imported: 0, skipped: 0, iconsImported: 0);
    }

    // 2. Extract custom icons to temporary directory
    final tempDir = await getTemporaryDirectory();
    final extractDir = Directory('${tempDir.path}/category_import_${DateTime.now().millisecondsSinceEpoch}');
    await extractDir.create(recursive: true);

    final iconMapping = <String, String>{}; // Old path -> New path

    for (final entry in archive) {
      if (entry.name.startsWith('custom_icons/') && !entry.isFile) continue;
      if (entry.name.startsWith('custom_icons/') && entry.isFile) {
        final fileName = path.basename(entry.name);
        final extractPath = '${extractDir.path}/$fileName';
        final extractFile = File(extractPath);
        await extractFile.writeAsBytes(entry.content as List<int>);
        iconMapping[entry.name] = extractPath;
      }
    }

    logger.info(_tag, 'Extracted ${iconMapping.length} icons to temp directory');

    // 3. Get existing categories
    final existingCategories = await repository.getAllCategories();
    // Deduplicate by (name, kind), allowing same name across kinds (income 'red packet' + expense 'red packet')
    final existingKeys = existingCategories
        .map((c) => '${c.name.toLowerCase()}|${c.kind}')
        .toSet();

    // 4. Process icon files: copy to official directory
    final appDir = await getApplicationDocumentsDirectory();
    final iconDir = Directory('${appDir.path}/custom_icons');
    if (!await iconDir.exists()) {
      await iconDir.create(recursive: true);
    }

    final newIconMapping = <String, String>{}; // Original path -> New path
    int iconsImported = 0;

    for (final entry in iconMapping.entries) {
      final oldPath = entry.key; // custom_icons/xxx.png
      final tempPath = entry.value;
      final oldFileName = path.basename(oldPath);

      // Generate new filename (to avoid conflicts)
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final ext = path.extension(oldFileName);
      final newFileName = 'imported_${timestamp}_$iconsImported$ext';
      final newPath = '${iconDir.path}/$newFileName';

      await File(tempPath).copy(newPath);
      newIconMapping[oldPath] = 'custom_icons/$newFileName';
      iconsImported++;
    }

    logger.info(_tag, 'Imported $iconsImported icons');

    // 5. Import categories
    int imported = 0;
    int skipped = 0;

    // Separate level 1 and level 2 categories
    final level1Items = <Map<String, dynamic>>[];
    final level2Items = <Map<String, dynamic>>[];

    for (final item in categoriesData) {
      final map = Map<String, dynamic>.from(item as Map);
      final level = map['level'] as int? ?? 1;
      if (level == 1 || map['parent_name'] == null) {
        level1Items.add(map);
      } else {
        level2Items.add(map);
      }
    }

    // Import level 1 categories
    for (final item in level1Items) {
      final name = item['name'] as String;
      final kind = item['kind'] as String? ?? 'expense';
      if (existingKeys.contains('${name.toLowerCase()}|$kind')) {
        skipped++;
        continue;
      }

      String? customIconPath = item['custom_icon_path'] as String?;
      if (customIconPath != null && newIconMapping.containsKey(customIconPath)) {
        customIconPath = newIconMapping[customIconPath];
      }

      await repository.insertCategory(CategoriesCompanion.insert(
        name: name,
        kind: kind,
        icon: Value(item['icon'] as String?),
        sortOrder: Value(item['sort_order'] as int? ?? 0),
        parentId: const Value(null),
        level: const Value(1),
        iconType: Value(item['icon_type'] as String? ?? 'material'),
        customIconPath: Value(customIconPath),
        communityIconId: Value(item['community_icon_id'] as String?),
      ));
      imported++;
      existingKeys.add('${name.toLowerCase()}|$kind');
    }

    // Re-fetch category list (including newly imported ones)
    final updatedCategories = await repository.getAllCategories();
    final keyToId = {
      for (var c in updatedCategories) '${c.name.toLowerCase()}|${c.kind}': c.id
    };

    // Import level 2 categories
    for (final item in level2Items) {
      final name = item['name'] as String;
      final kind = item['kind'] as String? ?? 'expense';
      if (existingKeys.contains('${name.toLowerCase()}|$kind')) {
        skipped++;
        continue;
      }

      // Parent and subcategory share the same kind; lookup parent ID by (parentName, kind)
      final parentName = item['parent_name'] as String?;
      final parentId =
          parentName != null ? keyToId['${parentName.toLowerCase()}|$kind'] : null;

      if (parentId == null) {
        logger.warning(_tag, 'Parent category not found: $parentName, skipping $name');
        skipped++;
        continue;
      }

      String? customIconPath = item['custom_icon_path'] as String?;
      if (customIconPath != null && newIconMapping.containsKey(customIconPath)) {
        customIconPath = newIconMapping[customIconPath];
      }

      await repository.insertCategory(CategoriesCompanion.insert(
        name: name,
        kind: kind,
        icon: Value(item['icon'] as String?),
        sortOrder: Value(item['sort_order'] as int? ?? 0),
        parentId: Value(parentId),
        level: const Value(2),
        iconType: Value(item['icon_type'] as String? ?? 'material'),
        customIconPath: Value(customIconPath),
        communityIconId: Value(item['community_icon_id'] as String?),
      ));
      imported++;
      existingKeys.add('${name.toLowerCase()}|$kind');
    }

    // 6. Clean up temporary directory
    try {
      await extractDir.delete(recursive: true);
    } catch (e) {
      logger.warning(_tag, 'Failed to clean up temporary directory: $e');
    }

    logger.info(_tag, 'Import completed: imported=$imported, skipped=$skipped, icons=$iconsImported');

    return CategoryImportResult(
      imported: imported,
      skipped: skipped,
      iconsImported: iconsImported,
    );
  }

  /// Convert Map to YAML string
  static String _toYaml(Map<String, dynamic> data) {
    final buffer = StringBuffer();
    buffer.writeln('# BeeCount Category Package');
    buffer.writeln('# Exported at: ${data['exported_at']}');
    buffer.writeln();
    buffer.writeln('version: ${data['version']}');
    buffer.writeln('exported_at: "${data['exported_at']}"');
    buffer.writeln();
    buffer.writeln('categories:');

    final categories = data['categories'] as List<Map<String, dynamic>>;
    for (final cat in categories) {
      buffer.writeln('  - name: "${cat['name']}"');
      buffer.writeln('    kind: "${cat['kind']}"');
      if (cat['icon'] != null) {
        buffer.writeln('    icon: "${cat['icon']}"');
      }
      buffer.writeln('    sort_order: ${cat['sort_order']}');
      buffer.writeln('    level: ${cat['level']}');
      buffer.writeln('    icon_type: "${cat['icon_type']}"');
      if (cat['parent_name'] != null) {
        buffer.writeln('    parent_name: "${cat['parent_name']}"');
      }
      if (cat['custom_icon_path'] != null) {
        buffer.writeln('    custom_icon_path: "${cat['custom_icon_path']}"');
      }
      if (cat['community_icon_id'] != null) {
        buffer.writeln('    community_icon_id: "${cat['community_icon_id']}"');
      }
    }

    return buffer.toString();
  }
}

/// Category import result
class CategoryImportResult {
  final int imported;
  final int skipped;
  final int iconsImported;

  CategoryImportResult({
    required this.imported,
    required this.skipped,
    required this.iconsImported,
  });
}
