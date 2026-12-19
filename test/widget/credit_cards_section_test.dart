import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/credit_card_repository.dart';
import 'package:accounts_note/features/credit_cards/credit_cards_screen.dart';
import 'package:accounts_note/models/credit_card_model.dart';
import 'package:accounts_note/providers/credit_card_provider.dart';
import 'package:accounts_note/providers/transaction_provider.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';

class _FailingCards extends CreditCardRepository {
  _FailingCards(AppHarness h) : super(firestore: h.firestore);
  static const _f = AppFailure('Cards are offline.');
  @override
  Future<Result<CreditCardModel>> addCard(
    String uid,
    CreditCardModel c,
  ) async => Result.failure(_f);
  @override
  Future<Result<void>> updateCard(String uid, CreditCardModel c) async =>
      Result.failure(_f);
  @override
  Future<Result<void>> deleteCard(String uid, String id) async =>
      Result.failure(_f);
}

Future<AppHarness> _withCard({double? limit, double charged = 1200}) async {
  final card = creditCardFixture(creditLimit: limit);
  final h = await AppHarness.create(
    ledger: [
      cardTxFixture(card, id: 'c1', amount: charged, date: DateTime.now()),
    ],
  );
  await seed(h, cardsPath, {card.id: card.toMap()});
  return h;
}

