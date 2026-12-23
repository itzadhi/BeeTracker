import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/ui/ui_scale_service.dart';
import '../services/system/logger_service.dart';

/// Font scale levels: -3 to 4, 8-level adjustment
final fontScaleLevelProvider =
    StateProvider<int>((ref) => 0); // 允许 -3,-2,-1,0,1,2,3,4

/// Custom scaling factor (0.7~1.5)
final customFontScaleProvider = StateProvider<double>((ref) => 1.0);

/// Actual scaling factor: level scaling or custom scaling
final effectiveFontScaleProvider = Provider<double>((ref) {
  final level = ref.watch(fontScaleLevelProvider);
  final customScale = ref.watch(customFontScaleProvider);

  // If custom scale is not 1.0, prioritize using custom scale
  if ((customScale - 1.0).abs() > 0.01) {
    return customScale;
  }

  // Otherwise use level scaling
  switch (level) {
    case -3:
      return 0.80; // Extra small
    case -2:
      return 0.86; // Very small
    case -1:
      return 0.92; // Small
    case 1:
      return 1.08; // Larger
    case 2:
      return 1.16; // Large
    case 3:
      return 1.24; // Very large
    case 4:
      return 1.32; // Extra large
    default:
      return 1.0; // Standard
  }
});

/// UI scaling Provider - based on device adaptation + user preferences
final uiScaleProvider = Provider.family<double, BuildContext>((ref, context) {
  final userScale = ref.watch(effectiveFontScaleProvider);
  return UIScaleService.getFinalScaleFactor(context, userScale);
});

/// UI scaling debug info Provider
final uiScaleDebugProvider =
    Provider.family<Map<String, double>, BuildContext>((ref, context) {
  final userScale = ref.watch(effectiveFontScaleProvider);
  return UIScaleService.getDebugInfo(context, userScale);
});

/// Initialization: read and listen for write-back
final fontScaleInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();

  // Read level settings
  final savedLevel = prefs.getInt('fontScaleLevel');
  if (savedLevel != null) {
    ref.read(fontScaleLevelProvider.notifier).state = savedLevel.clamp(-3, 4);
  }

  // Read custom scaling settings
  final savedCustom = prefs.getDouble('customFontScale');
  if (savedCustom != null) {
    ref.read(customFontScaleProvider.notifier).state =
        savedCustom.clamp(0.7, 1.5);
  }

  // Normalize the coupled state synchronously. The opposite listener must not
  // interpret this internal change as a second user action and reset it again.
  var normalizing = false;
  Future<void>? writes;
  void saveSnapshot() {
    final level = ref.read(fontScaleLevelProvider);
    final custom = ref.read(customFontScaleProvider);
    Future<void> commit() async {
      await prefs.setInt('fontScaleLevel', level);
      await prefs.setDouble('customFontScale', custom);
    }

    writes = (writes?.then((_) => commit()) ?? commit())
        .catchError((Object error, StackTrace stack) {
      logger.error('FontScale', 'Failed to save display scaling', error, stack);
    });
    unawaited(writes);
  }

  ref.listen<int>(fontScaleLevelProvider, (prev, next) {
    if (normalizing) return;
    normalizing = true;
    try {
      ref.read(customFontScaleProvider.notifier).state = 1.0;
    } finally {
      normalizing = false;
    }
    saveSnapshot();
  });

  ref.listen<double>(customFontScaleProvider, (prev, next) {
    if (normalizing) return;
    normalizing = true;
    try {
      if ((next - 1.0).abs() > 0.01) {
        ref.read(fontScaleLevelProvider.notifier).state = 0;
      }
    } finally {
      normalizing = false;
    }
    saveSnapshot();
  });
});
