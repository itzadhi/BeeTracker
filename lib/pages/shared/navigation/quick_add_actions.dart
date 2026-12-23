import 'package:material_ui/material_ui.dart';

/// Fan-out FAB menu item
class SpeedDialAction {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool enabled;
  final String? disabledTooltip;

  const SpeedDialAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.enabled = true,
    this.disabledTooltip,
  });
}
