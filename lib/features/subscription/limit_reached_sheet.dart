import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../models/subscription_plan.dart';
import '../../providers/subscription_provider.dart';

/// Explains that the allowance is used up (the Free plan's entries, or a
/// paid plan's day), and offers the plan that raises it.
Future<void> showEntryLimitReachedSheet(
  BuildContext context,
  EntryLimitReached reached,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _LimitReachedSheet(reached: reached),
  );
}

class _LimitReachedSheet extends StatelessWidget {
  const _LimitReachedSheet({required this.reached});

  final EntryLimitReached reached;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const color = AppColors.warning;
    final best = SubscriptionPlan.premium;
    final canUpgrade = reached.plan != best;
    final free = reached.isFreeAllowance;
    final title = free ? 'Free entries used up' : 'Daily limit reached';
    final body = free
        ? "You've added all ${reached.limit} free entries (income and "
              'expense together). Upgrade to ${best.title} to keep adding, '
              'up to ${best.dailyLimit} a day.'
        : "You've added ${reached.limit} of ${reached.limit} entries "
              'today (income and expense together) on the '
              '${reached.plan.title} plan. '
              '${canUpgrade ? 'Upgrade for up to ${best.dailyLimit} a day, '
                        'or add more tomorrow.' : 'You can add more tomorrow.'}';

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          0,
          AppSpacing.xl,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: const Icon(Icons.hourglass_bottom_rounded, color: color),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (!free) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Your allowance resets at midnight.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            if (canUpgrade)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.workspace_premium_rounded),
                  label: const Text('See plans'),
                  onPressed: () {
                    final router = GoRouter.of(context);
                    Navigator.pop(context);
                    router.push('/subscription');
                  },
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(canUpgrade ? 'Not now' : 'OK'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
