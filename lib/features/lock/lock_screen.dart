import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../providers/app_lock_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_logo.dart';

/// Puts the lock screen over the whole app while it is locked, and locks it
/// again after a while in the background. Only for a signed-in user: the
/// sign-in screen needs no lock.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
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
    final lock = ref.read(appLockProvider.notifier);
    if (state == AppLifecycleState.paused) lock.appBackgrounded();
    if (state == AppLifecycleState.resumed) lock.appResumed();
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(appLockProvider.select((s) => s.locked));
    final signedIn = ref.watch(currentUidProvider) != null;
    return Stack(
      children: [
        widget.child,
        // The gate sits above the app's router, so the lock screen gets a
        // navigator of its own for the "Forgot PIN?" dialog.
        if (locked && signedIn)
          Positioned.fill(
            child: HeroControllerScope.none(
              child: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => const LockScreen(),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String? _error;
  Timer? _tick;
  int _pinKey = 0;

  @override
  void initState() {
    super.initState();
    // Offer the fingerprint straight away when it is turned on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(appLockProvider).biometrics) {
        ref.read(appLockProvider.notifier).unlockWithBiometrics();
      }
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ref.read(appLockProvider).lockedOutUntil != null) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _submit(String pin) {
    final ok = ref.read(appLockProvider.notifier).unlock(pin);
    if (ok) return;
    HapticFeedback.heavyImpact();
    final s = ref.read(appLockProvider);
    setState(() {
      _pinKey++;
      _error = s.lockedOutUntil != null
          ? null
          : 'Wrong PIN. ${AppLockNotifier.maxFailures - s.failures} '
                '${AppLockNotifier.maxFailures - s.failures == 1 ? 'try' : 'tries'} '
                'left before a short wait.';
    });
  }

  Future<void> _forgot() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Forgot your PIN?'),
        content: const Text(
          'Sign out, then sign in again to prove it is you. The PIN is '
          'turned off; your data stays safe in the cloud and comes back '
          'when you sign in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(appLockProvider.notifier).disable();
    await ref.read(authActionsProvider.notifier).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appLockProvider);
    final theme = Theme.of(context);
    final until = s.lockedOutUntil;
    final waiting = until != null && DateTime.now().isBefore(until);
    final secondsLeft = waiting
        ? until.difference(DateTime.now()).inSeconds + 1
        : 0;

    return Material(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppLogo(size: 60),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Enter your PIN',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Accounts Note is locked',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                // Room for two lines, so a longer message is never clipped.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                    child: Text(
                      waiting
                          ? 'Too many tries. Try again in $secondsLeft s.'
                          : _error ?? '',
                      key: const Key('lock-message'),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                PinPad(
                  errorCount: _pinKey,
                  enabled: !waiting,
                  onCompleted: _submit,
                  onBiometrics: s.biometrics
                      ? () => ref
                            .read(appLockProvider.notifier)
                            .unlockWithBiometrics()
                      : null,
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton(
                  onPressed: _forgot,
                  child: const Text('Forgot PIN?'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Four dots and a round-key number pad. Calls [onCompleted] with the fourth
/// digit, then clears itself for the next try.
///
/// Raise [errorCount] to report a wrong PIN: the dots shake and flash red.
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.onCompleted,
    this.onBiometrics,
    this.enabled = true,
    this.errorCount = 0,
  });

  final ValueChanged<String> onCompleted;
  final VoidCallback? onBiometrics;
  final bool enabled;
  final int errorCount;

  static const length = 4;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  String _pin = '';

  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  @override
  void didUpdateWidget(covariant PinPad old) {
    super.didUpdateWidget(old);
    if (widget.errorCount != old.errorCount) {
      setState(() => _pin = '');
      _shake.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _press(String digit) {
    if (!widget.enabled || _pin.length >= PinPad.length) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += digit);
    if (_pin.length == PinPad.length) {
      final pin = _pin;
      // A beat to show the last dot fill before moving on.
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        widget.onCompleted(pin);
        if (mounted) setState(() => _pin = '');
      });
    }
  }

  void _back() {
    if (_pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  static const _letters = {
    '2': 'ABC',
    '3': 'DEF',
    '4': 'GHI',
    '5': 'JKL',
    '6': 'MNO',
    '7': 'PQRS',
    '8': 'TUV',
    '9': 'WXYZ',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final keyColor = dark
        ? scheme.surfaceContainerHigh
        : scheme.primary.withValues(alpha: 0.07);
    // Smaller keys on short screens, so the whole pad and the buttons around
    // it fit without scrolling.
    final short = MediaQuery.sizeOf(context).height < 720;
    final size = short ? 62.0 : 74.0;
    final rowGap = short ? 10.0 : 14.0;

    Widget digitKey(String d) => _RoundKey(
      key: Key('pin-$d'),
      size: size,
      color: keyColor,
      onTap: widget.enabled ? () => _press(d) : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            d,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.1,
            ),
          ),
          SizedBox(
            height: 13,
            child: Text(
              _letters[d] ?? '',
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 9.5,
                letterSpacing: 1.6,
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );

    Widget row(List<Widget> keys) => Padding(
      padding: EdgeInsets.only(bottom: rowGap),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < keys.length; i++) ...[
            if (i > 0) const SizedBox(width: 22),
            keys[i],
          ],
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _shake,
          builder: (context, child) {
            final t = _shake.value;
            final dx = _shake.isAnimating
                ? math.sin(t * math.pi * 6) * 14 * (1 - t)
                : 0.0;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: Semantics(
            label: '${_pin.length} of ${PinPad.length} digits entered',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < PinPad.length; i++)
                  AnimatedBuilder(
                    animation: _shake,
                    builder: (context, _) {
                      final filled = i < _pin.length;
                      final error = _shake.isAnimating;
                      final color = error ? scheme.error : scheme.primary;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutBack,
                        margin: const EdgeInsets.symmetric(horizontal: 11),
                        width: filled ? 18 : 15,
                        height: filled ? 18 : 15,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled || error ? color : Colors.transparent,
                          border: Border.all(
                            color: filled || error
                                ? color
                                : scheme.onSurfaceVariant.withValues(
                                    alpha: 0.5,
                                  ),
                            width: 2,
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
        SizedBox(height: short ? AppSpacing.lg : AppSpacing.xxl),
        AnimatedOpacity(
          opacity: widget.enabled ? 1 : 0.4,
          duration: const Duration(milliseconds: 200),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              row([digitKey('1'), digitKey('2'), digitKey('3')]),
              row([digitKey('4'), digitKey('5'), digitKey('6')]),
              row([digitKey('7'), digitKey('8'), digitKey('9')]),
              row([
                widget.onBiometrics == null
                    ? SizedBox(width: size, height: size)
                    : _RoundKey(
                        key: const Key('pin-fingerprint'),
                        size: size,
                        tooltip: 'Use fingerprint',
                        onTap: widget.enabled ? widget.onBiometrics : null,
                        child: Icon(
                          Icons.fingerprint_rounded,
                          size: 34,
                          color: scheme.primary,
                        ),
                      ),
                digitKey('0'),
                _RoundKey(
                  key: const Key('pin-back'),
                  size: size,
                  tooltip: 'Delete',
                  onTap: widget.enabled ? _back : null,
                  onLongPress: widget.enabled
                      ? () => setState(() => _pin = '')
                      : null,
                  child: Icon(
                    Icons.backspace_outlined,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

/// A round keypad key: tinted when it carries a digit, clear for the icons.
class _RoundKey extends StatelessWidget {
  const _RoundKey({
    super.key,
    required this.size,
    required this.child,
    this.color = Colors.transparent,
    this.onTap,
    this.onLongPress,
    this.tooltip,
  });

  final double size;
  final Widget child;
  final Color color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final key = SizedBox(
      width: size,
      height: size,
      child: Material(
        color: color,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Center(child: child),
        ),
      ),
    );
    return tooltip == null ? key : Tooltip(message: tooltip!, child: key);
  }
}
