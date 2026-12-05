import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/snackbar_helper.dart';
import '../../models/daily_usage.dart';
import '../../models/subscription_plan.dart';
import '../../models/subscription_status.dart';
import '../../providers/settings_provider.dart';
import '../../providers/subscription_provider.dart';

/// The three monthly plans, what the user is on, and how much of today's
/// allowance is left.
class SubscriptionScreen extends ConsumerWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(subscriptionControllerProvider);
    final status = ref.watch(subscriptionStatusProvider);
    final plan = ref.watch(currentPlanProvider);
    final usage = ref.watch(todayUsageProvider);
    final currency = ref.watch(settingsProvider.select((s) => s.currency));
    final controller = ref.read(subscriptionControllerProvider.notifier);

    ref.listen<SubscriptionUiState>(subscriptionControllerProvider, (
      prev,
      next,
    ) {
      final notice = next.notice;
      if (notice == null || identical(notice, prev?.notice)) return;
      if (notice.isError) {
        SnackbarHelper.showError(context, notice.message);
      } else {
        SnackbarHelper.showSuccess(context, notice.message);
      }
    });

    final storeName = Platform.isIOS ? 'App Store' : 'Google Play';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Subscription'),
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/dashboard');
            }
          },
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.sm,
          AppSpacing.gutter,
          AppSpacing.xxl,
        ),
        children: [
          _StatusCard(status: status, plan: plan, usage: usage),
          const SizedBox(height: AppSpacing.xxl),
          const SectionLabel('Plans'),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<BillingPeriod>(
              key: const Key('billing-period'),
              segments: [
                for (final p in BillingPeriod.values)
                  ButtonSegment(
                    value: p,
                    label: Text(
                      p == BillingPeriod.yearly
                          ? 'Yearly · save ${SubscriptionPlan.yearlySaving(currency)}'
                          : p.label,
                    ),
                  ),
              ],
              selected: {ui.period},
              showSelectedIcon: false,
              onSelectionChanged: (s) => controller.selectPeriod(s.first),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!ui.loading && !ui.storeAvailable) ...[
            _Notice(
              icon: Icons.storefront_outlined,
              text:
                  'Purchases are not available on this device. Make sure '
                  "you're signed in to $storeName, then try again.",
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          for (final p in SubscriptionPlan.paid) ...[
            _PlanCard(
              key: Key('plan-${p.name}'),
              plan: p,
              price: ui.priceFor(p, currency: currency),
              period: ui.period,
              saving: ui.period == BillingPeriod.yearly
                  ? ui.yearlySavingFor(p, currency: currency)
                  : null,
              current: plan,
              currentPeriod: SubscriptionPlan.periodOf(status.productId),
              busy: ui.purchasing == p,
              enabled: !ui.busy && !ui.loading,
              onPressed: () => controller.buy(p),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          Text(
            'Free: ${_count(SubscriptionPlan.free.monthlyLimit)} transactions '
            'a month, income or expense in any mix.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                onPressed: ui.busy ? null : controller.restore,
                icon: ui.restoring
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.restore_rounded),
                label: const Text('Restore purchases'),
              ),
              if (status.plan.isPaid && status.platform != null)
                TextButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse(
                      AppLinks.manageSubscription(
                        platform: status.platform!,
                        productId: status.productId,
                      ),
                    ),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: const Text('Manage or cancel'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Plans renew every month or every year, as chosen, until '
            'cancelled. You can cancel at any time in your $storeName '
            'subscriptions; cancel at least 24 hours before the renewal date '
            'to avoid being charged for the next period. Payment is charged '
            "to your $storeName account. Each plan's monthly transactions "
            "are shared out evenly by day, and each day's allowance resets at "
            'midnight; deleting an entry does not give it back.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// 900 → "900", 3000 → "3,000".
String _count(int n) => NumberFormat.decimalPattern().format(n);

/// Each paid plan's own colours: teal, violet and gold, so the three read
/// apart at a glance. The first colour tints, the pair makes the gradient.
({Color tint, List<Color> gradient, IconData icon}) planLook(
  SubscriptionPlan plan,
) => switch (plan) {
  SubscriptionPlan.basic => (
    tint: const Color(0xFF0E9C9E),
    gradient: const [Color(0xFF19B3B5), Color(0xFF0E7577)],
    icon: Icons.bolt_rounded,
  ),
  SubscriptionPlan.standard => (
    tint: const Color(0xFF7C5CFC),
    gradient: const [Color(0xFF8B6CFF), Color(0xFF5B3FD9)],
    icon: Icons.auto_awesome_rounded,
  ),
  SubscriptionPlan.premium => (
    tint: const Color(0xFFE08A00),
    gradient: const [Color(0xFFF7B733), Color(0xFFE0700F)],
    icon: Icons.workspace_premium_rounded,
  ),
  _ => (
    tint: AppColors.primary,
    gradient: const [Color(0xFF169A9C), Color(0xFF094B4D)],
    icon: Icons.person_outline_rounded,
  ),
};

/// The plan the user is on, its state, and today's allowance, on the
/// app's teal hero gradient.
class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.status,
    required this.plan,
    required this.usage,
  });

  final SubscriptionStatus status;
  final SubscriptionPlan plan;
  final DailyUsage usage;

  String _statusLine() {
    final date = status.expiresAt == null
        ? null
        : DateFormat.yMMMd().format(status.expiresAt!);
    if (!status.plan.isPaid) return 'No subscription';
    return switch (status.state) {
      SubscriptionState.active when status.autoRenewing && plan.isPaid =>
        'Renews on $date',
      SubscriptionState.active || SubscriptionState.canceled when plan.isPaid =>
        'Cancelled · ${status.plan.title} until $date',
      SubscriptionState.grace =>
        'Payment problem: update your payment method to keep '
            '${status.plan.title}',
      SubscriptionState.onHold =>
        'On hold: the last payment failed. Free limits apply until it is '
            'fixed.',
      SubscriptionState.paused => 'Paused. Free limits apply until it resumes.',
      _ => '${status.plan.title} ended${date == null ? '' : ' on $date'}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final look = planLook(plan);
    const onHero = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.78);
    final limit = plan.dailyLimit;
    final used = usage.total > limit ? limit : usage.total;
    final share = limit == 0 ? 1.0 : used / limit;

    return Container(
      decoration: BoxDecoration(
        gradient: dark ? AppColors.heroGradientDark : AppColors.heroGradient,
        borderRadius: BorderRadius.circular(AppRadii.card + 6),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: dark ? 0.25 : 0.30),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                ),
                child: Icon(look.icon, color: onHero),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CURRENT PLAN',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: soft,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    Text(
                      plan.title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: onHero,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _statusLine(),
            key: const Key('subscription-status'),
            style: theme.textTheme.bodyMedium?.copyWith(color: soft),
          ),
          const SizedBox(height: AppSpacing.lg),
          // Today's allowance on a frosted panel.
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Today',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: onHero,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '$used of $limit',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: onHero,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  child: LinearProgressIndicator(
                    value: share,
                    minHeight: 8,
                    color: share >= 1 ? const Color(0xFFFFC857) : onHero,
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '${usage.income} income · ${usage.expense} expense',
                  style: theme.textTheme.bodySmall?.copyWith(color: soft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    super.key,
    required this.plan,
    required this.price,
    required this.period,
    required this.saving,
    required this.current,
    required this.currentPeriod,
    required this.busy,
    required this.enabled,
    required this.onPressed,
  });

  final SubscriptionPlan plan;
  final String price;
  final BillingPeriod period;

  /// Yearly only: what it saves over paying monthly.
  final String? saving;
  final SubscriptionPlan current;
  final BillingPeriod currentPeriod;
  final bool busy;
  final bool enabled;
  final VoidCallback onPressed;

  /// The plan most people should look at first.
  static const popular = SubscriptionPlan.standard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final look = planLook(plan);
    final samePlan = plan == current;
    final isCurrent = samePlan && period == currentPeriod;
    final label = isCurrent
        ? 'Current plan'
        : samePlan
        ? 'Switch to ${period.label.toLowerCase()}'
        : plan.isHigherThan(current)
        ? (current.isPaid ? 'Upgrade' : 'Subscribe')
        : 'Switch to ${plan.title}';
    final highlighted = isCurrent || (plan == popular && !current.isPaid);
    final radius = BorderRadius.circular(AppRadii.card + 4);

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: radius,
        border: Border.all(
          color: highlighted
              ? look.tint.withValues(alpha: 0.9)
              : scheme.outlineVariant.withValues(alpha: dark ? 0.6 : 0.8),
          width: highlighted ? 1.6 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: (highlighted ? look.tint : Colors.black).withValues(
              alpha: dark ? 0.18 : (highlighted ? 0.14 : 0.05),
            ),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: look.gradient,
                  ),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(look.icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  plan.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isCurrent)
                _Badge(text: 'Current', color: look.tint)
              else if (plan == popular)
                _Badge(text: 'Most popular', color: look.tint, filled: true),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                price,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              Text(
                ' / ${period.unit}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          // Its own line: beside a yearly price it overflows narrow phones.
          if (saving != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.income.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: Text(
                'Save $saving a year',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: AppColors.income,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _Feature(
            color: look.tint,
            text: '${_count(plan.monthlyLimit)} transactions a month',
          ),
          _Feature(
            color: look.tint,
            text: 'Up to ${_count(plan.dailyLimit)} a day',
          ),
          _Feature(color: look.tint, text: 'Income or expense, in any mix'),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            child: isCurrent
                ? OutlinedButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.check_rounded),
                    label: Text(label),
                  )
                : _GradientButton(
                    colors: look.gradient,
                    enabled: enabled,
                    busy: busy,
                    label: label,
                    onPressed: onPressed,
                  ),
          ),
        ],
      ),
    );
  }
}

/// A plan's call to action, filled with the plan's own gradient.
class _GradientButton extends StatelessWidget {
  const _GradientButton({
    required this.colors,
    required this.enabled,
    required this.busy,
    required this.label,
    required this.onPressed,
  });

  final List<Color> colors;
  final bool enabled;
  final bool busy;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadii.pill);
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: radius,
        ),
        child: FilledButton(
          onPressed: enabled ? onPressed : null,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white,
            shadowColor: Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: radius),
          ),
          child: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(label),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color, this.filled = false});

  final String text;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: filled ? Colors.white : color,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// One line of what a plan includes, with a tick in the plan's colour.
class _Feature extends StatelessWidget {
  const _Feature({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.check_rounded, size: 14, color: color),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      color: AppColors.warning.withValues(alpha: 0.08),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.warning),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
