import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../utils/image_file_info.dart';

/// Image attachments and AI recognition images are managed separately to avoid losing original image quality due to recognition compression.
class BillingImageFiles {
  final File attachment;
  final File recognition;
  final Directory? _temporaryDirectory;

  const BillingImageFiles(this.attachment, this.recognition,
      [this._temporaryDirectory]);

  Future<void> dispose() async {
    final directory = _temporaryDirectory;
    if (directory != null && await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}

class BillingImageService {
  static const maxDimension = 1920;
  static const quality = 85;

  final ImagePicker _picker;
  final Future<Directory> Function() _getTemporaryDirectory;

  BillingImageService({
    ImagePicker? picker,
    Future<Directory> Function()? temporaryDirectory,
  })  : _picker = picker ?? ImagePicker(),
        _getTemporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  Future<File?> pickImage(ImageSource source,
      {required bool keepOriginal}) async {
    final image = await _picker.pickImage(
      source: source,
      maxWidth: keepOriginal ? null : maxDimension.toDouble(),
      maxHeight: keepOriginal ? null : maxDimension.toDouble(),
      imageQuality: keepOriginal ? null : quality,
    );
    return image == null ? null : File(image.path);
  }

  Future<BillingImageFiles> prepare(File file,
      {required bool keepOriginal}) async {
    if (!keepOriginal) return BillingImageFiles(file, file);

    final info = await ImageFileInfo.fromFile(file);
    final width = info.width;
    final height = info.height;
    if (width == null || height == null) {
      throw const FormatException('Unable to read recognition image dimensions');
    }
    final scale = math.min(1.0, maxDimension / math.max(width, height));
    final targetWidth = math.max(1, (width * scale).floor());
    final targetHeight = math.max(1, (height * scale).floor());

    final parent = await _getTemporaryDirectory();
    final directory = await parent.createTemp('billing-image-');
    ui.Codec? codec;
    ui.Image? image;
    try {
      // Decode based on the longest side limit first. The compression plugin's minWidth/minHeight are not the maximum sizes,
      // and passing 1920 directly would still leave narrow/long screenshots with excessive height.
      codec = await ui.instantiateImageCodec(
        await file.readAsBytes(),
        targetWidth: targetWidth,
        targetHeight: targetHeight,
        allowUpscaling: false,
      );
      image = (await codec.getNextFrame()).image;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('Unable to generate recognition image');
      final compressed = await FlutterImageCompress.compressWithList(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        minWidth: targetWidth,
        minHeight: targetHeight,
        quality: quality,
      );
      if (compressed.isEmpty) throw StateError('Recognition image compression failed');
      final recognition = await File('${directory.path}/recognition.jpg')
          .writeAsBytes(compressed);
      return BillingImageFiles(file, recognition, directory);
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }
}
