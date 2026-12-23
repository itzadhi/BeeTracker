# Home Widget Development Guidelines

This document establishes the structure, preview, testing, and acceptance workflow that must be followed when adding and maintaining iOS WidgetKit and Android App Widgets in BeeCount. The goal is to ensure consistent presentation across both platforms and prevent regressions such as "unit tests passing but desktop blank" or "add page missing preview".

## 1. Architecture and Data Flow

BeeCount's desktop home widgets use a unified image approach:

1. The App warms up all 14 variants upon startup completion, ledger switching, and appearance preference changes. When recording transactions or returning to the foreground, installed widgets are updated with priority. Each batch shares a single ledger query result.
2. `WidgetManager` generates PNGs according to the app's language and light/dark preferences. When following the system, English, Simplified Chinese, Traditional Chinese, Korean, Russian, and both light/dark appearances are supported; when a specific language or appearance is specified, only the required combinations are supplemented. Existing images with matching ledger data, color schemes, and card layout versions are reused. When modifying layouts independently, increment the layout version in `widget_render_content.dart` so placed widgets update their images upon first sync.
3. Each variant saves the file path corresponding to preferences, language, and appearance in shared storage using `<imageKey>.appearance.v1`, along with a fallback image for the same batch of data. New data is written to a separate set of files before publishing the manifest; old `imageKey` (including `widgetImage`) continues to point to the current fallback image.
4. WidgetKit selects images based on SwiftUI's `locale` and `colorScheme`. Android updates `RemoteViews` after system language broadcasts; starting with Android 12, the desktop selects light or dark images, while earlier versions select images via night layout resources when reloading layouts on the desktop. System switching does not require starting Flutter. The add page uses built-in samples.
5. During acceptance, check both the generated PNGs and placed desktop widgets. Set app language and theme to follow the system, prepare real data, exit the app, switch system language and light/dark mode respectively, and verify desktop text, amounts, and image hashes. Repeat switching after fixing app preferences to verify fixed items take precedence.

## 2. Checklist for Adding New Components

### Flutter

- Register type, size, image key, iOS kind, and Android provider in `lib/widget/widget_spec.dart`.
- Add reusable data models and queries in `lib/widget/widget_data_service.dart`; query results should be reused within a single update batch.
- Create pure presentation Views in `lib/widget/views/`, without directly accessing the database, Provider, network, or plugins.
- Register data and fingerprints required for drawing in `lib/widget/widget_render_content.dart`, and integrate the real View in `widget_card_builder.dart`. The desktop, app component library, and add pages on both platforms all use this construction entry point.
- Complete ARB text and update generated files through the project's existing localization generation workflow.
- Add component descriptions in `lib/pages/settings/widget_management_page.dart`.

### iOS

- Add or extend `Widget`, `TimelineProvider`, and `EntryView` in `ios/BeeCountWidget/`.
- Register new kinds in `BeeCountWidgetBundle.swift`.
- Snapshots for `placeholder` and `context.isPreview` must use bundle static images in `WidgetPreviewAssets`; do not rely on App Group runtime images.
- Register image key to preview resource name mappings in `WidgetPreviewAssets.swift`.
- Confirm URL Scheme, App Group, supportedFamilies, and Flutter spec are completely consistent.

### Android

- Add `AppWidgetProvider`, Manifest receiver, `RemoteViews` layout, and `appwidget-provider` XML.
- XML must declare `initialLayout`, `previewImage`, `resizeMode`, `widgetCategory`, `description`, and correct minimum sizes.
- Add page previews provide Simplified Chinese, Traditional Chinese, and English resources, each with light and dark sets.
- The shared storage key read by the Provider must be completely consistent with `WidgetSpec.imageKey`.

## 3. Off-Screen Rendering Constraints

`HomeWidget.renderFlutterWidget` uses an independent rendering tree, with a structure approximating:

