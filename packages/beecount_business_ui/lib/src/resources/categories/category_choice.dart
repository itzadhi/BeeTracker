import 'package:material_ui/material_ui.dart';

class BeeCategoryChoice {
  const BeeCategoryChoice(
      {required this.id,
      required this.label,
      required this.icon,
      this.children = const [],
      this.enabled = true,
      this.detail,
      this.inlineDetail});
  final String id, label;
  final Widget icon;
  final List<BeeCategoryChoice> children;
  final bool enabled;
  final String? detail;
  final String? inlineDetail;
}
