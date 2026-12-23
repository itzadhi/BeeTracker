import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import 'widgets/attachment_viewer.dart';

/// Attachment image preview page
/// Supports swiping left and right to view multiple images, and gesture zooming
/// Supports adding and deleting images
class AttachmentPreviewPage extends StatelessWidget {
  /// Attachment list (used when passed directly)
  final List<TransactionAttachment>? attachments;

  /// Transaction ID (used to load attachments from database or save new attachments)
  final int? transactionId;

  /// Initial display index
  final int initialIndex;

  /// Whether deletion is allowed
  final bool allowDelete;

  /// Whether adding is allowed
  final bool allowAdd;

  /// List of files pending upload (new mode)
  final List<File>? pendingFiles;
  final ValueChanged<List<File>>? onPendingFilesChanged;

  /// Constructor using attachment list
  const AttachmentPreviewPage({
    super.key,
    required List<TransactionAttachment> this.attachments,
    this.initialIndex = 0,
    this.allowDelete = true,
    this.allowAdd = false,
    this.pendingFiles,
    this.onPendingFilesChanged,
    this.transactionId,
  });

  /// Constructor using transaction ID (lazy loads attachments)
  const AttachmentPreviewPage.fromTransaction({
    super.key,
    required int this.transactionId,
    this.initialIndex = 0,
    this.allowDelete = true,
    this.allowAdd = false,
    this.onPendingFilesChanged,
  })  : attachments = null,
        pendingFiles = null;

  @override
  Widget build(BuildContext context) => AttachmentViewerBinding(
      attachments: attachments,
      transactionId: transactionId,
      initialIndex: initialIndex,
      allowDelete: allowDelete,
      allowAdd: allowAdd,
      pendingFiles: pendingFiles,
      onPendingFilesChanged: onPendingFilesChanged);
}
