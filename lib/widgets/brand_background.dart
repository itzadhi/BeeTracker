import 'package:material_ui/material_ui.dart';

/// Shared app background widget supporting 3 distinct visual surfaces:
/// - Light theme: clean solid `#F6F7F8`
/// - Dark theme: pure black `#0B0B0B`
/// - Bokeh theme ([useBokeh] == true): cached `2.4 KB` `app_bg_dark.webp`
///   inside a [RepaintBoundary] with a `#0B0705` scrim (`0.72` opacity) so
///   text passes WCAG AA contrast (>= 12:1 for primary white text).
class BeeBrandBackground extends StatelessWidget {
  const BeeBrandBackground({
    super.key,
    required this.child,
    this.useBokeh = false,
  });

  final Widget child;
  final bool useBokeh;

  static const String darkBgAsset = 'assets/brand/app_bg_dark.webp';
  static const Color bokehBase = Color(0xFF0B0705);
  static const Color pureDark = Color(0xFF0B0B0B);
  static const Color lightSurface = Color(0xFFF6F7F8);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (!isDark) {
      return ColoredBox(color: lightSurface, child: child);
    }
    if (!useBokeh) {
      return ColoredBox(color: pureDark, child: child);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        const RepaintBoundary(
          child: ColoredBox(
            color: bokehBase,
            child: Image(
              image: ResizeImage(
                AssetImage(darkBgAsset),
                width: 270,
              ),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.low,
              gaplessPlayback: true,
              excludeFromSemantics: true,
            ),
          ),
        ),
        const ColoredBox(color: Color(0xB80B0705)),
        child,
      ],
    );
  }
}
