import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import '../utils/app_localizations_resolver.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'system/logger_service.dart';

/// Custom icon exception
class CustomIconException implements Exception {
  final String message;
  CustomIconException(this.message);

  @override
  String toString() => message;
}

/// Custom icon service
/// Responsible for custom icon selection, processing, storage, and management
class CustomIconService {
  // Storage specifications
  static const int targetSize = 96; // Storage size
  static const int thumbSize = 48; // Thumbnail size
  static const int quality = 85; // Compression quality
  static const int maxStorageSize = 100 * 1024; // 100KB storage limit

  // Upload limits
  static const int maxUploadSize = 5 * 1024 * 1024; // 5MB upload limit
  static const int maxDimension = 2048; // Maximum edge length
  static const int minDimension = 64; // Minimum edge length

  final ImagePicker _picker = ImagePicker();

  CustomIconService();

  static String? _cachedIconDirPath;

  @visibleForTesting
  static void resetCachedIconDirForTesting() => _cachedIconDirPath = null;

  /// Synchronous icon path resolver once the documents directory has been
  /// resolved at least once. Returns null only before the first resolution.
  static String? resolveIconPathSync(String relativePath) {
    final dirPath = _cachedIconDirPath;
    if (dirPath == null) return null;
    final fileName = path.basename(relativePath);
    return path.join(dirPath, fileName);
  }

