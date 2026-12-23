import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

class BeeIcon extends StatelessWidget {
  final Color color; // Similar to color property in Web
  final double size;

  const BeeIcon({super.key, required this.color, this.size = 256});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final svg = SvgPicture.asset(
      'assets/bee.svg',
      width: size,
      height: size,
      theme: SvgTheme(
        currentColor: color, // Core: simulate CSS currentColor
      ),
    );

    if (!isDark) return svg;

    // Dark mode: add a light circular mask behind the bee icon to make the black border visible
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size * 1.1,
            height: size * 1.1,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.15),
            ),
          ),
          svg,
        ],
      ),
    );
  }
}
