import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Pull-to-refresh with a haptic tap at the moment the pull is far enough
/// to refresh, so the user feels it start as well as seeing it.
///
/// Use it in place of [RefreshIndicator] so every screen behaves the same.
class AppRefreshIndicator extends StatelessWidget {
  const AppRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.color,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: color,
      onRefresh: () async {
        await HapticFeedback.mediumImpact();
        await onRefresh();
      },
      child: child,
    );
  }
}
