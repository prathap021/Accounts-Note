import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_log.dart';
import '../../core/utils/snackbar_helper.dart';
import '../../core/utils/user_facing_error.dart';
import '../../data/repositories/referral_repository.dart';
import '../../providers/referral_provider.dart';

/// What "Invite friends" sends: the member's code and the store link.
String inviteMessage(String code, {required bool ios}) =>
    'I track my income and expenses with Accounts Note: offline entries, '
    'monthly budgets and reports. Use my code $code under Settings > Invite '
    'friends and we both get a month of Premium free. '
    '${AppLinks.storePage(ios: ios)}';

/// Share the app, with the member's own code. A friend who enters it gets a
/// month of Premium, and so does the member.
class InviteScreen extends ConsumerStatefulWidget {
  const InviteScreen({super.key});

  @override
  ConsumerState<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends ConsumerState<InviteScreen> {
  final _codeController = TextEditingController();
  bool _redeeming = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _share(ReferralInfo info) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          subject: 'Accounts Note',
          text: inviteMessage(info.code, ios: Platform.isIOS),
        ),
      );
    } catch (e) {
      appLog('Invite share failed: $e');
      if (mounted) SnackbarHelper.showError(context, userFacingError());
    }
  }

  Future<void> _copy(ReferralInfo info) async {
    await Clipboard.setData(ClipboardData(text: info.code));
    if (mounted) SnackbarHelper.showSuccess(context, 'Code copied');
  }

  Future<void> _redeem() async {
    if (_redeeming) return;
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = "Enter your friend's code");
      return;
    }
    setState(() {
      _redeeming = true;
      _error = null;
    });
    final result = await ref.read(redeemReferralProvider)(code);
    if (!mounted) return;
    setState(() => _redeeming = false);
    result.when(
      success: (reward) {
        _codeController.clear();
        ref.invalidate(referralInfoProvider);
        final until = reward.expiresAt;
        SnackbarHelper.showSuccess(
          context,
          reward.friendRewarded && until != null
              ? 'Premium is yours until ${DateFormat.yMMMd().format(until.toLocal())}'
              : 'Code accepted. Your friend gets a free month.',
        );
      },
      failure: (f) => setState(() => _error = f.userMessage),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final info = ref.watch(referralInfoProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Invite friends')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.lg,
          AppSpacing.gutter,
          AppSpacing.xxl,
        ),
        children: [
          Text(
            'Give a month, get a month',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Share your code. When a friend joins and enters it, you both get '
            '30 days of Premium, free.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          info.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => _CodeError(
              onRetry: () => ref.invalidate(referralInfoProvider),
            ),
            data: (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CodeCard(info: data, onCopy: () => _copy(data)),
                const SizedBox(height: AppSpacing.lg),
                FilledButton.icon(
                  key: const Key('invite-share'),
                  onPressed: () => _share(data),
                  icon: const Icon(Icons.ios_share_rounded),
                  label: const Text('Share with a friend'),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  '${data.rewards} of ${data.max} free months earned'
                  '${data.referrals > 0 ? ' · ${data.referrals} '
                      '${data.referrals == 1 ? 'friend' : 'friends'} joined' : ''}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
                const SectionLabel("A friend's code"),
                if (data.redeemed)
                  Text(
                    'You have already used a referral code. Thank you!',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                else ...[
                  TextField(
                    key: const Key('referral-code'),
                    controller: _codeController,
                    enabled: !_redeeming,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(12),
                      FilteringTextInputFormatter.allow(
                        RegExp(r'[A-Za-z0-9 \-]'),
                      ),
                    ],
                    decoration: InputDecoration(
                      hintText: 'Enter the code',
                      errorText: _error,
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _redeem(),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  OutlinedButton(
                    key: const Key('referral-redeem'),
                    onPressed: _redeeming ? null : _redeem,
                    child: _redeeming
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Get my free month'),
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                Text(
                  'A friend can enter one code, within 14 days of signing up, and '
                  'never their own. You can earn up to ${data.max} free months. A '
                  'free month ends on its own; nothing is charged.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.info, required this.onCopy});

  final ReferralInfo info;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pretty = '${info.code.substring(0, 4)} ${info.code.substring(4)}';
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.lg,
      ),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your code', style: theme.textTheme.labelMedium),
                const SizedBox(height: AppSpacing.xs),
                SelectableText(
                  pretty,
                  key: const Key('my-referral-code'),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 3,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('copy-referral-code'),
            tooltip: 'Copy code',
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
    );
  }
}

class _CodeError extends StatelessWidget {
  const _CodeError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'Could not load your code. Check your connection and try again.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}
