import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'brand_background.dart';

/// First-frame in-app preloading screen matching the Android 12+ dark splash.
/// Respects reduced-motion preferences and shows a thin progress bar only if
/// loading exceeds 400 ms.
class BeeBrandSplashLoader extends StatefulWidget {
  const BeeBrandSplashLoader({
    super.key,
    this.progressDelay = const Duration(milliseconds: 400),
  });

  final Duration progressDelay;

  @override
  State<BeeBrandSplashLoader> createState() => _BeeBrandSplashLoaderState();
}

class _BeeBrandSplashLoaderState extends State<BeeBrandSplashLoader>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  Timer? _timer;
  bool _showProgress = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _timer = Timer(widget.progressDelay, () {
      if (mounted) setState(() => _showProgress = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final logo = ClipOval(
      child: Image.asset(
        'assets/brand/logo_mark.png',
        width: 108,
        height: 108,
        fit: BoxFit.cover,
        semanticLabel: 'BeeTracker logo',
      ),
    );

    return Scaffold(
      backgroundColor: BeeBrandBackground.bokehBase,
      body: BeeBrandBackground(
        useBokeh: true,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              reduceMotion || _ctrl == null
                  ? logo
                  : FadeTransition(
                      opacity: Tween<double>(begin: 0.72, end: 1.0).animate(
                        CurvedAnimation(
                          parent: _ctrl!,
                          curve: Curves.easeInOut,
                        ),
                      ),
                      child: logo,
                    ),
              const SizedBox(height: 28),
              SizedBox(
                width: 120,
                height: 3,
                child: _showProgress
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: const LinearProgressIndicator(
                          backgroundColor: Color(0x33FFFFFF),
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Color(0xFFFFFFFF)),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
