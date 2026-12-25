import 'package:material_ui/material_ui.dart';

/// Shared app background widget.
/// - Dark theme: renders the tiny 2.4 KB `app_bg_dark.webp` bokeh image once
///   inside a [RepaintBoundary] with a `#0B0705` scrim (opacity 0.72) so text
///   and icons stay above WCAG AA contrast (>= 12:1 for primary white text).
/// - Light theme: renders a clean solid light surface (`#F6F7F8`).
class BeeBrandBackground extends StatelessWidget {
  const BeeBrandBackground({
    super.key,
    required this.child,
  });

  final Widget child;

  static const String darkBgAsset = 'assets/brand/app_bg_dark.webp';
  static const Color darkFallback = Color(0xFF0B0705);
  static const Color lightSurface = Color(0xFFF6F7F8);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (!isDark) {
      return ColoredBox(color: lightSurface, child: child);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        const RepaintBoundary(
          child: ColoredBox(
            color: darkFallback,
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
