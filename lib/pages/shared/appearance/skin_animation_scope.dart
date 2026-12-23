import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/theme_providers.dart';

/// Translates the "skin animation switch" into the subtree's `MediaQuery.disableAnimations`.
///
/// Dynamic skins already implement the branch "system reduce motion → stop at static frame"
/// (see `_AnimSkinShell` and `didChangeDependencies` of various skins), and when users manually turn off animations,
/// they want **exactly the same effect**. Therefore, no new parameters are added to skins here, directly reusing that existing
/// branch — not a single line of skin code needs to be changed, and newly added dynamic skins will automatically support it.
///
/// Encloses only the skin subtree: inside it, other than the skin's own CustomPainter, there are no other animations,
/// so it won't accidentally affect page transitions and the like.
///
/// Note that it uses `||` rather than overwriting: when the system has "reduce motion" enabled, regardless of what this switch is set to in the app,
/// it must stop — that is an accessibility setting with higher priority than skin preferences.
class SkinAnimationScope extends ConsumerStatefulWidget {
  const SkinAnimationScope({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SkinAnimationScope> createState() => _SkinAnimationScopeState();
}

class _SkinAnimationScopeState extends ConsumerState<SkinAnimationScope>
    with WidgetsBindingObserver {
  late AppLifecycleState? _lifecycle = WidgetsBinding.instance.lifecycleState;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_lifecycle != state && mounted) setState(() => _lifecycle = state);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(skinAnimationEnabledProvider);
    final mq = MediaQuery.of(context);
    final active =
        (_lifecycle == null || _lifecycle == AppLifecycleState.resumed) &&
            (ModalRoute.isCurrentOf(context) ?? true) &&
            TickerMode.valuesOf(context).enabled;
    return TickerMode(
        enabled: active,
        child: MediaQuery(
            data: mq.copyWith(
                disableAnimations: mq.disableAnimations || !enabled),
            child: widget.child));
  }
}
