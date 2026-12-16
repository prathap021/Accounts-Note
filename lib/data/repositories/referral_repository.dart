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
    required this.max,
    required this.days,
    required this.redeemed,
  });

  final String code;

  /// Free months earned from friends who joined with this code.
  final int rewards;

  /// Friends who joined with it, rewarded or not.
  final int referrals;

  /// The most months one member can earn.
  final int max;

  /// Length of each reward, in days.
  final int days;

  /// This account has already used someone's code.
  final bool redeemed;

  factory ReferralInfo.fromMap(Map<Object?, Object?> map) => ReferralInfo(
    code: map['code'] as String,
    rewards: (map['rewards'] as num?)?.toInt() ?? 0,
    referrals: (map['referrals'] as num?)?.toInt() ?? 0,
    max: (map['max'] as num?)?.toInt() ?? 12,
    days: (map['days'] as num?)?.toInt() ?? 30,
    redeemed: map['redeemed'] as bool? ?? false,
  );
}

/// What entering a friend's code gave.
@immutable
class ReferralReward {
  const ReferralReward({
    required this.days,
    required this.friendRewarded,
    this.expiresAt,
  });

  final int days;
  final bool friendRewarded;
  final DateTime? expiresAt;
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

  Future<Result<ReferralReward>> redeem(String code) async {
    try {
      final data = await _call('redeemReferral', {'code': code});
      final until = data['expiresAt'] as String?;
      return Result.success(
        ReferralReward(
          days: (data['days'] as num?)?.toInt() ?? 30,
          friendRewarded: data['friendRewarded'] as bool? ?? false,
          expiresAt: until == null ? null : DateTime.tryParse(until),
        ),
      );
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
