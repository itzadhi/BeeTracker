library;

import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'src/page_material.dart';
import 'src/surface_scope.dart';
export 'src/line_icon.dart';
export 'src/line_chart.dart';
export 'src/column_chart.dart';
export 'src/compact_tabs.dart';
export 'src/date_range_bar.dart';
export 'src/underline_tabs.dart';
export 'src/hsv_color_picker.dart';
export 'src/foundations.dart';
export 'src/dialogs.dart';
export 'src/controls.dart';
export 'src/code_components.dart';
export 'src/form_components.dart';
export 'src/selection_components.dart';
export 'src/layout_components.dart';
export 'src/page_components.dart';
export 'src/launch_motion.dart';
export 'src/local_sheet.dart';
export 'src/system_bars.dart';
export 'src/page_material.dart';
export 'src/surface_scope.dart';
export 'src/material_controls.dart';
export 'src/motion/typewriter_text.dart';

/// Local v4 surfaces. The app supplies its existing accent and brightness.
@immutable
class BeeCardTheme extends ThemeExtension<BeeCardTheme> {
  const BeeCardTheme(
      {required this.canvas,
      required this.surface,
      required this.soft,
      this.divider = const Color(0xffeceeef),
      this.surfaceBlur = 0});

  factory BeeCardTheme.fromBrightness(Brightness brightness) =>
      brightness == Brightness.dark
          ? const BeeCardTheme(
              canvas: Color(0xff0b0b0b),
              surface: Color(0xff161616),
              soft: Color(0xff1c1c1c),
              divider: Color(0xff242424))
          : const BeeCardTheme(
              canvas: Color(0xfff6f6f9),
              surface: Colors.white,
              soft: Color(0xffeeeef3),
              divider: Color(0xffe4e4ec));

  final Color canvas;
  final Color surface;
  final Color soft;
  final Color divider;

  /// Decoration-only blur for an outer page card; zero creates no filter.
  final double surfaceBlur;

  static BeeCardTheme of(BuildContext context) => ofTheme(Theme.of(context));
  static BeeCardTheme ofTheme(ThemeData theme) =>
      theme.extension<BeeCardTheme>() ??
      BeeCardTheme.fromBrightness(theme.brightness);

  /// Modal content stays opaque even over a translucent page scene.
  Color get overlay => surface.withValues(alpha: 1);

  @override
  BeeCardTheme copyWith(
          {Color? canvas,
          Color? surface,
          Color? soft,
          Color? divider,
          double? surfaceBlur}) =>
      BeeCardTheme(
          canvas: canvas ?? this.canvas,
          surface: surface ?? this.surface,
          soft: soft ?? this.soft,
          divider: divider ?? this.divider,
          surfaceBlur: surfaceBlur ?? this.surfaceBlur);

  @override
  BeeCardTheme lerp(covariant BeeCardTheme? other, double t) => other == null
      ? this
      : BeeCardTheme(
          canvas: Color.lerp(canvas, other.canvas, t)!,
          surface: Color.lerp(surface, other.surface, t)!,
          soft: Color.lerp(soft, other.soft, t)!,
          divider: Color.lerp(divider, other.divider, t)!,
          surfaceBlur: ui.lerpDouble(surfaceBlur, other.surfaceBlur, t)!);
}

class BeeSurface extends StatelessWidget {
  const BeeSurface(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(16),
      this.borderRadius = const BorderRadius.all(Radius.circular(22)),
      this.background});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;

  /// Optional controlled decoration; the content keeps its layout and hit targets.
  final Widget? background;

  @override
  Widget build(BuildContext context) {
    final cards = BeeCardTheme.of(context);
    final ownsBackdrop =
        context.dependOnInheritedWidgetOfExactType<_BeeSurfaceBackdrop>() ==
            null;
    final blur = cards.surfaceBlur;
    final needsBlur = ownsBackdrop &&
        background == null &&
        cards.surface.a < 1 &&
        blur > 0 &&
        ModalRoute.of(context) is! PopupRoute;
    Widget content = Material(
      color: background == null ? cards.surface : Colors.transparent,
      borderRadius: borderRadius,
      clipBehavior: background == null ? Clip.none : Clip.antiAlias,
      child: background == null
          ? Padding(padding: padding, child: child)
          : Stack(children: [
              Positioned.fill(
                  child: IgnorePointer(
                      child: ExcludeSemantics(child: background!))),
              Padding(padding: padding, child: child)
            ]),
    );
    if (needsBlur) {
      content = ClipRRect(
          borderRadius: borderRadius,
          child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: content));
    }
    final scope = BeeSurfaceScope.maybeOf(context);
    return BeeSceneSurface(
        controller: BeeSceneScope.maybeOf(context),
        child: _BeeSurfaceBackdrop(
            child: scope?.wrap(context, content) ?? content));
  }
}

/// Nested surfaces inherit their outer card's already-filtered backdrop.
class _BeeSurfaceBackdrop extends InheritedWidget {
  const _BeeSurfaceBackdrop({required super.child});
  @override
  bool updateShouldNotify(_BeeSurfaceBackdrop oldWidget) => false;
}
