import 'package:material_ui/material_ui.dart';

/// Central BeeTracker spacing scale and named layout gaps.
/// Use these tokens instead of hardcoded numeric padding/SizedBox literals.
abstract final class BeeSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;

  // Named layout gaps
  static const double screenPadding = md;
  static const double sectionGap = lg;
  static const double cardPadding = md;
  static const double listItemGap = sm;
  static const double iconTextGap = xs;

  static const EdgeInsets screenInsets =
      EdgeInsets.symmetric(horizontal: screenPadding);
  static const EdgeInsets cardInsets = EdgeInsets.all(cardPadding);
}

/// Drop-in semantic spacer widget matching [BeeSpacing].
class BeeGap extends StatelessWidget {
  const BeeGap(this.size, {super.key});

  const BeeGap.xxs({super.key}) : size = BeeSpacing.xxs;
  const BeeGap.xs({super.key}) : size = BeeSpacing.xs;
  const BeeGap.sm({super.key}) : size = BeeSpacing.sm;
  const BeeGap.md({super.key}) : size = BeeSpacing.md;
  const BeeGap.lg({super.key}) : size = BeeSpacing.lg;
  const BeeGap.xl({super.key}) : size = BeeSpacing.xl;

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size);
}
