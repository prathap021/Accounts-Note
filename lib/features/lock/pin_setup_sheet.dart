import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import 'lock_screen.dart';

/// Asks for a new PIN twice. Returns it, or null if cancelled.
Future<String?> askNewPin(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _PinPage(
          confirmTwice: true,
          title: 'Choose a 4-digit PIN',
          subtitle: "You'll enter it each time you open Accounts Note.",
        ),
      ),
    );

/// Asks for a PIN once (e.g. the current one before turning the lock off).
Future<String?> askPin(BuildContext context, String title) =>
    Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _PinPage(
          confirmTwice: false,
          title: title,
          subtitle: 'To make sure it is you.',
        ),
      ),
    );

/// A full screen for typing a PIN: a lock badge, the step, and the pad.
class _PinPage extends StatefulWidget {
  const _PinPage({
    required this.confirmTwice,
    required this.title,
    required this.subtitle,
  });

  final bool confirmTwice;
  final String title;
  final String subtitle;

  @override
  State<_PinPage> createState() => _PinPageState();
}

class _PinPageState extends State<_PinPage> {
  String? _first;
  String? _error;
  int _errors = 0;

  void _completed(String pin) {
    if (!widget.confirmTwice) {
      Navigator.pop(context, pin);
      return;
    }
    if (_first == null) {
      setState(() {
        _first = pin;
        _error = null;
      });
    } else if (pin == _first) {
      HapticFeedback.mediumImpact();
      Navigator.pop(context, pin);
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _first = null;
        _error = "The PINs didn't match. Choose one again.";
        _errors++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final confirming = _first != null;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              0,
              AppSpacing.xl,
              AppSpacing.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    confirming ? Icons.lock_rounded : Icons.lock_outline_rounded,
                    color: scheme.primary,
                    size: 32,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (widget.confirmTwice) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Text(
                      confirming ? 'Step 2 of 2' : 'Step 1 of 2',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    confirming ? 'Enter the same PIN again' : widget.title,
                    key: ValueKey(confirming),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  confirming
                      ? 'So we know it was typed the way you meant.'
                      : widget.subtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                // Room for two lines, so the message is never clipped.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                    child: Text(
                      _error ?? '',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                PinPad(errorCount: _errors, onCompleted: _completed),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
