import 'dart:io';
import 'dart:ui' as ui;
import 'package:beetracker/l10n/app_localizations.dart';
import 'package:beetracker/pages/settings/attachment_preview_page.dart';
import 'package:beetracker/pages/settings/attachments/bindings/attachment_library_data.dart';
import 'package:beetracker/services/attachment_export_import_service.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late ExportPreviewData data;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('beecount-library-scroll-');
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
        .drawPaint(ui.Paint()..color = const ui.Color(0xff123456));
    final picture = recorder.endRecording(),
        image = await picture.toImage(40, 120),
        png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    final files = <File>[];
    for (var i = 0; i < 7; i++) {
      files.add(await File('${dir.path}/$i.png')
          .writeAsBytes(png!.buffer.asUint8List()));
    }
    data = ExportPreviewData(
        attachments: files.take(5).toList(),
        customIcons: files.skip(5).toList());
  });
  tearDown(() async {
    PaintingBinding.instance.imageCache.clear();
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Windows may hold mmap/file handles briefly after FileImage eviction.
      }
    }
  });
  testWidgets('从真实文件缩略图开始上滑由外层目录接管，导出预览页面可达', (t) async {
    t.view.physicalSize = const Size(398, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final libraryData = AttachmentLibraryData(exportData: data);
    final items = libraryData.items(0);
    final iconItems = libraryData.items(1);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            theme: beeTheme(),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
                body: SingleChildScrollView(
                    controller: scroll,
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 17),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: 270),
                              BeeAttachmentLibrary(
                                items: items,
                                emptyLabel: '',
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                metadataBuilder: (index) =>
                                    libraryData.metadata(0, index),
                                onOpen: (index) => showAttachmentLibraryItem(
                                    t.element(find.byType(Scaffold)),
                                    libraryData,
                                    0,
                                    index),
                              ),
                              BeeAttachmentLibrary(
                                items: iconItems,
                                emptyLabel: '',
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                metadataBuilder: (index) =>
                                    libraryData.metadata(1, index),
                                onOpen: (index) => showAttachmentLibraryItem(
                                    t.element(find.byType(Scaffold)),
                                    libraryData,
                                    1,
                                    index),
                              ),
                            ])))))));
    await t.pumpAndSettle();
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    final image = find.bySemanticsLabel('1 / 5 · 0.png');
    final center = t.getCenter(image);
    expect(center.dy, lessThan(568));
    await t.dragFrom(center, const Offset(0, -220));
    await t.pumpAndSettle();
    expect(scroll.offset, greaterThan(30));
    expect(t.takeException(), isNull);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            theme: beeTheme(),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AttachmentPreviewPage(
                title: '导出预览', exportData: data))));
    await t.pumpAndSettle();
    expect(find.byType(AttachmentPreviewPage), findsOneWidget);
    expect(find.bySemanticsLabel('1 / 5 · 0.png'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });
}
