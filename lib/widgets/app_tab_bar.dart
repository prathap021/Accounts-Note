import 'package:material_ui/material_ui.dart';

import '../core/theme/responsive.dart';

/// One destination in [AppTabBar].
class AppTab {
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const AppTab({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}

/// The bottom tab bar, in the style of Telegram's: a floating capsule whose
/// selected tab sits on a tinted pill that slides from tab to tab. The selected icon fills in with a small pop, and a tab gives slightly
/// under the finger while pressed.
class AppTabBar extends StatelessWidget {
  final List<AppTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const AppTabBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
  });

  /// Space between the capsule's edge and the selection pill.
  static const _inset = 4.0;

  /// A gentle spring: settles with about 2% overshoot, so the pill lands
  /// with a little life rather than stopping dead.
  static const _spring = Cubic(0.3, 1.25, 0.5, 1.0);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final still = MediaQuery.disableAnimationsOf(context);
    final slide = still ? Duration.zero : const Duration(milliseconds: 420);

    final height = 64.rh;
    final capsule = BorderRadius.circular(height / 2);
    final pill = BorderRadius.circular((height - 2 * _inset) / 2);

    // Its own layer: the pill's slide repaints the bar alone, and scrolling
    // the page never repaints the bar.
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: capsule,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.45 : 0.10),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        // Solid, not frosted: pages stop above the bar, so a blur behind it
        // would only blur the plain background, at a cost on every frame.
        child: ClipRRect(
          borderRadius: capsule,
          child: Container(
            height: height,
            padding: const EdgeInsets.all(_inset),
            decoration: BoxDecoration(
              color: dark
                  ? scheme.surfaceContainerHigh
                  : scheme.surfaceContainerLowest,
              borderRadius: capsule,
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.05),
                width: 0.8,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth / tabs.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: slide,
                      curve: _spring,
                      left: itemWidth * selectedIndex,
                      top: 0,
                      bottom: 0,
                      width: itemWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(
                            alpha: dark ? 0.22 : 0.12,
                          ),
                          borderRadius: pill,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          Expanded(
                            child: _TabItem(
                              tab: tabs[i],
                              selected: i == selectedIndex,
                              animate: !still,
                              onTap: () => onSelected(i),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatefulWidget {
  final AppTab tab;
  final bool selected;
  final bool animate;
  final VoidCallback onTap;

  const _TabItem({
    required this.tab,
    required this.selected,
    required this.animate,
    required this.onTap,
  });

  @override
  State<_TabItem> createState() => _TabItemState();
}

class _TabItemState extends State<_TabItem>
    with SingleTickerProviderStateMixin {
  /// Drives the icon's pop when this tab becomes the selected one. Starts
  /// finished, so nothing pops when the bar first appears.
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  late final Animation<double> _popScale = Tween<double>(
    begin: 0.78,
    end: 1,
  ).animate(CurvedAnimation(parent: _pop, curve: Curves.easeOutBack));

  bool _pressed = false;

  @override
  void didUpdateWidget(covariant _TabItem old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected && widget.animate) {
      _pop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = widget.selected;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    const fade = Duration(milliseconds: 200);

    return Semantics(
      button: true,
      selected: selected,
      label: widget.tab.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.9 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ScaleTransition(
                scale: _popScale,
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: color),
                  duration: fade,
                  builder: (context, value, _) => AnimatedSwitcher(
                    duration: fade,
                    child: Icon(
                      selected ? widget.tab.selectedIcon : widget.tab.icon,
                      key: ValueKey(selected),
                      color: value,
                      size: 24.rr,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: fade,
                  style: (theme.textTheme.labelMedium ?? const TextStyle())
                      .copyWith(
                        fontSize: 11.5,
                        height: 1.1,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: color,
                      ),
                  child: Text(widget.tab.label, maxLines: 1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
