import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/result.dart';
import '../data/repositories/referral_repository.dart';

final referralRepositoryProvider = Provider<ReferralRepository>((ref) {
  return ReferralRepository();
});

/// The member's own code, fetched when the Invite screen opens.
final referralInfoProvider = FutureProvider.autoDispose<ReferralInfo>((
  ref,
) async {
  final result = await ref.watch(referralRepositoryProvider).myCode();
  return result.when(
    success: (info) => info,
    failure: (f) => throw f,
  );
});

/// Enters a friend's code. The new plan reaches the app through the profile
/// stream, like a purchase does, so nothing is written here.
final redeemReferralProvider =
    Provider<Future<Result<ReferralReward>> Function(String code)>((ref) {
      return (code) => ref.read(referralRepositoryProvider).redeem(code);
    });
