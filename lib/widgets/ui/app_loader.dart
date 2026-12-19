import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import '../../theme/app_motion.dart';

// 1. Full Screen Page Loader
class AppPageLoader extends StatelessWidget {
  final String? message;
  const AppPageLoader({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Semantics(
          liveRegion: true,
          label: message ?? 'Loading',
          excludeSemantics: true,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: AppMotion.duration(context),
            curve: AppMotion.curve,
            builder: (_, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (MediaQuery.disableAnimationsOf(context))
                const Icon(Icons.hourglass_empty_rounded, size: 36)
              else
                const SizedBox.square(
                    dimension: 36,
                    child: CircularProgressIndicator(strokeWidth: 3)),
              if (message != null) ...[
                const SizedBox(height: 18),
                Text(message!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ]),
          )),
    ))));
  }
}

// 2. Overlay Loader (for saving/submitting)
class AppOverlayLoader extends StatelessWidget {
  const AppOverlayLoader({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withValues(alpha: 0.3), // Dimmed background
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Theme.of(context).shadowColor.withValues(alpha: 0.1),
                blurRadius: 10,
                spreadRadius: 2,
              )
            ],
          ),
          child: MediaQuery.disableAnimationsOf(context)
              ? const Icon(Icons.hourglass_empty_rounded,
                  semanticLabel: 'Loading')
              : const CircularProgressIndicator(semanticsLabel: 'Loading'),
        ),
      ),
    );
  }
}

// 3. Skeleton Loader (Shimmer)
class AppSkeleton extends StatelessWidget {
  final double width;
  final double height;
  final double borderRadius;

  const AppSkeleton({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 8,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Shimmer.fromColors(
      enabled: !MediaQuery.disableAnimationsOf(context),
      baseColor: colors.surfaceContainerHighest,
      highlightColor: colors.surface,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(borderRadius),
        ),
      ),
    );
  }
}

class AppLoader extends AppPageLoader {
  const AppLoader({super.key, super.message});
}
