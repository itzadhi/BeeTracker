import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../data/db.dart';
import '../providers.dart';
import 'system/logger_service.dart';

/// Attachment service
/// Responsible for image selection, compression, storage, and management
class AttachmentService {
  static const int maxAttachments = 9;
  static const int maxWidth = 1920;
  static const int maxHeight = 1920;
  static const int quality = 80;
  static const int thumbnailSize = 200;

  final Ref ref;
  final ImagePicker _picker;

  AttachmentService(this.ref, {ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  /// Get attachment storage directory
  Future<Directory> getAttachmentDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/attachments');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Get thumbnail cache directory
  Future<Directory> getThumbnailDirectory() async {
    final cacheDir = await getTemporaryDirectory();
    final dir = Directory('${cacheDir.path}/attachment_thumbs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

    /// Pick image from gallery
  /// Returns the list of selected image files
  Future<List<File>> pickFromGallery({int maxCount = 9}) async {
    final remaining = maxCount.clamp(0, maxAttachments);
    if (remaining == 0) return [];
    try {
      final keepOriginal =
          await ref.read(attachmentKeepOriginalProvider.future);
      // Android's multiple-image contract requires a limit of at least two.
      if (remaining == 1) {
        final image = await _picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: keepOriginal ? null : maxWidth.toDouble(),
          maxHeight: keepOriginal ? null : maxHeight.toDouble(),
          imageQuality: keepOriginal ? null : quality,
        );
        return image == null ? [] : [File(image.path)];
      }
      final images = await _picker.pickMultiImage(
        maxWidth: keepOriginal ? null : maxWidth.toDouble(),
        maxHeight: keepOriginal ? null : maxHeight.toDouble(),
        imageQuality: keepOriginal ? null : quality,
        limit: remaining,
      );
      // Some vendor pickers ignore the requested limit.
      return images.take(remaining).map((x) => File(x.path)).toList();
    } catch (e) {
      logger.error('AttachmentService', 'Failed to pick image from gallery', e);
      return [];
    }
  }

  /// Take a photo
  Future<File?> takePhoto() async {
    try {
      final keepOriginal =
          await ref.read(attachmentKeepOriginalProvider.future);
      final image = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: keepOriginal ? null : maxWidth.toDouble(),
        maxHeight: keepOriginal ? null : maxHeight.toDouble(),
        imageQuality: keepOriginal ? null : quality,
      );
      return image != null ? File(image.path) : null;
    } catch (e) {
      logger.error('AttachmentService', 'Failed to take photo', e);
      return null;
    }
  }

  /// Save attachment
  ///
  /// Decides whether to compress the incoming image again based on the original image setting, and creates a record in the database.
  ///
  /// [urgent] Urgent mode: skips `FlutterImageCompress`, directly syncs file copy.
  /// Used for iOS background launch scenarios -- `FlutterImageCompress` is a platform channel,
  /// once iOS pushes the app to background, channel calls are frozen, and attachments can never
  /// finish saving. `File.copySync()` is a pure Dart sync call that returns within tens of milliseconds and will not
  /// get stuck on the platform channel. The trade-off is that a single image takes up more space (original is usually 2-3MB, compressed is
  /// 200-500KB), which is generally acceptable for automatic bookkeeping scenarios.
  Future<TransactionAttachment?> saveAttachment({
    required int transactionId,
    required File sourceFile,
    required int index,
    bool urgent = false,
  }) async {
    try {
      final dir = await getAttachmentDirectory();
      final ext = path.extension(sourceFile.path).toLowerCase();
      final finalExt = ext.isEmpty ? '.jpg' : ext;

      // Named by content sha256: reuse the same physical file when multiple transactions/entries use the same image,
      // without copying once per entry (with reference counting at deletion to avoid deleting shared files by mistake).
      final String fileName;
      final File savedFile;
      int? width;
      int? height;
      final Uint8List bytes;
      if (urgent) {
        // Skip compression, sync copy. The only reliable way in iOS background launch state.
        // Also skips _getImageInfo: it goes through ui.instantiateImageCodec which is also a platform
        // channel, and freezes when backgrounded. Leaving width/height as null does not affect main functionality.
        bytes = sourceFile.readAsBytesSync();
        fileName = 'sha_${sha256.convert(bytes)}$finalExt';
        final destPath = '${dir.path}/$fileName';
        savedFile = File(destPath);
        if (!savedFile.existsSync()) {
          sourceFile.copySync(destPath);
        }
      } else {
        final keepOriginal =
            await ref.read(attachmentKeepOriginalProvider.future);
        final File fileToStore;
        if (keepOriginal) {
          fileToStore = sourceFile;
        } else {
          // Compress to temporary file first, then name by the sha256 of the actual saved content (deduplication for identical images).
          final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          final tempPath = '${dir.path}/_tmp_${timestamp}_$index$finalExt';
          final compressedFile = await _compressImage(sourceFile, tempPath);
          if (compressedFile == null) {
            logger.error('AttachmentService', 'Failed to compress image');
            return null;
          }
          fileToStore = compressedFile;
        }
        bytes = await fileToStore.readAsBytes();
        fileName = 'sha_${sha256.convert(bytes)}$finalExt';
        final destPath = '${dir.path}/$fileName';
        if (await File(destPath).exists()) {
          if (!keepOriginal) await fileToStore.delete();
        } else if (keepOriginal) {
          await sourceFile.copy(destPath);
        } else {
          await fileToStore.rename(destPath);
        }
        savedFile = File(destPath);
        final imageInfo = await _getImageInfo(bytes);
        width = imageInfo?.width;
        height = imageInfo?.height;
      }

      // Save to database (Drift FFI, pure Dart, doesn't go through platform channel, unaffected by freezing)
      final repo = ref.read(repositoryProvider);
      final id = await repo.createAttachment(
        transactionId: transactionId,
        fileName: fileName,
        originalName: path.basename(sourceFile.path),
        fileSize: bytes.length,
        width: width,
        height: height,
        sortOrder: index,
      );
      // A simultaneous pull can remove the previous last reference while this
      // link is being created. Once it is committed, restore the original if
      // that cleanup ran between deduplication and insertion.
      if (!savedFile.existsSync()) {
        if (urgent) {
          savedFile.writeAsBytesSync(bytes);
        } else {
          await savedFile.writeAsBytes(bytes);
        }
      }

      logger.info('AttachmentService',
          'Attachment saved successfully${urgent ? "(urgent/sync copy)" : ""}: $fileName');
      return await repo.getAttachmentById(id);
    } catch (e, stackTrace) {
      logger.error('AttachmentService', 'Failed to save attachment', e, stackTrace);
      return null;
    }
  }

  /// Batch save attachments
  Future<List<TransactionAttachment>> saveAttachments({
    required int transactionId,
    required List<File> sourceFiles,
    int startIndex = 0,
  }) async {
    final results = <TransactionAttachment>[];
    for (int i = 0; i < sourceFiles.length; i++) {
      final attachment = await saveAttachment(
        transactionId: transactionId,
        sourceFile: sourceFiles[i],
        index: startIndex + i,
      );
      if (attachment != null) {
        results.add(attachment);
      }
    }
    return results;
  }

  /// Delete attachment
  Future<void> deleteAttachment(int attachmentId) async {
    try {
      final repo = ref.read(repositoryProvider);
      final attachment = await repo.getAttachmentById(attachmentId);

      if (attachment != null) {
        // Delete database record first, then delete physical file by reference count (when multiple entries/times share the same file,
        // delete physical file only when no other rows reference this fileName)
        await repo.deleteAttachment(attachmentId);
        await _deletePhysicalFileIfUnreferenced(attachment.fileName);
        logger.info('AttachmentService', 'Attachment deleted successfully: ${attachment.fileName}');
      }
    } catch (e, stackTrace) {
      logger.error('AttachmentService', 'Failed to delete attachment', e, stackTrace);
    }
  }

  /// Reference-counted physical file deletion: delete physical file + thumbnail only when no other transaction_attachments rows reference this fileName.
  /// Avoids accidental deletion when multiple entries/times share the same image.
  Future<void> _deletePhysicalFileIfUnreferenced(String fileName) async {
    final repo = ref.read(repositoryProvider);
    final refCount = await repo.countAttachmentsByFileName(fileName);
    if (refCount > 0) return; // Other rows still reference it, keep physical file
    final dir = await getAttachmentDirectory();
    final file = File('${dir.path}/$fileName');
    if (await file.exists()) {
      await file.delete();
      logger.debug('AttachmentService', 'Deleted original image: $fileName');
    }
    await _deleteThumbnail(fileName);
  }

  /// Delete physical files by reference count for a group of fileNames (after clearing/deleting a ledger, precisely clean up attachment files associated with that ledger; other ledgers/transactions still referencing the same fileName will not be deleted).
  Future<void> deletePhysicalFilesIfUnreferenced(
      Iterable<String> fileNames) async {
    for (final fileName in fileNames) {
      await _deletePhysicalFileIfUnreferenced(fileName);
    }
  }

  /// Delete all attachments for a transaction
  Future<void> deleteAttachmentsByTransaction(int transactionId) async {
    try {
      final repo = ref.read(repositoryProvider);
      final attachments = await repo.getAttachmentsByTransaction(transactionId);
      final fileNames = attachments.map((a) => a.fileName).toSet();

      // Delete database record first, then delete physical files by reference count one by one
      await repo.deleteAttachmentsByTransaction(transactionId);
      for (final fileName in fileNames) {
        await _deletePhysicalFileIfUnreferenced(fileName);
      }
      logger.info('AttachmentService', 'Deleted all attachments for transaction $transactionId');
    } catch (e, stackTrace) {
      logger.error('AttachmentService', 'Failed to delete transaction attachments', e, stackTrace);
    }
  }

  /// Get attachment file path
  Future<String> getAttachmentPath(String fileName) async {
    final dir = await getAttachmentDirectory();
    return '${dir.path}/$fileName';
  }

  /// Get thumbnail path
  /// If the thumbnail does not exist, it will be automatically generated
  Future<String?> getThumbnailPath(String fileName) async {
    try {
      final thumbDir = await getThumbnailDirectory();
      final thumbName = '${path.basenameWithoutExtension(fileName)}_thumb.jpg';
      final thumbPath = '${thumbDir.path}/$thumbName';

      // If the thumbnail already exists, return it directly
      if (await File(thumbPath).exists()) {
        return thumbPath;
      }

      // Generate thumbnail
      final attachmentDir = await getAttachmentDirectory();
      final sourcePath = '${attachmentDir.path}/$fileName';

      if (!await File(sourcePath).exists()) {
        logger.warning('AttachmentService', 'Original image does not exist: $fileName');
        return null;
      }

      final result = await FlutterImageCompress.compressAndGetFile(
        sourcePath,
        thumbPath,
        minWidth: thumbnailSize,
        minHeight: thumbnailSize,
        quality: 70,
        format: CompressFormat.jpeg,
      );

      if (result != null) {
        logger.debug('AttachmentService', 'Generated thumbnail: $thumbName');
        return thumbPath;
      }

      return null;
    } catch (e) {
      logger.error('AttachmentService', 'Failed to get thumbnail', e);
      return null;
    }
  }

  /// Clean orphaned attachments (image files with no records in the database)
  Future<int> cleanOrphanedAttachments() async {
    try {
      final dir = await getAttachmentDirectory();
      final repo = ref.read(repositoryProvider);

      int deletedCount = 0;
      final files = dir.listSync().whereType<File>();

      for (final file in files) {
        final fileName = path.basename(file.path);
        final exists = await repo.attachmentExistsByFileName(fileName);

        if (!exists) {
          await file.delete();
          await _deleteThumbnail(fileName);
          deletedCount++;
          logger.debug('AttachmentService', 'Cleaned orphaned image: $fileName');
        }
      }

      if (deletedCount > 0) {
        logger.info('AttachmentService', 'Cleaned $deletedCount orphaned images');
      }

      return deletedCount;
    } catch (e, stackTrace) {
      logger.error('AttachmentService', 'Failed to clean orphaned images', e, stackTrace);
      return 0;
    }
  }

  /// Get total size of attachment directory (bytes)
  Future<int> getAttachmentDirectorySize() async {
    try {
      final dir = await getAttachmentDirectory();
      int totalSize = 0;

      final files = dir.listSync(recursive: true).whereType<File>();
      for (final file in files) {
        totalSize += await file.length();
      }

      return totalSize;
    } catch (e) {
      logger.error('AttachmentService', 'Failed to get attachment directory size', e);
      return 0;
    }
  }

  // ============================================
  // Private methods
  // ============================================

  /// Compress image
  Future<File?> _compressImage(File source, String targetPath) async {
    try {
      final result = await FlutterImageCompress.compressAndGetFile(
        source.path,
        targetPath,
        minWidth: maxWidth,
        minHeight: maxHeight,
        quality: quality,
        format: CompressFormat.jpeg,
      );

      if (result != null) {
        return File(result.path);
      }

      // If compression fails, copy original file directly
      await source.copy(targetPath);
      return File(targetPath);
    } catch (e) {
      logger.error('AttachmentService', 'Failed to compress image', e);
      // Try copying directly
      try {
        await source.copy(targetPath);
        return File(targetPath);
      } catch (copyError) {
        logger.error('AttachmentService', 'Failed to copy image as well', copyError);
        return null;
      }
    }
  }

  /// Get image dimension information
  Future<({int width, int height})?> _getImageInfo(Uint8List bytes) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      // Only read dimensions to avoid decoding the entire original image for long screenshots, which would consume a lot of memory.
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);

      return (width: descriptor.width, height: descriptor.height);
    } catch (e) {
      logger.error('AttachmentService', 'Failed to get image dimensions', e);
      return null;
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  /// Delete thumbnail
  Future<void> _deleteThumbnail(String fileName) async {
    try {
      final thumbDir = await getThumbnailDirectory();
      final thumbName = '${path.basenameWithoutExtension(fileName)}_thumb.jpg';
      final thumbFile = File('${thumbDir.path}/$thumbName');

      if (await thumbFile.exists()) {
        await thumbFile.delete();
        logger.debug('AttachmentService', 'Deleted thumbnail: $thumbName');
      }
    } catch (e) {
      logger.error('AttachmentService', 'Failed to delete thumbnail', e);
    }
  }
}

/// AttachmentService Provider
final attachmentServiceProvider = Provider<AttachmentService>((ref) {
  return AttachmentService(ref);
});

/// Transaction attachments list Provider
final transactionAttachmentsProvider =
    StreamProvider.family<List<TransactionAttachment>, int>(
  (ref, transactionId) {
    final repo = ref.watch(repositoryProvider);
    return repo.watchAttachmentsByTransaction(transactionId);
  },
);

/// Attachment list refresh trigger
final attachmentListRefreshProvider = StateProvider<int>((ref) => 0);

/// Transaction attachment count Provider
final attachmentCountProvider = FutureProvider.family<int, int>(
  (ref, transactionId) async {
    ref.watch(attachmentListRefreshProvider);
    final repo = ref.read(repositoryProvider);
    return repo.getAttachmentCountByTransaction(transactionId);
  },
);

/// Batch get transaction attachment count Provider
final attachmentCountsProvider =
    FutureProvider.family<Map<int, int>, List<int>>(
  (ref, transactionIds) async {
    if (transactionIds.isEmpty) return {};
    final repo = ref.read(repositoryProvider);
    return repo.getAttachmentCountsForTransactions(transactionIds);
  },
);
