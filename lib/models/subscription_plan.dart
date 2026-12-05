/// How often a paid plan renews.
enum BillingPeriod {
  monthly('Monthly', 'month'),
  yearly('Yearly', 'year');

  const BillingPeriod(this.label, this.unit);

  final String label;

  /// "month" / "year", as in "$1 / month".
  final String unit;
}

/// What a user may add per day, by the plan they are on.
///
/// One allowance for every entry, income and expense alike: the user can
/// spend it all on expenses, all on income, or any mix. Each plan can be
/// paid monthly or yearly; the allowance is the same either way.
///
/// Earlier builds also sold Basic (50 a day) and Standard (100 a day). The
/// server still recognises those products, so an old purchase keeps
/// working there; the app shows such a profile as Free.
///
/// The same numbers live in three places that must agree:
/// - here, for the app's own check and the plan screen,
/// - `dailyLimit()` in `firestore.rules`, which is what actually refuses a
///   write past the limit,
/// - `PLAN_BY_PRODUCT` in `functions/src/subscriptions.ts`, which maps a
///   store product to the plan written on the user's profile.
enum SubscriptionPlan {
  // Priced so anyone can use the app: the free allowance covers everyday
  // personal use (most people log a handful of entries a day, and 20 leaves
  // room to catch up on a missed day), and the one paid plan is for the
  // people who log far more, such as a family's shared ledger or a small
  // shop. 60 a day, for $1 a month or $10 a year (two months free).
  free(
    title: 'Free',
    productId: null,
    yearlyProductId: null,
    priceLabel: '\$0',
    inrPriceLabel: '₹0',
    yearlyPriceLabel: '\$0',
    inrYearlyPriceLabel: '₹0',
    yearlySavingLabel: '\$0',
    inrYearlySavingLabel: '₹0',
    dailyLimit: 20,
  ),
  premium(
    title: 'Premium',
    productId: 'accounts_note_premium_monthly',
    yearlyProductId: 'accounts_note_premium_yearly',
    priceLabel: '\$1',
    inrPriceLabel: '₹90',
    yearlyPriceLabel: '\$10',
    inrYearlyPriceLabel: '₹900',
    yearlySavingLabel: '\$2',
    inrYearlySavingLabel: '₹180',
    dailyLimit: 60,
  );

  const SubscriptionPlan({
    required this.title,
    required this.productId,
    required this.yearlyProductId,
    required this.priceLabel,
    required this.inrPriceLabel,
    required this.yearlyPriceLabel,
    required this.inrYearlyPriceLabel,
    required this.yearlySavingLabel,
    required this.inrYearlySavingLabel,
    required this.dailyLimit,
  });

  final String title;

  /// The monthly auto-renewing subscription in Google Play and App Store
  /// Connect. Both stores use the same id. Null for [free].
  final String? productId;

  /// The yearly one, priced at ten months.
  final String? yearlyProductId;

  /// The monthly list price in US dollars. Shown when the store's own
  /// localized price is not available (no store on the device, or products
  /// not loaded yet); otherwise the store's price is shown, so set the same
  /// prices in Google Play and App Store Connect.
  final String priceLabel;

  /// The monthly list price in India.
  final String inrPriceLabel;

  /// The yearly list prices.
  final String yearlyPriceLabel;
  final String inrYearlyPriceLabel;

  /// What the yearly list price saves over twelve monthly ones.
  final String yearlySavingLabel;
  final String inrYearlySavingLabel;

  /// The headline offer on the billing switch: a year costs ten months, in
  /// rupees and in dollars.
  static const yearlyOffer = '2 months free';

  /// This plan's yearly saving at list prices, in rupees for INR and
  /// dollars otherwise, until the store's own prices have loaded.
  String listYearlySaving(String currency) =>
      currency == 'INR' ? inrYearlySavingLabel : yearlySavingLabel;

  /// Entries (income and expense together) allowed per day.
  final int dailyLimit;

  /// A month's worth, as plans are presented: the daily cap over 30 days.
  /// The limit itself is applied per day.
  static const daysPerMonth = 30;

  int get monthlyLimit => dailyLimit * daysPerMonth;

  /// The plans that can be bought. One: Premium, monthly or yearly.
  static const paid = [premium];

  String? productIdFor(BillingPeriod period) => switch (period) {
    BillingPeriod.monthly => productId,
    BillingPeriod.yearly => yearlyProductId,
  };

  /// The list price for someone keeping accounts in [currency]: rupees for
  /// INR, US dollars for everything else. Only shown until the store's own
  /// localized price has loaded.
  String listPrice(
    String currency, [
    BillingPeriod period = BillingPeriod.monthly,
  ]) {
    final inr = currency == 'INR';
    return switch (period) {
      BillingPeriod.monthly => inr ? inrPriceLabel : priceLabel,
      BillingPeriod.yearly => inr ? inrYearlyPriceLabel : yearlyPriceLabel,
    };
  }

  /// Every store product id (monthly and yearly), for querying the store.
  static Set<String> get productIds => {
    for (final p in paid) ...[p.productId!, p.yearlyProductId!],
  };

  bool get isPaid => this != free;

  /// Higher plans allow more per day, so moving to one is an upgrade.
  bool isHigherThan(SubscriptionPlan other) => index > other.index;

  static SubscriptionPlan? fromProductId(String? productId) {
    for (final p in paid) {
      if (p.productId == productId || p.yearlyProductId == productId) {
        return p;
      }
    }
    return null;
  }

  /// Whether [productId] is a monthly or a yearly product. Monthly when
  /// unknown.
  static BillingPeriod periodOf(String? productId) {
    for (final p in paid) {
      if (p.yearlyProductId == productId) return BillingPeriod.yearly;
    }
    return BillingPeriod.monthly;
  }

  static SubscriptionPlan fromName(String? name) =>
      values.firstWhere((p) => p.name == name, orElse: () => free);
}
