import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/foundation.dart';

import '../../core/utils/app_log.dart';
import '../../core/utils/result.dart';

/// The member's own referral code and what it has earned.
@immutable
class ReferralInfo {
  const ReferralInfo({
    required this.code,
    required this.rewards,
    required this.referrals,
    required this.paid,
    required this.perReward,
    required this.max,
    required this.days,
    required this.owed,
    required this.redeemed,
  });

  final String code;

  /// Free years earned so far.
  final int rewards;

  /// Friends who joined with it.
  final int referrals;

  /// Of those, friends who have bought a plan: what earns the reward.
  final int paid;

  /// Friends who must buy a plan to earn one reward.
  final int perReward;

  /// The most free years one member can earn.
  final int max;

  /// Length of each reward, in days.
  final int days;

  /// Years earned while on a paid plan, given when that plan ends.
  final int owed;

  /// Paying friends since the last reward: progress to the next.
  int get towardNext => perReward <= 0 ? 0 : paid % perReward;

  /// This account has already used someone's code.
  final bool redeemed;

  factory ReferralInfo.fromMap(Map<Object?, Object?> map) => ReferralInfo(
    code: map['code'] as String,
    rewards: (map['rewards'] as num?)?.toInt() ?? 0,
    referrals: (map['referrals'] as num?)?.toInt() ?? 0,
    paid: (map['paid'] as num?)?.toInt() ?? 0,
    perReward: (map['perReward'] as num?)?.toInt() ?? 7,
    max: (map['max'] as num?)?.toInt() ?? 3,
    days: (map['days'] as num?)?.toInt() ?? 365,
    owed: (map['owed'] as num?)?.toInt() ?? 0,
    redeemed: map['redeemed'] as bool? ?? false,
  );
}

/// Referral codes, through the `getReferralCode` and `redeemReferral` Cloud
/// Functions. The server grants the time; the app only asks.
class ReferralRepository {
  ReferralRepository({cf.FirebaseFunctions? functions})
    : _functions =
          functions ?? cf.FirebaseFunctions.instanceFor(region: 'us-central1');

  final cf.FirebaseFunctions _functions;

  Future<Result<ReferralInfo>> myCode() async {
    try {
      final data = await _call('getReferralCode', const {});
      return Result.success(ReferralInfo.fromMap(data));
    } on cf.FirebaseFunctionsException catch (e) {
      return Result.failure(_failure('getReferralCode', e));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// Joins with a friend's code. The friend earns nothing; the code's owner
  /// is rewarded once seven friends they invited have bought a plan.
  Future<Result<void>> redeem(String code) async {
    try {
      await _call('redeemReferral', {'code': code});
      return Result.success(null);
    } on cf.FirebaseFunctionsException catch (e) {
      return Result.failure(_failure('redeemReferral', e));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  Future<Map<Object?, Object?>> _call(
    String name,
    Map<String, dynamic> data,
  ) async {
    final result = await _functions
        .httpsCallable(
          name,
          options: cf.HttpsCallableOptions(timeout: const Duration(seconds: 30)),
        )
        .call(data);
    return result.data as Map<Object?, Object?>;
  }

  AppFailure _failure(String name, cf.FirebaseFunctionsException e) {
    appLog('$name failed: ${e.code} ${e.message}');
    // The server's messages are written for people ("That is your own code").
    // Anything else, such as an undeployed function or no network, is generic.
    const sayable = {
      'invalid-argument',
      'failed-precondition',
      'already-exists',
      'resource-exhausted',
    };
    final detail = e.message?.trim();
    // "not-found" is also what a function that is not deployed returns; only
    // the server's own "No one has that code" is shown as it is.
    final friendly =
        sayable.contains(e.code) ||
        (e.code == 'not-found' && (detail?.startsWith('No one') ?? false));
    return AppFailure(
      friendly && detail != null && detail.isNotEmpty
          ? detail
          : 'Could not reach the server. Check your connection and try again.',
      code: e.code,
    );
  }
}
