import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/core/services/quran_background_audio_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Account scoped Premium', () {
    test('last verified plan persists by account but cannot grant access', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime.now();
      final snapshot = LastVerifiedPremium(
          uid: 'account-a',
          plan: PremiumServiceNotifier.kAnnualId,
          checkedAt: now,
          expiresAt: now.add(const Duration(days: 30)));
      await snapshot.save();
      final restored = await LastVerifiedPremium.load('account-a');
      expect(restored?.expiresAt?.isAtSameMomentAs(snapshot.expiresAt!), isTrue);
      expect(await LastVerifiedPremium.load('account-b'), isNull);
      final state = PremiumState(
          accountUid: 'account-a',
          activePlanId: 'free',
          lastVerifiedPremium: snapshot,
          regionalOffer: const RegionalOffer(localeCode: 'tr', regionLabel: 'TR',
              currencySymbol: 'TL', monthlyPrice: null, annualPrice: null,
              lifetimePrice: null));
      expect(state.hasLastVerifiedPremium, isTrue);
      expect(state.isPremium, isFalse);
      expect(state.copyWith(accountUid: 'account-b').hasLastVerifiedPremium, isFalse);
      expect(state.copyWith(clearAccount: true).hasLastVerifiedPremium, isFalse);
      expect(LastVerifiedPremium.decode(jsonEncode(snapshot.toJson()),
          'account-a', now.add(const Duration(days: 31))), isNull);
      await LastVerifiedPremium.clearForAccount('account-a');
      expect(await LastVerifiedPremium.load('account-a'), isNull);
    });
    test('anonymous session cannot inherit Premium', () {
      expect(
          PremiumServiceNotifier.isCurrentAccountVerified(
            currentUid: null,
            verifiedUid: 'account-a',
            serverVerified: true,
          ),
          isFalse);
    });
    test('another account cannot inherit Premium from the same Apple device',
        () {
      final premium = PremiumServiceNotifier.isCurrentAccountVerified(
        currentUid: 'account-b',
        verifiedUid: 'account-a',
        serverVerified: true,
      );
      expect(premium, isFalse);
      expect(
          QuranBackgroundAudioNotifier.canStartPlaylist(
            uid: 'account-a',
            isPremium: premium,
            completedSurahCount: 3,
          ),
          isFalse);
      expect(
          QuranBackgroundAudioNotifier.canStartPlaylist(
            uid: 'account-a',
            isPremium: premium,
            completedSurahCount: 3,
            earnedReward: true,
          ),
          isTrue);
    });
    test('server denial cannot open the fourth surah', () {
      final premium = PremiumServiceNotifier.isCurrentAccountVerified(
        currentUid: 'account-a',
        verifiedUid: 'account-a',
        serverVerified: false,
      );
      expect(
          QuranBackgroundAudioNotifier.canStartPlaylist(
            uid: 'account-a',
            isPremium: premium,
            completedSurahCount: 3,
          ),
          isFalse);
    });
    test('same server verified account remains ad free', () {
      final premium = PremiumServiceNotifier.isCurrentAccountVerified(
        currentUid: 'account-a',
        verifiedUid: 'account-a',
        serverVerified: true,
      );
      expect(
          QuranBackgroundAudioNotifier.canStartPlaylist(
            uid: 'account-a',
            isPremium: premium,
            completedSurahCount: 100,
          ),
          isTrue);
    });
    test('delayed response after account switch is rejected', () {
      expect(
          PremiumServiceNotifier.acceptsVerificationResult(
            currentUid: 'account-b',
            responseUid: 'account-a',
            currentGeneration: 2,
            responseGeneration: 1,
            currentRevision: 3,
            responseRevision: 2,
          ),
          isFalse);
    });
    test('sign out and sign back into same UID invalidates old response', () {
      expect(
          PremiumServiceNotifier.acceptsVerificationResult(
            currentUid: 'account-a',
            responseUid: 'account-a',
            currentGeneration: 3,
            responseGeneration: 1,
            currentRevision: 4,
            responseRevision: 4,
          ),
          isFalse);
    });
    test('newer verification invalidates previous response in same session',
        () {
      expect(
          PremiumServiceNotifier.acceptsVerificationResult(
            currentUid: 'account-a',
            responseUid: 'account-a',
            currentGeneration: 1,
            responseGeneration: 1,
            currentRevision: 3,
            responseRevision: 2,
          ),
          isFalse);
      expect(
          PremiumServiceNotifier.acceptsVerificationResult(
            currentUid: 'account-a',
            responseUid: 'account-a',
            currentGeneration: 1,
            responseGeneration: 1,
            currentRevision: 3,
            responseRevision: 3,
          ),
          isTrue);
    });
  });
}