  /// Get custom icon storage directory
  Future<Directory> getIconDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/custom_icons');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedIconDirPath = dir.path;
    return dir;
  }

  /// Resolve relative path to absolute path
  ///
  /// [relativePath] - Relative path (e.g.: custom_icons/6_1767927021604.png)
  /// Returns absolute path
  Future<String> resolveIconPath(String relativePath) async {
    final dir = await getIconDirectory();
    final fileName = path.basename(relativePath);
    return path.join(dir.path, fileName);
  }

  /// §7 Decision — Editor pulls Owner custom icon via sha256 cache:
  /// 1. Name cache file by sha256 (`shared_<sha256>.png`), return directly if hit
  /// 2. On miss, caller goes through `provider.downloadAttachment(fileId)` to fetch binary,
  ///    then calls [writeCachedSharedIcon] to land it
  /// Returns cache file path (may not exist, caller should check)
  Future<String> resolveCachedSharedIconPath(String sha256) async {
    final dir = await getIconDirectory();
    return path.join(dir.path, 'shared_$sha256.png');
  }

  /// Land custom icon binary pulled by Editor — named by sha256,
  /// Repeated downloads of the same sha256 will hit local cache (deduplication).
  /// Verify actual sha256 matches expected (prevent MITM), throw [CustomIconException] otherwise.
  Future<String> writeCachedSharedIcon({
    required String expectedSha256,
    required Uint8List bytes,
  }) async {
    final actualHex = sha256.convert(bytes).toString();
    if (actualHex.toLowerCase() != expectedSha256.toLowerCase()) {
      throw CustomIconException(
        'sha256 mismatch: expected=$expectedSha256 actual=$actualHex',
      );
    }
    final cachePath = await resolveCachedSharedIconPath(expectedSha256);
    final file = File(cachePath);
    if (!await file.exists()) {
      await file.writeAsBytes(bytes, flush: true);
    }
    return cachePath;
  }

  /// Pick image from gallery
  Future<File?> pickFromGallery() async {
    try {
      final image = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: maxDimension.toDouble(),
        maxHeight: maxDimension.toDouble(),
      );
      if (image == null) return null;
      return File(image.path);
    } catch (e) {
      logger.error('CustomIconService', 'Failed to pick image from gallery', e);
      return null;
    }
  }

  /// Take a photo
  Future<File?> takePhoto() async {
    try {
      final image = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: maxDimension.toDouble(),
        maxHeight: maxDimension.toDouble(),
      );
      if (image == null) return null;
      return File(image.path);
    } catch (e) {
      logger.error('CustomIconService', 'Failed to take photo', e);
      return null;
    }
  }

  /// Validate image file
  Future<void> validateImage(File file) async {
    // Check if file exists
    if (!await file.exists()) {
      throw CustomIconException(resolveAppLocalizations(null).customIconFileMissing);
    }

    // Check file size
    final fileSize = await file.length();
    if (fileSize > maxUploadSize) {
      throw CustomIconException(
          resolveAppLocalizations(null).customIconFileTooLarge);
    }

    // Check file extension
    final ext = path.extension(file.path).toLowerCase();
    final validExts = ['.jpg', '.jpeg', '.png', '.webp', '.heic', '.heif'];
    if (!validExts.contains(ext)) {
      throw CustomIconException(resolveAppLocalizations(null).customIconUnsupportedFormat);
    }
  }

  /// Save custom icon
  /// Crop image to square, compress, and save
  /// Returns saved relative path (e.g.: custom_icons/6_1767927021604.png)
  Future<String> saveCustomIcon(File sourceFile, int categoryId) async {
    try {
      // 1. Validate file
      await validateImage(sourceFile);

      // 2. Generate filename
      final dir = await getIconDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = '${categoryId}_$timestamp.png';
      final destPath = '${dir.path}/$fileName';

      // 3. Compress and save (square crop)
      final result = await FlutterImageCompress.compressAndGetFile(
        sourceFile.path,
        destPath,
        minWidth: targetSize,
        minHeight: targetSize,
        quality: quality,
        format: CompressFormat.png,
        // Note: flutter_image_compress does not support direct square cropping
        // Compress first here, precise cropping can be done with the image package later
      );

      if (result == null) {
        throw CustomIconException(resolveAppLocalizations(null).customIconCompressFailed);
      }

      // 4. Delete source file (if temporary file)
      if (sourceFile.path.contains('cache') ||
          sourceFile.path.contains('tmp')) {
        try {
          await sourceFile.delete();
        } catch (_) {}
      }

      // 5. Return relative path (for cross-device synchronization)
      final relativePath = 'custom_icons/$fileName';
      logger.info(
          'CustomIconService', 'Custom icon saved: $destPath (Relative path: $relativePath)');

      return relativePath;
    } catch (e) {
      if (e is CustomIconException) rethrow;
      logger.error('CustomIconService', 'Failed to save custom icon', e);
      throw CustomIconException(resolveAppLocalizations(null)
          .customIconSaveFailed(e.toString()));
    }
  }

  /// Delete custom icon
  Future<void> deleteCustomIcon(String iconPath) async {
    try {
      final file = File(iconPath);
      if (await file.exists()) {
        await file.delete();
        logger.info('CustomIconService', 'Custom icon deleted: $iconPath');
      }

      // Delete thumbnail (if it exists)
      final thumbPath = iconPath.replaceAll('.png', '_thumb.png');
      final thumbFile = File(thumbPath);
      if (await thumbFile.exists()) {
        await thumbFile.delete();
      }
    } catch (e) {
      logger.error('CustomIconService', 'Failed to delete custom icon', e);
    }
  }

  /// Get number of icons saved by the user
  Future<int> getIconCount() async {
    final dir = await getIconDirectory();
    if (!await dir.exists()) return 0;

    int count = 0;
    await for (final entity in dir.list()) {
      if (entity is File &&
          entity.path.endsWith('.png') &&
          !entity.path.contains('_thumb')) {
        count++;
      }
    }
    return count;
  }

  /// Clean up unused icons
  /// Pass in the list of icon paths currently in use
  Future<int> cleanupUnusedIcons(List<String> usedPaths) async {
    final dir = await getIconDirectory();
    if (!await dir.exists()) return 0;

    int deletedCount = 0;
    final usedSet = usedPaths.toSet();

    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.png')) {
        if (!usedSet.contains(entity.path)) {
          try {
            await entity.delete();
            deletedCount++;
            logger.info('CustomIconService', 'Cleaned up unused icon: ${entity.path}');
          } catch (e) {
            logger.error('CustomIconService', 'Failed to clean up icon: ${entity.path}', e);
          }
        }
      }
    }

    return deletedCount;
  }

  /// Get storage directory size (bytes)
  Future<int> getStorageSize() async {
    final dir = await getIconDirectory();
    if (!await dir.exists()) return 0;

    int totalSize = 0;
    await for (final entity in dir.list()) {
      if (entity is File) {
        totalSize += await entity.length();
      }
    }
    return totalSize;
  }

  /// Format storage size
  String formatStorageSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
