import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/result.dart';
import '../../core/utils/snackbar_helper.dart';
import '../../models/account_model.dart';
import '../../models/category_model.dart';
import '../../models/credit_card_model.dart';
import '../../models/transaction_model.dart';
import '../../providers/account_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/credit_card_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../widgets/credit_card_visual.dart';
import '../subscription/limit_reached_sheet.dart';

/// The category a bill payment is filed under when the user has none of
/// their own for it.
const kCardBillCategoryName = 'Credit card bill';

/// The user's own expense category for card bills, if they have one: an
/// exact "Credit card bill" first, then any name mentioning a credit card
/// (people often already keep a "Credit Card" category for this).
CategoryModel? cardBillCategoryIn(Iterable<CategoryModel> categories) {
  final expense = [
    for (final c in categories)
      if (c.type == TransactionType.expense) c,
  ];
  for (final c in expense) {
    if (c.name.trim().toLowerCase() == kCardBillCategoryName.toLowerCase()) {
      return c;
    }
  }
  for (final c in expense) {
    if (c.name.toLowerCase().contains('credit card')) return c;
  }
  return null;
}

/// Records a payment towards [card]'s bill. Completes with true once saved.
Future<bool?> showCardSettlementSheet(
  BuildContext context,
  CreditCardModel card,
) => showModalBottomSheet<bool>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _SettlementSheet(card: card),
);

class _SettlementSheet extends ConsumerStatefulWidget {
  const _SettlementSheet({required this.card});

  final CreditCardModel card;

  @override
  ConsumerState<_SettlementSheet> createState() => _SettlementSheetState();
}

class _SettlementSheetState extends ConsumerState<_SettlementSheet> {
  final _amount = TextEditingController();
  String? _accountId;
  DateTime _date = DateTime.now();
  String? _error;
  bool _saving = false;
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    _accountId = ref.read(lastAccountIdProvider);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2015),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _date.hour,
        _date.minute,
      );
    });
  }

  /// The user's card-bill category, created on first use.
  Future<CategoryModel?> _billCategory(String uid) async {
    final existing = cardBillCategoryIn(
      ref.read(categoryLookupProvider).values,
    );
    if (existing != null) return existing;
    final created = await ref
        .read(categoryRepositoryProvider)
        .addCategory(
          uid,
          CategoryModel(
            id: '',
            name: kCardBillCategoryName,
            icon: 'credit_card',
            color: 0xFF6366F1,
            type: TransactionType.expense,
            createdAt: DateTime.now(),
          ),
        );
    return created.when(success: (c) => c, failure: (_) => null);
  }

  Future<void> _save(Map<String, AccountModel> accounts) async {
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', ''));
    if (amount == null || amount <= 0 || amount >= 1e12) {
      setState(() => _error = 'Enter an amount above zero.');
      return;
    }
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final category = await _billCategory(uid);
    if (!mounted) return;
    if (category == null) {
      setState(() {
        _saving = false;
        _error = "Couldn't set up the bill category. Please try again.";
      });
      return;
    }

    final account = accounts[_accountId];
    final now = DateTime.now();
    final card = widget.card;
    final payment = TransactionModel(
      id: '',
      type: TransactionType.expense,
      amount: amount,
      categoryId: category.id,
      categoryName: category.name,
      note: 'Bill payment · ${card.displayName}',
      date: _date,
      paymentMethod: account == null
          ? 'Bank Transfer'
          : switch (account.kind) {
              AccountKind.cash => 'Cash',
              AccountKind.bank => 'Bank Transfer',
              AccountKind.upi => 'UPI',
              AccountKind.wallet => 'Wallet',
            },
      accountId: account?.id,
      accountName: account?.name,
      settlesCardId: card.id,
      settlesCardName: card.displayName,
      createdAt: now,
      updatedAt: now,
    );

    final navigator = Navigator.of(context);
    final saved = await ref
        .read(transactionActionsProvider.notifier)
        .addTransaction(payment);
    if (!mounted) return;
    if (saved) {
      HapticFeedback.mediumImpact();
      SnackbarHelper.showSuccess(
        context,
        'Paid ${CurrencyFormatter.format(amount, currencyCode: ref.read(settingsProvider).currency)} '
        'towards ${card.name}',
      );
      navigator.pop(true);
      return;
    }
    final err = ref.read(transactionActionsProvider);
    if (err is AsyncError && err.error is EntryLimitReached) {
      navigator.pop(false);
      final root = navigator.context;
      if (root.mounted) {
        await showEntryLimitReachedSheet(root, err.error as EntryLimitReached);
      }
      return;
    }
    setState(() {
      _saving = false;
      _error = err is AsyncError && err.error is AppFailure
          ? (err.error as AppFailure).userMessage
          : 'Something went wrong. Please try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final card = widget.card;
    final currency = ref.watch(settingsProvider.select((s) => s.currency));
    final outstanding =
        ref.watch(creditCardOutstandingProvider)[card.id] ?? 0;
    final accounts = ref.watch(accountsStreamProvider).asData?.value ?? [];
    final lookup = ref.watch(accountLookupProvider);
    String money(double v) =>
        CurrencyFormatter.format(v, currencyCode: currency);

    // Start from the full amount due, the usual payment.
    if (!_seeded) {
      _seeded = true;
      if (outstanding > 0) _amount.text = _plain(outstanding);
    }

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: AppSpacing.sm,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CreditCardSwatch(color: Color(card.color), width: 44),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Settle card bill', style: theme.textTheme.titleLarge),
                      Text(
                        card.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            AppCard(
              color: scheme.primary.withValues(alpha: 0.06),
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      outstanding > 0
                          ? 'Outstanding'
                          : outstanding < 0
                          ? 'Credit on the card'
                          : 'Nothing outstanding',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    money(outstanding.abs()),
                    key: const Key('settle-outstanding'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              key: const Key('settle-amount'),
              controller: _amount,
              autofocus: outstanding <= 0,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Amount paid',
                prefixText: '${CurrencyFormatter.symbolFor(currency)} ',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            if (outstanding > 0) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  ActionChip(
                    label: Text('Full ${money(outstanding)}'),
                    onPressed: () =>
                        setState(() => _amount.text = _plain(outstanding)),
                  ),
                  if (outstanding >= 2)
                    ActionChip(
                      label: Text('Half ${money(outstanding / 2)}'),
                      onPressed: () => setState(
                        () => _amount.text = _plain(
                          (outstanding / 2 * 100).roundToDouble() / 100,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            if (accounts.isNotEmpty)
              DropdownButtonFormField<String?>(
                key: const Key('settle-from'),
                initialValue:
                    lookup.containsKey(_accountId) ? _accountId : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Paid from'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                      value: a.id,
                      child: Row(
                        children: [
                          Icon(a.kind.icon, size: 18),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(
                            child: Text(
                              a.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const DropdownMenuItem(
                    value: null,
                    child: Text('No account'),
                  ),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_rounded),
              title: const Text('Paid on'),
              trailing: Text(DateFormat('d MMM yyyy').format(_date)),
              onTap: _pickDate,
            ),
            Text(
              'Saved as an expense from your cash or account, so your '
              'balance goes down, and the card\'s outstanding with it.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.error,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('settle-save'),
                onPressed: _saving ? null : () => _save(lookup),
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Record payment'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