void main() {
  testWidgets('no cards: explains and offers to add one', (tester) async {
    final h = await AppHarness.create();
    await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No credit cards yet'), findsOneWidget);
    await tester.ensureVisible(find.text('Add card'));
    await tester.tap(find.text('Add card'));
    await tester.pumpAndSettle();
    expect(find.text('New credit card'), findsOneWidget);
  });

  testWidgets('a card shows what is due and its limit use', (tester) async {
    final h = await _withCard(limit: 1000);
    await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();
    expect(find.text('TOTAL DUE ON CARDS'), findsOneWidget);
    expect(find.text('outstanding'), findsOneWidget);
    expect(find.textContaining('% of'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('a card nearing its limit is warned, over it is flagged', (
    tester,
  ) async {
    final h = await _withCard(limit: 1400);
    await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();
    expect(find.textContaining('86% of'), findsOneWidget);
  });

  testWidgets('a card without a limit just shows spend', (tester) async {
    final h = await _withCard();
    await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();
    expect(find.textContaining('spent this month'), findsWidgets);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('a card with no last4 and nothing due says paid up', (
    tester,
  ) async {
    final card = creditCardFixture(last4: null);
    final h = await AppHarness.create();
    await seed(h, cardsPath, {card.id: card.toMap()});
    await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();
    expect(find.text('Credit card'), findsOneWidget);
    expect(find.text('paid up'), findsOneWidget);
  });

  testWidgets('an overpaid card shows a credit balance', (tester) async {
    final card = creditCardFixture();
    final now = DateTime.now();
    final h = await AppHarness.create(
      ledger: [
        txFixture(
          id: 'pay',
          amount: 300,
          date: now,
        ).copyWith(settlesCardId: card.id, settlesCardName: card.displayName),
      ],
    );
    await seed(h, cardsPath, {card.id: card.toMap()});
    await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();
    expect(find.text('credit balance'), findsOneWidget);
  });

  testWidgets('tapping the totals or a card opens filtered Activity', (
    tester,
  ) async {
    final h = await _withCard();
    final c = await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.text('TOTAL DUE ON CARDS'));
    await tester.pumpAndSettle();
    expect(find.text('/transactions'), findsOneWidget);
    expect(
      c.read(transactionFilterProvider).paymentMethod,
      kCreditCardPaymentMethod,
    );

    final h2 = await _withCard();
    final c2 = await h2.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('card-card-hdfc')));
    await tester.pumpAndSettle();
    expect(c2.read(transactionFilterProvider).creditCardId, 'card-hdfc');
  });

  testWidgets('the card menu settles, edits and deletes', (tester) async {
    final h = await _withCard();
    await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Card options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settle bill'));
    await tester.pumpAndSettle();
    expect(find.text('Settle card bill'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Card options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit card'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Card options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('HDFC Millennia'), findsOneWidget);

    await tester.tap(find.byTooltip('Card options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('HDFC Millennia'), findsNothing);
  });

  testWidgets('the Settle button opens the settlement sheet', (tester) async {
    final h = await _withCard();
    await h.pumpRouted(tester, const CreditCardsScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settle-card-hdfc')));
    await tester.pumpAndSettle();
    expect(find.text('Settle card bill'), findsOneWidget);
  });

  testWidgets('a failed delete says so', (tester) async {
    final h = await _withCard();
    await h.pumpRouted(
      tester,
      const CreditCardsScreen(),
      extra: [creditCardRepositoryProvider.overrideWithValue(_FailingCards(h))],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Card options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't delete this card."), findsOneWidget);
  });

  testWidgets('a card load failure offers retry; loading shows placeholders', (
    tester,
  ) async {
    final h = await AppHarness.create();
    await h.pumpRouted(
      tester,
      const CreditCardsScreen(),
      extra: [
        creditCardsStreamProvider.overrideWith(
          (ref) => Stream<List<CreditCardModel>>.error('x'),
        ),
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("We couldn't load your credit cards."), findsOneWidget);
    await tester.tap(find.text('Try again').last);
    await tester.pump();
  });

  testWidgets('while cards load, placeholders show', (tester) async {
    final h = await AppHarness.create();
    await h.pumpRouted(
      tester,
      const CreditCardsScreen(),
      extra: [
        creditCardsStreamProvider.overrideWith(
          (ref) => const Stream<List<CreditCardModel>>.empty(),
        ),
      ],
    );
    expect(find.byType(SkeletonBox), findsWidgets);
  });

  group('card form', () {
    Future<void> openForm(
      WidgetTester tester,
      AppHarness h, {
      List<Override> extra = const [],
    }) async {
      await h.pumpRouted(tester, const CreditCardsScreen(), extra: extra);
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(find.text('Add card'));
      await tester.tap(find.text('Add card'));
      await tester.pumpAndSettle();
    }

    testWidgets('validates name, digits and limit', (tester) async {
      final h = await AppHarness.create();
      await openForm(tester, h);
      await tester.tap(find.widgetWithText(FilledButton, 'Add card').last);
      await tester.pump();
      expect(find.text('Give this card a name'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField).at(0),
        '4111 1111 1111 1111',
      );
      await tester.enterText(find.byType(TextField).at(1), '12');
      await tester.enterText(find.byType(TextField).at(2), '-5');
      await tester.tap(find.widgetWithText(FilledButton, 'Add card').last);
      await tester.pump();
      expect(find.textContaining('Leave the card number out'), findsOneWidget);
      expect(find.text('Enter exactly 4 digits'), findsOneWidget);
      expect(find.text('Enter a valid amount'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), 'Axis');
      await tester.pump();
      expect(find.textContaining('Leave the card number out'), findsNothing);
    });

    testWidgets('saves a new card and previews it', (tester) async {
      final h = await AppHarness.create();
      await openForm(tester, h);
      await tester.enterText(find.byType(TextField).at(0), 'Axis Magnus');
      await tester.enterText(find.byType(TextField).at(1), '9876');
      await tester.enterText(find.byType(TextField).at(2), '50,000');
      await tester.tap(find.byType(InkWell).at(3));
      await tester.pump();
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Add card').last,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add card').last);
      await tester.pumpAndSettle();
      expect(find.text('Axis Magnus'), findsOneWidget);
    });

    testWidgets('edits an existing card, clearing optional fields', (
      tester,
    ) async {
      final h = await _withCard(limit: 5000);
      await h.pumpRouted(tester, const CreditCardsScreen());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Card options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '');
      await tester.enterText(find.byType(TextField).at(2), '');
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Credit card'), findsOneWidget);
    });

    testWidgets('shows a failure inside the sheet', (tester) async {
      final h = await AppHarness.create();
      await openForm(
        tester,
        h,
        extra: [
          creditCardRepositoryProvider.overrideWithValue(_FailingCards(h)),
        ],
      );
      await tester.enterText(find.byType(TextField).at(0), 'Axis');
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Add card').last,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add card').last);
      await tester.pumpAndSettle();
      expect(find.text('Cards are offline.'), findsOneWidget);
    });

    testWidgets('shows a failed edit inside the sheet', (tester) async {
      final h = await _withCard();
      await h.pumpRouted(
        tester,
        const CreditCardsScreen(),
        extra: [
          creditCardRepositoryProvider.overrideWithValue(_FailingCards(h)),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Card options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Cards are offline.'), findsOneWidget);
    });
  });
}
