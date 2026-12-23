import 'dart:io';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../services/attachment_export_import_service.dart';
import '../../attachment_preview_page.dart';

/// Original archive service and platform actions; the page composes pure views.
mixin AttachmentTransferActions<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  bool isExporting = false;
  bool isImporting = false;
  int exportProgress = 0;
  int exportTotal = 0;
  int exportAttachmentCount = 0;
  int exportIconCount = 0;
  int importProgress = 0;
  int importTotal = 0;

  /// Preview upcoming exported attachments and custom icons
  Future<void> previewExportAttachments() async {
    final service = ref.read(attachmentExportImportServiceProvider);
    final previewData = await service.getExportPreviewImages();

    if (!mounted) return;

    if (previewData.isEmpty) {
      showBeeToast(context, AppLocalizations.of(context).attachmentExportEmpty);
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AttachmentPreviewPage(
          exportData: previewData,
          title: AppLocalizations.of(context).attachmentExportPreviewTitle,
        ),
      ),
    );
  }

  Future<void> exportAttachmentsAction() async {
    final l10n = AppLocalizations.of(context);
    final service = ref.read(attachmentExportImportServiceProvider);

    // Get the actual existing file count for progress display
    final previewData = await service.getExportPreviewImages();
    final attachmentCount = previewData.attachments.length;
    final iconCount = previewData.customIcons.length;
    final actualFileCount = attachmentCount + iconCount;

    if (!mounted) return;
    setState(() {
      isExporting = true;
      exportProgress = 0;
      exportTotal = actualFileCount; // Use actual file count (attachments + icons)
      exportAttachmentCount = attachmentCount;
      exportIconCount = iconCount;
    });

    final exportPath = await service.exportAttachments(
      onProgress: (current, total) {
        if (mounted) {
          setState(() {
            exportProgress = current;
            exportTotal = total;
          });
        }
      },
    );

    if (!mounted) return;
    setState(() {
      isExporting = false;
    });

    if (!mounted) return;

    if (exportPath != null) {
      showBeeToast(context, l10n.attachmentExportSuccess,
          tone: BeeTone.success);

      // iOS share popup
      if (Platform.isIOS) {
        await SharePlus.instance.share(ShareParams(files: [XFile(exportPath)]));
      } else {
        // Android show save path
        showBeeToast(context, l10n.attachmentExportSavedTo(exportPath),
            tone: BeeTone.success);
      }
    } else {
      // exportPath being null means no content to export
      showBeeToast(context, l10n.attachmentExportEmpty);
    }
  }

  Future<void> selectAttachmentImportFile() async {
    final pickerResult = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gz'],
    );

    if (pickerResult == null || pickerResult.files.isEmpty) return;

    final filePath = pickerResult.files.first.path;
    if (filePath == null) return;

    final service = ref.read(attachmentExportImportServiceProvider);
    final info = await service.previewArchive(filePath);

    if (!mounted) return;

    if (info == null) {
      showBeeToast(context, AppLocalizations.of(context).attachmentImportFailed,
          tone: BeeTone.error);
      return;
    }

    // 显示确认弹窗
    final dialogResult = await showAttachmentImportConfirm(filePath, info);
    if (dialogResult != null) {
      final conflictStrategy = dialogResult['strategy'] as String;
      final shouldPreview = dialogResult['preview'] as bool? ?? false;

      if (shouldPreview) {
        // 显示预览
        await previewArchiveAttachments(filePath);
      } else {
        // 直接导入
        await importArchiveAttachments(filePath, info, conflictStrategy);
      }
    }
  }

  /// Preview attachments and custom icons in the archive
  Future<void> previewArchiveAttachments(String filePath) async {
    final service = ref.read(attachmentExportImportServiceProvider);
    final previewData = await service.getArchivePreviewImages(filePath);

    if (!mounted) return;

    if (previewData.isEmpty) {
      showBeeToast(
          context, AppLocalizations.of(context).attachmentPreviewEmpty);
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AttachmentPreviewPage(
          archiveData: previewData,
          title: AppLocalizations.of(context).attachmentImportPreviewTitle,
        ),
      ),
    );
  }

  Future<void> importArchiveAttachments(
    String filePath,
    AttachmentArchiveInfo info,
    String conflictStrategy,
  ) async {
    final l10n = AppLocalizations.of(context);
    final service = ref.read(attachmentExportImportServiceProvider);

    setState(() {
      isImporting = true;
      importProgress = 0;
      importTotal = info.count;
    });

    final result = await service.importAttachments(
      archivePath: filePath,
      conflictStrategy: conflictStrategy,
      onProgress: (current, total) {
        if (mounted) {
          setState(() {
            importProgress = current;
            importTotal = total;
          });
        }
      },
    );

    if (!mounted) return;
    setState(() {
      isImporting = false;
    });

    if (!mounted) return;

    if (result.success) {
      // Build detailed import result message
      final parts = <String>[];

      // Transaction attachment result
      if (result.imported > 0 ||
          result.skipped > 0 ||
          result.overwritten > 0 ||
          result.failed > 0) {
        parts.add(l10n.attachmentImportResult(
          result.imported,
          result.skipped,
          result.overwritten,
          result.failed,
        ));
      }

      // Avatar import result
      if (result.avatarImported) {
        parts.add('Avatar imported');
      }

      // Custom icon import result
      if (result.customIconsImported > 0 || result.customIconsSkipped > 0) {
        parts.add(
            'Custom icons: imported ${result.customIconsImported}${result.customIconsSkipped > 0 ? ', skipped ${result.customIconsSkipped}' : ''}');
      }

      // If there are no import results, show prompt
      if (parts.isEmpty &&
          !result.avatarImported &&
          result.customIconsImported == 0) {
        parts.add('No content imported');
      }

      showBeeToast(context, parts.join('; '),
          tone: result.failed > 0
              ? BeeTone.warning
              : result.imported == 0 &&
                      !result.avatarImported &&
                      result.customIconsImported == 0
                  ? BeeTone.neutral
                  : BeeTone.success);
    } else {
      showBeeToast(context, result.message ?? l10n.attachmentImportFailed,
          tone: BeeTone.error);
    }
  }

  Future<Map<String, dynamic>?> showAttachmentImportConfirm(
      String filePath, AttachmentArchiveInfo info) {
    final l = AppLocalizations.of(context);
    var overwrite = false;
    return showDialog<Map<String, dynamic>>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: .26),
        builder: (dialog) => StatefulBuilder(
            builder: (dialog, setDraft) => BeeDialog(
                    title: Text(l.attachmentImportTitle),
                    content: BeeArchiveSummary(
                        fileName: filePath.split('/').last,
                        details: [
                          l.attachmentArchiveInfo(
                              info.count,
                              info.exportedAt != null
                                  ? DateFormat('yyyy-MM-dd HH:mm')
                                      .format(info.exportedAt!)
                                  : '-'),
                          if (info.customIconCount > 0)
                            'Custom icons: ${info.customIconCount}',
                          if (info.hasAvatar) 'Contains avatar'
                        ],
                        strategyLabel: l.attachmentImportConflictStrategy,
                        skipLabel: l.attachmentImportConflictSkip,
                        overwriteLabel: l.attachmentImportConflictOverwrite,
                        overwrite: overwrite,
                        onOverwrite: (v) => setDraft(() => overwrite = v)),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialog),
                          child: Text(l.commonCancel)),
                      TextButton(
                          onPressed: () => Navigator.pop(dialog, {
                                'strategy': overwrite
                                    ? AttachmentExportImportService
                                        .conflictOverwrite
                                    : AttachmentExportImportService
                                        .conflictSkip,
                                'preview': true
                              }),
                          child: Text(l.attachmentPreview)),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialog, {
                                'strategy': overwrite
                                    ? AttachmentExportImportService
                                        .conflictOverwrite
                                    : AttachmentExportImportService
                                        .conflictSkip,
                                'preview': false
                              }),
                          child: Text(l.attachmentStartImport))
                    ])));
  }
}
