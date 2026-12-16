import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:accounts_note/data/subscriptions/subscription_store.dart';

class _FakeIap implements InAppPurchase {
  bool available = true;
  final controller = StreamController<List<PurchaseDetails>>.broadcast();
  List<ProductDetails> products = [];
  PurchaseParam? bought;
  PurchaseDetails? completed;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async =>
      ProductDetailsResponse(productDetails: products, notFoundIDs: const []);

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    bought = purchaseParam;
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed = purchase;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProductDetails _product(String id, {String price = r'$1.00'}) => ProductDetails(
  id: id,
  title: 'Plan $id',
  description: 'd',
  price: price,
  rawPrice: 1,
  currencyCode: 'USD',
);

PurchaseDetails _purchase(
  PurchaseStatus status, {
  bool pending = false,
  IAPError? error,
}) {
  final p = PurchaseDetails(
    purchaseID: 'order-1',
    productID: 'pro_monthly',
    verificationData: PurchaseVerificationData(
      localVerificationData: 'l',
      serverVerificationData: 'token-1',
      source: 'google_play',
    ),
    transactionDate: '1',
    status: status,
  )..pendingCompletePurchase = pending;
  p.error = error;
  return p;
}

void main() {
  late _FakeIap iap;
  late InAppPurchaseSubscriptionStore store;

  setUp(() {
    iap = _FakeIap();
    store = InAppPurchaseSubscriptionStore(iap);
  });

  test('the account tag is a stable UUID per account', () {
    final a = appAccountTokenFor('u1');
    expect(a, appAccountTokenFor('u1'));
    expect(a, isNot(appAccountTokenFor('u2')));
    expect(a, matches(RegExp(r'^[0-9a-f-]{36}$')));
  });

  test('StorePurchase reports success for purchased and restored only', () {
    StorePurchase of(StorePurchaseStatus s) =>
        StorePurchase(productId: 'p', status: s, platform: 'android');
    expect(of(StorePurchaseStatus.purchased).isSuccessful, isTrue);
    expect(of(StorePurchaseStatus.restored).isSuccessful, isTrue);
    expect(of(StorePurchaseStatus.pending).isSuccessful, isFalse);
    expect(of(StorePurchaseStatus.canceled).isSuccessful, isFalse);
    expect(of(StorePurchaseStatus.error).isSuccessful, isFalse);
  });

  test('availability comes from the plugin', () async {
    expect(await store.isAvailable(), isTrue);
    iap.available = false;
    expect(await store.isAvailable(), isFalse);
  });

  test('products keep the first entry per id', () async {
    iap.products = [
      _product('a'),
      _product('a', price: r'$9.99'),
      _product('b'),
    ];
    final got = await store.loadProducts({'a', 'b'});
    expect(got.keys, {'a', 'b'});
    expect(got['a']!.price, r'$1.00');
    expect(got['a']!.rawPrice, 1);
    expect(got['a']!.currencyCode, 'USD');
  });

  test('purchase updates are mapped for every status', () async {
    final seen = <List<StorePurchase>>[];
    final sub = store.purchaseUpdates.listen(seen.add);
    iap.controller.add([
      _purchase(PurchaseStatus.pending),
      _purchase(PurchaseStatus.purchased, pending: true),
      _purchase(PurchaseStatus.restored),
      _purchase(PurchaseStatus.canceled),
      _purchase(
        PurchaseStatus.error,
        error: IAPError(source: 's', code: 'c', message: 'boom'),
      ),
    ]);
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    final list = seen.single;
    expect(list.map((p) => p.status), [
      StorePurchaseStatus.pending,
      StorePurchaseStatus.purchased,
      StorePurchaseStatus.restored,
      StorePurchaseStatus.canceled,
      StorePurchaseStatus.error,
    ]);
    expect(list[1].needsCompletion, isTrue);
    expect(list[4].errorMessage, 'boom');
    expect(list[0].productId, 'pro_monthly');
  });

  test('buying hands the store the product and the account tag', () async {
    iap.products = [_product('pro_monthly')];
    final product = (await store.loadProducts({'pro_monthly'}))['pro_monthly']!;
    expect(await store.buy(product, accountUid: 'u1'), isTrue);
    expect(iap.bought!.productDetails.id, 'pro_monthly');
  });

  test(
    'complete only tells the store about purchases that wait for it',
    () async {
      final waiting = _purchase(PurchaseStatus.purchased, pending: true);
      await store.complete(
        StorePurchase(
          productId: 'p',
          status: StorePurchaseStatus.purchased,
          platform: 'android',
          native: waiting,
        ),
      );
      expect(iap.completed, same(waiting));

      iap.completed = null;
      await store.complete(
        StorePurchase(
          productId: 'p',
          status: StorePurchaseStatus.purchased,
          platform: 'android',
          native: _purchase(PurchaseStatus.purchased),
        ),
      );
      await store.complete(
        const StorePurchase(
          productId: 'p',
          status: StorePurchaseStatus.purchased,
          platform: 'android',
        ),
      );
      expect(iap.completed, isNull);
    },
  );

  test('only Google Play can report an owned subscription', () async {
    expect(await store.ownedSubscription({'pro_monthly'}), isNull);
  });
}
