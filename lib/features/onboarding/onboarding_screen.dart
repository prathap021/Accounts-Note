import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/app_logo.dart';
import 'currency_setup_dialog.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  static const _pageCount = 4;
  static const _lastPage = _pageCount - 1;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _finishOnboarding() async {
    // First run: settle the currency before anything is logged in it.
    await chooseStartingCurrency(context, ref);
    if (!mounted) return;
    await ref.read(settingsProvider.notifier).setHasSeenOnboarding(true);
    if (!mounted) return;
    context.go('/login');
  }

  void _next() {
    if (_currentPage < _lastPage) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _finishOnboarding();
    }
  }

  /// Skips the tour, not the privacy page: that is still acknowledged.
  void _skip() {
    _pageController.animateToPage(
      _lastPage,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SoftMeshBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _pageController,
                  onPageChanged: (index) => setState(() => _currentPage = index),
                  children: const [
                    _IntroPage(),
                    _TourPage(
                      icon: Icons.add_circle_outline_rounded,
                      title: 'Record every\nentry',
                      intro:
                          'Tap Add to log income or an expense, with a category and a note.',
                      rows: [
                        _FeatureRow(
                          icon: Icons.swipe_left_rounded,
                          title: 'Edit, delete, undo',
                          description:
                              'Swipe an entry left in Activity to delete it. Undo brings it back.',
                        ),
                        _FeatureRow(
                          icon: Icons.account_balance_wallet_outlined,
                          title: 'Accounts and cards',
                          description:
                              'Track cash, bank accounts and credit cards, and move money between them.',
                        ),
                        _FeatureRow(
                          icon: Icons.cloud_off_rounded,
                          title: 'Works offline',
                          description:
                              'Add entries without internet. They sync when you are back online.',
                        ),
                      ],
                    ),
                    _TourPage(
                      icon: Icons.insights_rounded,
                      title: 'Plan and\nunderstand',
                      intro:
                          'Set limits, automate the regular ones, and see where the month went.',
                      rows: [
                        _FeatureRow(
                          icon: Icons.savings_outlined,
                          title: 'Monthly budgets',
                          description:
                              'Set a limit for a category, or for everything, and get a warning as you near it.',
                        ),
                        _FeatureRow(
                          icon: Icons.event_repeat_rounded,
                          title: 'Recurring entries',
                          description:
                              'Salary, rent and EMIs are added for you on their due dates.',
                        ),
                        _FeatureRow(
                          icon: Icons.bar_chart_rounded,
                          title: 'Week, month and year',
                          description:
                              'Switch the period in Reports, and export it as a PDF or Excel file.',
                        ),
                      ],
                    ),
                    _PrivacyPage(),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: List.generate(
                        _pageCount,
                        (index) => AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          margin: const EdgeInsets.only(right: AppSpacing.sm),
                          height: 8,
                          width: _currentPage == index ? 24 : 8,
                          decoration: BoxDecoration(
                            color: _currentPage == index
                                ? scheme.primary
                                : scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                    if (_currentPage < _lastPage)
                      TextButton(
                        key: const Key('onboarding-skip'),
                        onPressed: _skip,
                        child: const Text('Skip'),
                      ),
                    FilledButton(
                      onPressed: _next,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xxl,
                          vertical: AppSpacing.lg,
                        ),
                      ),
                      child: Text(_currentPage < _lastPage ? 'Next' : 'Acknowledge'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IntroPage extends StatelessWidget {
  const _IntroPage();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppLogo(size: 84),
          const SizedBox(height: AppSpacing.xxl),
          Text(
            'Welcome to\nAccounts Note',
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
              height: 1.1,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'A beautifully crafted, 100% open-source financial ledger built around your needs.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
          const _FeatureRow(
            icon: Icons.bolt_rounded,
            title: 'Log in seconds',
            description:
                'Record daily income and expenses, and see exactly where your money goes.',
          ),
          const SizedBox(height: AppSpacing.lg),
          const _FeatureRow(
            icon: Icons.insights_rounded,
            title: 'Reports you can keep',
            description:
                'See where your money goes, and export any period as a PDF or Excel file.',
          ),
          const SizedBox(height: AppSpacing.lg),
          const _FeatureRow(
            icon: Icons.lock_outline_rounded,
            title: 'No ads, no trackers',
            description:
                'Your data syncs securely to your account in the cloud.',
          ),
        ],
      ),
    );
  }
}

/// One step of the first-run tour: a headline, one line, and a few rows.
class _TourPage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String intro;
  final List<_FeatureRow> rows;

  const _TourPage({
    required this.icon,
    required this.title,
    required this.intro,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xl),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 40, color: scheme.primary),
          ),
          const SizedBox(height: AppSpacing.xxl),
          Text(
            title,
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
              height: 1.1,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            intro,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.lg),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _FeatureRow({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: scheme.primary, size: 21),
        ),
        const SizedBox(width: AppSpacing.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 3),
              Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrivacyPage extends StatelessWidget {
  const _PrivacyPage();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xl),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.privacy_tip_rounded,
              size: 40,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
          Text(
            'Privacy first',
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'We value your privacy. Your financial data is encrypted and stored securely in your own account.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const _FeatureRow(
            icon: Icons.visibility_off_outlined,
            title: 'We never read your ledger',
            description:
                'We do not sell, share, or access your transaction data.',
          ),
          const SizedBox(height: AppSpacing.lg),
          const _FeatureRow(
            icon: Icons.verified_user_outlined,
            title: 'Yours to leave with',
            description:
                'Export or delete everything from Settings at any time.',
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'By continuing, you agree to our standard terms of use.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
