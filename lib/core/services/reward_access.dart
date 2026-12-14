import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_startup_service.dart';
import 'pricing_and_premium_service.dart';
import 'quran_rewarded_ad_service.dart';

typedef RequestVideo = Future<RewardedAdOutcome> Function({
  required bool Function() stillEligible,
});

/// One opt-in path for the assistant, audio and the rewards screen. Never send
/// the selected feature or the account key to the advertising network.
final requestVideoProvider = Provider<RequestVideo>((ref) {
  return ({required stillEligible}) {
    final owner = ref.read(premiumServiceProvider).accountUid;
    return QuranRewardedAdService.showReward(
      stillEligible: () {
        if (!stillEligible() || AppStartupService.currentUid != owner) {
          return false;
        }
        final account = ref.read(premiumServiceProvider);
        return account.accountUid == owner &&
            !account.isPremium &&
            !account.hasLastVerifiedPremium;
      },
      readyToPresent: () =>
          ref.read(premiumServiceProvider.notifier).canOfferReward,
    );
  };
});

enum RewardFeature { question, hifz, dhikr, comparison, studio }

/// Local, non-transferable retry credits. These are NOT proof of a purchase
/// or of ad completion for server operations. Recitation keeps its own
/// one-start in-memory retry, scoped to the selected surah or verse.
class RewardLedger {
  static final _locks = <String, RewardLease>{};
  static const _limit = Duration(seconds: 8);
  static Future<SharedPreferences> _storage() =>
      SharedPreferences.getInstance().timeout(_limit);

  static String _key(String uid, RewardFeature feature) {
    final owner = base64Url.encode(utf8.encode(uid));
    // Preserve previously earned assistant questions across the upgrade.
    if (feature == RewardFeature.question) return 'huzur.ai.reward.v1.$owner';
    return 'huzur.reward.v1.${feature.name}.$owner';
  }

  static Future<bool> earned(String uid, RewardFeature feature) async {
    if (uid.trim().isEmpty) return false;
    return (await _storage()).getBool(_key(uid, feature)) ?? false;
  }

  static Future<RewardLease?> reserve(
      String uid, RewardFeature feature, Future<bool> Function() earn,
      {void Function(RewardLease)? onReserved}) async {
    if (uid.trim().isEmpty) return null;
    final key = _key(uid, feature);
    if (_locks.containsKey(key)) return null;
    final lease = RewardLease._(key);
    _locks[key] = lease;
    var accepted = false;
    try {
      // A navigator can be torn down before its confirmation future resolves.
      // Let the owner release this specific reservation even in that case.
      onReserved?.call(lease);
      final prefs = await _storage();
      if (!lease.active) return null;
      if (prefs.getBool(key) != true) {
        if (!await earn() || !lease.active) return null;
        await lease._write(prefs, true);
      }
      if (!lease.active) return null;
      accepted = true;
      return lease;
    } finally {
      if (!accepted) lease.release();
    }
  }

  static Future<void> clearForAccount(String uid) async {
    final keys = [
      for (final feature in RewardFeature.values) _key(uid, feature)
    ];
    for (final key in keys) {
      _locks.remove(key);
    }
    final prefs = await _storage();
    for (final key in keys) {
      if (prefs.containsKey(key)) await prefs.remove(key).timeout(_limit);
    }
  }
}

class RewardLease {
  final String _key;
  bool _spending = false;
  RewardLease._(this._key);
  bool get active => identical(RewardLedger._locks[_key], this);

  void release() {
    if (active && !_spending) RewardLedger._locks.remove(_key);
  }

  Future<void> _write(SharedPreferences prefs, bool value) async {
    if (!active) throw StateError('Invalidated reward');
    try {
      if (!await prefs.setBool(_key, value).timeout(RewardLedger._limit)) {
        throw StateError('Reward storage failed');
      }
    } catch (_) {
      await prefs.reload().timeout(RewardLedger._limit);
      rethrow;
    }
  }

  Future<void> complete() async {
    if (!active || _spending) throw StateError('Reward is not reserved');
    _spending = true;
    try {
      await _write(await RewardLedger._storage(), false);
    } finally {
      _spending = false;
      release();
    }
  }
}
