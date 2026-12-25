import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/brand_background.dart';
import '../../widgets/brand_splash_loader.dart';

/// In-app preloading screen using the new BeeTracker white script mark and
/// dark bokeh background. Matches the native splash to avoid any flash.
class SplashPage extends StatelessWidget {
  const SplashPage({super.key, this.loadError = false, this.onRetry});

  final bool loadError;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (!loadError) {
      return const BeeBrandSplashLoader();
    }
    return Scaffold(
      backgroundColor: BeeBrandBackground.bokehBase,
      body: BeeBrandBackground(
        useBokeh: true,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipOval(
                  child: Image.asset(
                    'assets/brand/logo_mark.png',
                    width: 96,
                    height: 96,
                    fit: BoxFit.cover,
                    semanticLabel: 'BeeTracker logo',
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  l.commonError,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: onRetry,
                  child: Text(l.v4RecordingRetry),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Stays on the preloading surface until [appInitStateProvider] is ready.
class AppStartupGate extends ConsumerWidget {
  const AppStartupGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(appInitStateProvider) == AppInitState.ready) return child;
    final initialization = ref.watch(appSplashInitProvider);
    return SplashPage(
      loadError: initialization.hasError,
      onRetry: () => ref.invalidate(appSplashInitProvider),
    );
  }
}
