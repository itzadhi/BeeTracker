import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';

/// Lightweight 60fps pulsing indicator for BeeTracker loading states.
class BeePulseLoader extends StatefulWidget {
  const BeePulseLoader({super.key, this.label, this.size = 36});

  final String? label;
  final double size;

  @override
  State<BeePulseLoader> createState() => _BeePulseLoaderState();
}

class _BeePulseLoaderState extends State<BeePulseLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final scale = 0.85 + (_ctrl.value * 0.25);
            final alpha = 0.35 + (_ctrl.value * 0.65);
            return Transform.scale(
              scale: scale,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.accentGreen.withValues(alpha: alpha * 0.22),
                  border: Border.all(
                    color: colors.accentGreen.withValues(alpha: alpha),
                    width: 2.2,
                  ),
                ),
                child: Center(
                  child: Container(
                    width: widget.size * 0.34,
                    height: widget.size * 0.34,
                    decoration: BoxDecoration(
                      color: colors.accentGreen,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        if (widget.label != null) ...[
          const SizedBox(height: 12),
          Text(
            widget.label!,
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ],
      ],
    );
  }
}

/// Animated skeleton placeholder card that matches theme surface tokens.
class BeeSkeletonBox extends StatefulWidget {
  const BeeSkeletonBox({
    super.key,
    required this.height,
    this.width = double.infinity,
    this.radius = AppTokens.radiusMd,
  });

  final double height;
  final double width;
  final double radius;

  @override
  State<BeeSkeletonBox> createState() => _BeeSkeletonBoxState();
}

class _BeeSkeletonBoxState extends State<BeeSkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(colors.card, colors.raised, _ctrl.value),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
      },
    );
  }
}