```text
RenderView
└── Directionality
    └── Column(mainAxisAlignment: center)
        └── Business View
```

Unlike regular layouts in app pages, it must adhere to the following rules:

- View root nodes must have explicit `width` and `height`.
- `CustomPaint` without a child must use `SizedBox.expand`, explicit `size`, or equivalent methods to constrain both width and height simultaneously.
- `DecoratedBox`, `ColoredBox`, etc., without a child must receive width/height constraints; when placed in a `Row`, they usually require `crossAxisAlignment: CrossAxisAlignment.stretch` or `SizedBox.expand`.
- Do not use `Scrollable` which depends on `View.of(context)`; handle content overflow using off-screen safe solutions like `WidgetOverflowClip`.
- Do not depend on the next animation frame, asynchronous loading, network images, or platform channels to complete the first frame drawing.
- Canvases, charts, and progress bars other than text must have dimension assertions; do not solely assert the existence of Widgets or text.

## 4. Add Page Preview Images

Preview images must be generated from real Views and sample data; manual hand-drawing of separate easily-drifting UIs is prohibited.

Supplement fixed examples in `lib/widget/widget_preview.dart`, and register resource names corresponding to Android drawables and iOS `WidgetPreviewAssets` in `test/widget/widget_preview_generator_test.dart`. The generator renders all public sizes across Simplified Chinese, Traditional Chinese, English, and light/dark modes. The medium income/expense glance uses a 364×169 canvas on iOS and a 364×182 canvas on Android.

Run on macOS:

```bash
GEN_WIDGET_PREVIEWS=1 flutter test \
  test/widget/widget_preview_generator_test.dart
```

The generator will write to the Android language-specific and night-restricted drawable directories, as well as `ios/BeeCountWidget/Previews/`. Currently, there are 84 preview images per platform. Before submitting, manually open new PNGs to confirm text, graphics, rounded corners, and dimensions are intact.

## 5. Automated Testing

Each new View must cover at least:

- With data and empty data.
- Light and dark mode.
- Every supported size.
- Text not throwing layout exceptions.
- Using the same `Directionality > Column(center)` harness as `renderFlutterWidget`, asserting all key `RenderBox` widths and heights are greater than 0.

Recommended commands:

```bash
flutter test test/widget --no-pub
flutter analyze <Dart file modified>
flutter build ios --simulator --debug --no-pub
flutter build apk --debug --flavor dev --target-platform android-arm64 --no-pub
```

## 6. Simulator / Real Device Acceptance

iOS and Android must complete the following respectively:

1. Open the system widget addition page, and confirm the name, description, and static preview are correct.
2. Add all newly added sizes to the desktop.
3. Open BeeCount to trigger re-rendering, then return to the desktop to confirm content refreshing.
4. Check data presence, empty data, light mode, dark mode, Simplified Chinese, Traditional Chinese, and English respectively.
5. Check titles, core graphics, numbers, bottom text, and rounded corners for no blanks, cropping, red screens, or stretching.
6. Click components to confirm deep links navigate to expected pages.
7. After modifying a transaction, confirm components can refresh again rather than only showing installation snapshots.

PR descriptions must include previews of add pages on both platforms and actual desktop screenshots. Previews missing on either side, empty core content, or reliance on manual reinstallation to refresh do not meet merge conditions.

## 7. Pre-Submission Self-Check

- [ ] Flutter spec, iOS kind, Android provider, and image key are consistent.
- [ ] Native entry points on both platforms are registered.
- [ ] Light and dark preview images for Simplified Chinese, Traditional Chinese, and English are generated and included in resources.
- [ ] iOS preview uses bundle assets without reading App Group.
- [ ] Android XML configures `previewImage`.
- [ ] All key drawing areas in off-screen harness have width and height greater than 0.
- [ ] Widget unit tests, iOS build, and Android build pass.
- [ ] Desktop widgets on both platforms are actually added and verified for refresh and deep links.
