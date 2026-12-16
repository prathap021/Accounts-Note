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

/// Joins with a friend's code. The friend earns nothing; the owner's free
/// year, when it comes, reaches their app through the profile stream.
final redeemReferralProvider =
    Provider<Future<Result<void>> Function(String code)>((ref) {
      return (code) => ref.read(referralRepositoryProvider).redeem(code);
    });
