import 'package:material_ui/material_ui.dart';

/// Shared Wave Tracker brand mark used across headers, posters, and receipts.
class BeeIcon extends StatelessWidget {
  final Color color;
  final double size;

  const BeeIcon({super.key, required this.color, this.size = 256});

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: Image.asset(
        'assets/brand/logo_mark.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => Container(
          width: size,
          height: size,
          color: color.withValues(alpha: 0.14),
          child: Icon(Icons.waves_rounded, size: size * 0.56, color: color),
        ),
      ),
    );
  }
}
