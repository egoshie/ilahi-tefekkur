import '../../l10n/language.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'huzur_api_service.dart';
import 'app_startup_service.dart';

// Resolve messages at display time so a locale change never requires
// invalidating an account or querying StoreKit again.
typedef PremiumMessage = String Function(AppLocalizations text);

class RegionalOffer {
  final String localeCode;
  final String regionLabel;
  final String currencySymbol;
  final String? monthlyPrice;
  final String? annualPrice;
  final String? lifetimePrice;

  const RegionalOffer({
    required this.localeCode,
    required this.regionLabel,
    required this.currencySymbol,
    required this.monthlyPrice,
    required this.annualPrice,
    required this.lifetimePrice,
  });
}

/// The last server-confirmed plan is cached for account-scoped presentation
/// only. This record never authorizes a paid feature or a purchase.
class LastVerifiedPremium {
  final String uid;
  final String plan;
  final DateTime checkedAt;
  final DateTime? expiresAt;

  const LastVerifiedPremium({
    required this.uid,
    required this.plan,
    required this.checkedAt,
    this.expiresAt,
  });

  bool activeAt(DateTime now) =>
      uid.isNotEmpty &&
      PremiumServiceNotifier._productIds.contains(plan) &&
      !now.isBefore(checkedAt) &&
      (expiresAt?.isAfter(now) ??
          (plan == PremiumServiceNotifier.kLifetimeId));

  static String _key(String uid) =>
      'huzur.premium.last_verified.v1.${base64Url.encode(utf8.encode(uid))}';

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'plan': plan,
        'checkedAt': checkedAt.toUtc().toIso8601String(),
        'expiresAt': expiresAt?.toUtc().toIso8601String(),
      };

  static LastVerifiedPremium? decode(
      String raw, String uid, DateTime now) {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['uid'] != uid) return null;
      final expiry = data['expiresAt'];
      final snapshot = LastVerifiedPremium(
        uid: uid,
        plan: data['plan'] as String,
        checkedAt: DateTime.parse(data['checkedAt'] as String),
        expiresAt: expiry == null ? null : DateTime.parse(expiry as String),
      );
      return snapshot.activeAt(now) ? snapshot : null;
    } catch (_) {
      return null;
    }
  }

  static Future<LastVerifiedPremium?> load(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(uid));
    return raw == null ? null : decode(raw, uid, DateTime.now());
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(_key(uid));
    final cached = previous == null
        ? null
        : decode(previous, uid, DateTime.now());
    if (cached != null && cached.checkedAt.isAfter(checkedAt)) return;
    if (!await prefs.setString(_key(uid), jsonEncode(toJson()))) {
      throw StateError('Could not save last verified plan');
    }
  }

  static Future<void> clearForAccount(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(uid));
  }
}

class PremiumState {
  final bool isPremium;
  final String? accountUid;
  final bool isSandboxUnlocked;
  final bool isLoading;
  final bool isEntitlementPending;
  final LastVerifiedPremium? lastVerifiedPremium;

  bool get hasLastVerifiedPremium =>
      lastVerifiedPremium?.uid == accountUid &&
      (lastVerifiedPremium?.activeAt(DateTime.now()) ?? false);
  final bool storeAvailable;
  final String activePlanId;
  final PremiumMessage? statusMessage;
  final RegionalOffer regionalOffer;
  final Map<String, ProductDetails> storeProducts;

  const PremiumState({
    bool isPremium = false,
    this.accountUid,
    this.isSandboxUnlocked = false,
    this.isLoading = false,
    this.isEntitlementPending = false,
    this.lastVerifiedPremium,
    this.storeAvailable = false,
    required this.activePlanId,
    this.statusMessage,
    required this.regionalOffer,
    this.storeProducts = const {},
  }) : isPremium = isPremium && accountUid != null && accountUid != '';

  PremiumState copyWith({
    bool? isPremium,
    String? accountUid,
    bool clearAccount = false,
    bool? isSandboxUnlocked,
    bool? isLoading,
    bool? isEntitlementPending,
    LastVerifiedPremium? lastVerifiedPremium,
    bool clearLastVerifiedPremium = false,
    bool? storeAvailable,
    String? activePlanId,
    PremiumMessage? statusMessage,
    RegionalOffer? regionalOffer,
    Map<String, ProductDetails>? storeProducts,
  }) {
    return PremiumState(
      isPremium: !clearAccount &&
          (isPremium ??
              (this.isPremium &&
                  (accountUid == null || accountUid == this.accountUid))),
      accountUid: clearAccount ? null : accountUid ?? this.accountUid,
      isSandboxUnlocked: isSandboxUnlocked ?? this.isSandboxUnlocked,
      isLoading: isLoading ?? this.isLoading,
      isEntitlementPending: isEntitlementPending ?? this.isEntitlementPending,
      lastVerifiedPremium: clearLastVerifiedPremium ||
              clearAccount ||
              (accountUid != null && accountUid != this.accountUid)
          ? null
          : lastVerifiedPremium ?? this.lastVerifiedPremium,
      storeAvailable: storeAvailable ?? this.storeAvailable,
      activePlanId: clearAccount ||
              (accountUid != null &&
                  accountUid != this.accountUid &&
                  isPremium != true)
          ? 'free'
          : activePlanId ?? this.activePlanId,
      statusMessage: statusMessage,
      regionalOffer: regionalOffer ?? this.regionalOffer,
      storeProducts: storeProducts ?? this.storeProducts,
    );
  }
}

final premiumServiceProvider =
    StateNotifierProvider<PremiumServiceNotifier, PremiumState>((ref) {
  return PremiumServiceNotifier();
});

class PremiumServiceNotifier extends StateNotifier<PremiumState> {
  static const String kMonthlyId = 'com.ilahi.tefekkur.monthly';
  static const String kAnnualId = 'com.ilahi.tefekkur.annual';
  static const String kLifetimeId = 'com.ilahi.tefekkur.lifetime_access';

  static const Set<String> _productIds = {
    kMonthlyId,
    kAnnualId,
    kLifetimeId,
  };

  late final InAppPurchase _iap = InAppPurchase.instance;
  final HuzurApiService _api = HuzurApiService();

  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  StreamSubscription<User?>? _authSub;
  Future<void>? _authSetup;
  String? _accountUid;
  bool _accountInitialized = false;
  int _accountGeneration = 0;
  int _verificationRevision = 0;
  Timer? _refresh;
  Timer? _renew;
  Timer? _purchaseWatchdog;
  DateTime? _validUntil;
  DateTime? _verifiedAt;
  DateTime? _checkedFreeAt;
  int? _restoringGeneration;
  Future<bool>? _verificationInFlight;

  // StoreKit entitlements alone are never an authorization source.
  static bool isCurrentAccountVerified({
    required String? currentUid,
    required String? verifiedUid,
    required bool serverVerified,
  }) =>
      currentUid != null &&
      currentUid.trim().isNotEmpty &&
      currentUid == verifiedUid &&
      serverVerified;

  bool _sameAccount(String uid, int generation) =>
      mounted &&
      _accountUid == uid &&
      _accountGeneration == generation &&
      AppStartupService.currentUid == uid;

  static bool acceptsVerificationResult({
    required String? currentUid,
    required String responseUid,
    required int currentGeneration,
    required int responseGeneration,
    required int currentRevision,
    required int responseRevision,
  }) =>
      currentUid == responseUid &&
      currentGeneration == responseGeneration &&
      currentRevision == responseRevision;

  bool _sameVerification(String uid, int generation, int revision) =>
      _sameAccount(uid, generation) &&
      acceptsVerificationResult(
        currentUid: _accountUid,
        responseUid: uid,
        currentGeneration: _accountGeneration,
        responseGeneration: generation,
        currentRevision: _verificationRevision,
        responseRevision: revision,
      );

  void _clearAccess({PremiumMessage? message, bool loading = false,
      bool clearLastVerifiedPremium = false}) {
    _refresh?.cancel();
    _renew?.cancel();
    _validUntil = null;
    _verifiedAt = null;
    _checkedFreeAt = null;
    state = state.copyWith(
      isPremium: false,
      accountUid: _accountUid,
      clearAccount: _accountUid == null,
      isSandboxUnlocked: false,
      activePlanId: 'free',
      isLoading: loading,
      isEntitlementPending: loading,
      clearLastVerifiedPremium: clearLastVerifiedPremium,
      statusMessage: message,
    );
  }

  void _syncAccount(String? uid) {
    if (!mounted || (_accountInitialized && _accountUid == uid)) return;
    _accountInitialized = true;
    _accountUid = uid;
    _purchaseWatchdog?.cancel();
    _accountGeneration++;
    _verificationRevision++;
    _verificationInFlight = null;
    _restoringGeneration = null;
    _clearAccess(
      loading: uid != null && Platform.isIOS,
      clearLastVerifiedPremium: true,
      message: uid == null ? null : (t) => t.checkingPremiumForYourHuzurAccount,
    );
  }

  Future<void> _ensureAuthListener() async {
    if (_authSub != null) return;
    final pending = _authSetup;
    if (pending != null) {
      await pending;
      return;
    }
    final setup = _startAuthListener();
    _authSetup = setup;
    try {
      await setup;
    } finally {
      _authSetup = null;
    }
  }

  Future<void> _startAuthListener() async {
    await AppStartupService.ensureFirebaseReady().timeout(
      const Duration(seconds: 15),
    );
    if (!mounted || _authSub != null) return;
    _syncAccount(AppStartupService.currentUid);
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted) return;
      final uid = AppStartupService.appleUid(user);
      final changed = !_accountInitialized || _accountUid != uid;
      _syncAccount(uid);
      if (changed && uid != null) {
        unawaited(verifyPremiumWithServer());
      }
    }, onError: (Object error) {
      _syncAccount(null);
      debugPrint('Premium session: ${error.runtimeType}');
    });
  }

  PremiumServiceNotifier()
      : super(
          PremiumState(
            isPremium: false,
            isLoading: true,
            isEntitlementPending: Platform.isIOS,
            activePlanId: 'free',
            regionalOffer: _detectOffer(Platform.localeName),
          ),
        ) {
    unawaited(_initStoreKit());
  }

  Future<bool> ensurePremiumAccess() async {
    if (!Platform.isIOS) return false;
    try {
      await _ensureAuthListener();
      if (!mounted) return false;
      final uid = AppStartupService.currentUid;
      _syncAccount(uid);
      if (uid == null) return false;
      final verifiedAt = _verifiedAt;
      final now = DateTime.now();
      if (verifiedAt != null &&
          !now.isBefore(verifiedAt) &&
          (_validUntil?.isAfter(now) ?? false) &&
          isCurrentAccountVerified(
            currentUid: uid,
            verifiedUid: _accountUid,
            serverVerified: state.isPremium,
          )) {
        return true;
      }
      final checkedFreeAt = _checkedFreeAt;
      if (!state.isPremium &&
          checkedFreeAt != null &&
          DateTime.now().difference(checkedFreeAt) <
              const Duration(seconds: 30)) {
        return false;
      }
      return await verifyPremiumWithServer();
    } catch (error) {
      if (mounted) _clearAccess();
      debugPrint('Premium verification: ${error.runtimeType}');
      return false;
    }
  }

  // Preserve existing callers; local Apple entitlement does not bypass account verification.
  Future<bool> ensureStoreKitPremiumAccess() => ensurePremiumAccess();

  static DateTime? _date(Object? raw) {
    final n = int.tryParse(raw.toString());
    if (n == null) {
      return raw is String && raw.contains('T') ? DateTime.tryParse(raw) : null;
    }
    if (n <= 0 || n > 8640000000000000) return null;
    return DateTime.fromMillisecondsSinceEpoch(n < 100000000000 ? n * 1000 : n);
  }

  // A boolean from /me, local preferences or StoreKit alone cannot grant access.
  // A verified receipt can supply expiry when /verify omits that field.
  static ({String plan, DateTime until})? entitlement(Map<String, dynamic> data,
      {required String uid,
      required DateTime now,
      SK2Transaction? transaction}) {
    final plan = data['product_id'] ?? data['active_plan_id'];
    if (uid.trim().isEmpty ||
        plan is! String ||
        !_productIds.contains(plan) ||
        data['verified'] != true ||
        data['is_premium'] != true ||
        data['preview_only'] == true ||
        data['revoked'] == true ||
        data['is_revoked'] == true ||
        data['revoked_at'] != null ||
        data['revocation_date'] != null ||
        data['active'] == false ||
        data['is_active'] == false ||
        data['expired'] == true ||
        (data['status'] != null &&
            !{'active', 'verified', 'grace_period'}.contains(data['status'])) ||
        (data['uid'] != null && data['uid'] != uid) ||
        (data['firebase_uid'] != null && data['firebase_uid'] != uid) ||
        (transaction != null &&
            (transaction.productId != plan ||
                transaction.error != null ||
                (transaction.receiptData?.isEmpty ?? true)))) {
      return null;
    }
    var until = now.add(const Duration(minutes: 2));
    final expiry =
        data['expires_at'] ?? data['expires_at_ms'] ?? data['expiresAt'];
    if (plan != kLifetimeId &&
        expiry == null &&
        transaction?.expirationDate == null) {
      return null;
    }
    for (final value in [expiry, transaction?.expirationDate]) {
      if (value == null) continue;
      final end = _date(value);
      if (end == null || !end.isAfter(now)) return null;
      if (end.isBefore(until)) until = end;
    }
    return (plan: plan, until: until);
  }

  static DateTime? _actualExpiry(
      Map<String, dynamic> data, [SK2Transaction? transaction]) {
    final values = [
      data['expires_at'] ?? data['expires_at_ms'] ?? data['expiresAt'],
      transaction?.expirationDate,
    ].where((value) => value != null).map(_date).whereType<DateTime>().toList()
      ..sort();
    return values.firstOrNull;
  }

  Future<void> _grantVerifiedAccess(
      ({String plan, DateTime until}) access, PremiumMessage message,
      DateTime? actualExpiry) async {
    _refresh?.cancel();
    _renew?.cancel();
    _verifiedAt = DateTime.now();
    _validUntil = access.until;
    _checkedFreeAt = null;
    final uid = _accountUid;
    if (uid == null) return;
    final snapshot = LastVerifiedPremium(
        uid: uid, plan: access.plan, checkedAt: _verifiedAt!,
        expiresAt: actualExpiry);
    final generation = _accountGeneration;
    final validity = access.until.difference(_verifiedAt!);
    // Refresh an active session before the short validation window closes.
    // The deadline still revokes access if a network request stalls.
    if (validity >= const Duration(seconds: 110)) {
      _renew = Timer(const Duration(seconds: 90), () {
        if (!mounted || generation != _accountGeneration) return;
        unawaited(verifyPremiumWithServer(
            expectedUid: uid, expectedGeneration: generation));
      });
    }
    _refresh = Timer(validity, () {
      if (!mounted || generation != _accountGeneration) return;
      _clearAccess(loading: true);
      unawaited(verifyPremiumWithServer(
          expectedUid: uid, expectedGeneration: generation));
    });
    state = state.copyWith(
      isPremium: true,
      isSandboxUnlocked: false,
      activePlanId: access.plan,
      isLoading: false,
      isEntitlementPending: false,
      lastVerifiedPremium: snapshot,
      statusMessage: message,
    );
    try {
      await snapshot.save().timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('Premium snapshot: ${error.runtimeType}');
    }
  }

  Future<bool> verifyPremiumWithServer({
    bool allowLegacyClaim = false,
    String? expectedUid,
    int? expectedGeneration,
  }) async {
    if (!Platform.isIOS) return false;
    try {
      await _ensureAuthListener();
    } catch (_) {
      if (mounted) {
        _clearAccess(
            message: (t) => t.secureConnectionUnavailablePremiumUnverified);
      }
      return false;
    }
    if (!mounted) return false;
    final uid = AppStartupService.currentUid;
    _syncAccount(uid);
    if (uid == null) {
      _clearAccess(message: (t) => t.signInToHuzurToAccess);
      return false;
    }
    final generation = _accountGeneration;
    if ((expectedUid != null && uid != expectedUid) ||
        (expectedGeneration != null && generation != expectedGeneration)) {
      return false;
    }
    final pending = _verificationInFlight;
    if (!allowLegacyClaim && pending != null) {
      final verified = await pending;
      return verified && _sameAccount(uid, generation) && state.isPremium;
    }
    final revision = ++_verificationRevision;
    final request =
        _verifyForAccount(uid, generation, revision, allowLegacyClaim);
    _verificationInFlight = request;
    try {
      final verified = await request;
      return verified && _sameAccount(uid, generation) && state.isPremium;
    } finally {
      if (identical(_verificationInFlight, request)) {
        _verificationInFlight = null;
      }
    }
  }

  Future<bool> _verifyForAccount(
    String uid,
    int generation,
    int revision,
    bool allowLegacyClaim,
  ) async {
    bool current() => _sameVerification(uid, generation, revision);
    try {
      if (!state.isPremium) {
        state = state.copyWith(isEntitlementPending: true);
        try {
          final cached = await LastVerifiedPremium.load(uid)
              .timeout(const Duration(seconds: 3));
          if (!current()) return false;
          state = state.copyWith(
              lastVerifiedPremium: cached,
              clearLastVerifiedPremium: cached == null);
        } catch (_) {
          if (!current()) return false;
        }
      }
      Map<String, dynamic>? serverStatus;
      try {
        serverStatus = await _api.getMyPremiumStatus(expectedUid: uid);
      } catch (error) {
        // The account-status endpoint can fail independently of receipt verification.
        // Continue to StoreKit rather than misclassifying the account as standard.
        debugPrint('HUZUR_PREMIUM status lookup: ${error.runtimeType}');
      }
      if (!current()) return false;
      final access = serverStatus == null
          ? null
          : entitlement(serverStatus, uid: uid, now: DateTime.now());
      if (access != null) {
        await _grantVerifiedAccess(
            access, (t) => t.premiumVerifiedForYourHuzurAccount,
            _actualExpiry(serverStatus!));
        return true;
      }
      // A bare status flag needs receipt verification. Preserve only a previous
      // grant that has not reached its own deadline during a proactive refresh.
      if ((serverStatus != null && (serverStatus['is_premium'] != true ||
          serverStatus['verified'] == false ||
          serverStatus['revoked_at'] != null ||
          serverStatus['revoked'] == true ||
          serverStatus['is_active'] == false)) ||
          !state.isPremium ||
          !(_validUntil?.isAfter(DateTime.now()) ?? false)) {
        _clearAccess(loading: true);
      }

      final transactions = await SK2Transaction.currentEntitlements()
          .timeout(const Duration(seconds: 15));
      if (!current()) return false;
      final candidates = transactions
          .where((transaction) => _productIds.contains(transaction.productId))
          .toList();
      candidates.sort((a, b) {
        if (a.productId == kLifetimeId && b.productId != kLifetimeId) return -1;
        if (b.productId == kLifetimeId && a.productId != kLifetimeId) return 1;
        return _purchaseDateMillis(b).compareTo(_purchaseDateMillis(a));
      });
      for (final transaction in candidates) {
        if (!current()) return false;
        final receipt = transaction.receiptData;
        if (receipt == null || receipt.isEmpty) continue;
        try {
          final data = await _api.verifyPremiumTransaction(
            signedTransaction: receipt,
            allowLegacyClaim: allowLegacyClaim,
            expectedUid: uid,
          );
          if (!current()) return false;
          final confirmed = entitlement(data,
              uid: uid, now: DateTime.now(), transaction: transaction);
          if (confirmed != null) {
            await _grantVerifiedAccess(
                confirmed, (t) => t.premiumVerifiedWithAppleAndHuzur,
                _actualExpiry(data, transaction));
            return true;
          }
        } catch (error) {
          debugPrint('HUZUR_PREMIUM transaction check: ${error.runtimeType}');
        }
      }
      if (current()) {
        // Keep only a still-valid, already server-verified grant when the
        // status endpoint was unreachable. A definitive negative status above
        // has already cleared it. Never grant from local data alone.
        if (serverStatus == null && state.isPremium &&
            (_validUntil?.isAfter(DateTime.now()) ?? false)) {
          return true;
        }
        final revoked = serverStatus != null &&
            (serverStatus['revoked'] == true ||
                serverStatus['is_revoked'] == true ||
                serverStatus['revoked_at'] != null ||
                serverStatus['revocation_date'] != null ||
                serverStatus['expired'] == true);
        final knownStandard = candidates.isEmpty &&
            serverStatus != null && serverStatus['is_premium'] == false;
        if (revoked || knownStandard) {
          try {
            await LastVerifiedPremium.clearForAccount(uid)
                .timeout(const Duration(seconds: 3));
          } catch (_) {}
          if (!current()) return false;
        }
        _clearAccess(
            clearLastVerifiedPremium: revoked || knownStandard,
            message: candidates.isEmpty && knownStandard
                ? (t) => t.noActivePremiumOnThisHuzur
                : (t) => t.applePurchaseFoundButNotVerified);
        if (knownStandard) _checkedFreeAt = DateTime.now();
      }
      return false;
    } catch (error) {
      if (current()) {
        if (state.isPremium && (_validUntil?.isAfter(DateTime.now()) ?? false)) {
          return true;
        }
        _clearAccess(message: (t) => t.serverVerificationFailedTryAgain);
      }
      debugPrint('HUZUR_PREMIUM verification: ${error.runtimeType}');
      return false;
    }
  }

  Future<void> _initStoreKit() async {
    // Listen before Firebase or preferences I/O so early transaction events
    // are not lost during a cold launch. The handler verifies the account.
    if (Platform.isIOS) {
      try {
        _purchaseSub = _iap.purchaseStream.listen(
          _onPurchaseUpdate,
          onError: (Object error) {
            if (!mounted) return;
            state = state.copyWith(
              isLoading: false,
              statusMessage: (t) => t.appStorePaymentConnectionLost,
            );
          },
        );
      } catch (error) {
        debugPrint('HUZUR_PREMIUM listener: ${error.runtimeType}');
      }
    }
    // Eski yerel Premium bayrakları artık yetki kaynağı değildir.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('v50_verified_premium');
      await prefs.remove('v50_active_plan_id');
    } catch (_) {
      // Yerel önbellek temizlenemese de doğrulama bundan etkilenmez.
    }

    if (!mounted) return;
    // Start observing accounts without granting access from local StoreKit data.
    try {
      await _ensureAuthListener();
      if (AppStartupService.currentUid != null) {
        unawaited(verifyPremiumWithServer());
      }
    } catch (_) {
      if (mounted) _clearAccess(message: (t) => t.premiumConnectionNotReady);
    }

    if (!mounted) return;
    if (!Platform.isIOS) {
      state = state.copyWith(
        isPremium: false,
        activePlanId: 'free',
        isLoading: false,
        isEntitlementPending: false,
        storeAvailable: false,
        statusMessage: (t) => t.premiumPurchasesAreCurrentlyAvailableOn,
      );
      return;
    }

    try {
      final available =
          await _iap.isAvailable().timeout(const Duration(seconds: 15));
      if (!mounted) return;

      if (!available) {
        state = state.copyWith(
          storeAvailable: false,
          isLoading: false,
          statusMessage: state.isPremium ? null : (t) => t.appStoreUnavailable,
        );
        return;
      }

      final response = await _iap
          .queryProductDetails(_productIds)
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      final products = <String, ProductDetails>{};

      for (final product in response.productDetails) {
        if (_productIds.contains(product.id)) {
          products[product.id] = product;
        }
      }

      final base = _detectOffer(Platform.localeName);

      final liveOffer = RegionalOffer(
        localeCode: base.localeCode,
        regionLabel: base.regionLabel,
        currencySymbol: base.currencySymbol,
        monthlyPrice: products[kMonthlyId]?.price,
        annualPrice: products[kAnnualId]?.price,
        lifetimePrice: products[kLifetimeId]?.price,
      );

      state = state.copyWith(
        storeAvailable: true,
        storeProducts: products,
        regionalOffer: liveOffer,
        statusMessage: state.statusMessage ??
            (response.notFoundIDs.isNotEmpty
                ? (t) => t.somePremiumProductsAreMissingFrom
                : null),
      );
    } catch (error) {
      debugPrint('Store catalog: ${error.runtimeType}');
      if (!mounted) return;
      state = state.copyWith(
        storeAvailable: false,
        statusMessage:
            state.isPremium ? null : (t) => t.couldNotLoadAppStoreProducts,
      );
    }

    // Account verification is independent of the product catalog.
    if (mounted && _accountUid == null) {
      state = state.copyWith(isLoading: false);
    }
  }

  String? _mapPlanToStoreId(String planId) {
    switch (planId) {
      case 'monthly':
        return kMonthlyId;
      case 'annual':
        return kAnnualId;
      case 'lifetime':
        return kLifetimeId;
      default:
        return null;
    }
  }

  int _purchaseDateMillis(SK2Transaction transaction) {
    return int.tryParse(transaction.purchaseDate) ?? 0;
  }

  Future<bool> _refreshStoreKitEntitlements() => verifyPremiumWithServer();

  Future<void> activatePlan(String planId) async {
    if (state.isLoading) return;
    // Never use a previous Huzur account to authorize a new purchase.
    if (!Platform.isIOS) return;
    try {
      await _ensureAuthListener();
    } catch (_) {
      if (mounted) _clearAccess(message: (t) => t.secureConnectionNotReady);
      return;
    }
    if (!mounted) return;
    final purchaseUid = AppStartupService.currentUid;
    _syncAccount(purchaseUid);
    if (purchaseUid == null) {
      state = state.copyWith(statusMessage: (t) => t.signInWithAppleForHuzur);
      return;
    }
    final purchaseGeneration = _accountGeneration;

    final storeId = _mapPlanToStoreId(planId);

    if (storeId == null) {
      state = state.copyWith(
        statusMessage: (t) => t.invalidPremiumPlan,
      );
      return;
    }

    // Aynı aktif aboneliği tekrar satın alma isteği gönderme.
    if (state.isPremium &&
        (state.activePlanId == storeId || state.activePlanId == kLifetimeId)) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: state.activePlanId == kLifetimeId
            ? (t) => t.lifetimeAccessVerifiedForThisHuzur
            : (t) => t.thisHuzurAccountHasActivePremium,
      );
      return;
    }

    state = state.copyWith(
      isLoading: true,
      statusMessage: null,
    );

    try {
      final available =
          await _iap.isAvailable().timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;

      if (!available) {
        state = state.copyWith(
          isLoading: false,
          statusMessage: (t) => t.appStoreUnavailable,
        );
        return;
      }

      ProductDetails? product = state.storeProducts[storeId];

      if (product == null) {
        final response = await _iap
            .queryProductDetails(_productIds)
            .timeout(const Duration(seconds: 20));
        if (!mounted) return;
        if (!_sameAccount(purchaseUid, purchaseGeneration)) return;

        final refreshedProducts = <String, ProductDetails>{};

        for (final item in response.productDetails) {
          if (_productIds.contains(item.id)) {
            refreshedProducts[item.id] = item;
          }
        }

        state = state.copyWith(
          storeAvailable: true,
          storeProducts: refreshedProducts,
        );

        product = refreshedProducts[storeId];
      }

      if (product == null) {
        state = state.copyWith(
          isLoading: false,
          statusMessage: (t) => t.selectedPlanNotFoundInApp,
        );
        return;
      }

      await AppStartupService.ensureFirebaseReady().timeout(
        const Duration(seconds: 15),
      );

      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      if (FirebaseAuth.instance.currentUser == null) {
        state = state.copyWith(
          isLoading: false,
          statusMessage: (t) => t.signInWithAppleBeforePurchasing,
        );
        return;
      }

      // The stable UUID is persisted by the backend per Firebase UID.
      final accountToken =
          await _api.getPremiumAccountToken(expectedUid: purchaseUid).timeout(
                const Duration(seconds: 20),
              );

      debugPrint(
        'HUZUR_IAP purchase request: '
        'plan=$planId product=${product.id} price=${product.price}',
      );

      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      // StoreKit can acknowledge a purchase without posting an update.
      // Release only the busy indicator, never infer entitlement from a timer.
      _purchaseWatchdog?.cancel();
      _purchaseWatchdog = Timer(const Duration(minutes: 2), () {
        if (_sameAccount(purchaseUid, purchaseGeneration) &&
            state.isLoading &&
            _restoringGeneration == null) {
          state = state.copyWith(
              isLoading: false,
              statusMessage: (t) => t.waitingForApplePurchase);
        }
      });
      final started = await _iap
          .buyNonConsumable(
            purchaseParam: Sk2PurchaseParam(
              productDetails: product,
              applicationUserName: accountToken,
            ),
          )
          .timeout(const Duration(minutes: 2));

      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      if (!started) {
        _purchaseWatchdog?.cancel();
        state = state.copyWith(
          isLoading: false,
          statusMessage: (t) => t.couldNotOpenTheAppStore,
        );
      }
    } on PlatformException catch (error, stackTrace) {
      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      _purchaseWatchdog?.cancel();
      debugPrint(
        'HUZUR_IAP activatePlan failed: '
        'plan=$planId product=$storeId '
        'code=${error.code} message=${error.message} '
        'details=${error.details}\n$stackTrace',
      );

      final code = error.code;
      PremiumMessage message = (t) => t.appStoreRequestFailedCode(code);

      if (error.code == 'storekit_duplicate_product_object') {
        var hasPendingTransaction = false;

        try {
          final unfinished = await SK2Transaction.unfinishedTransactions();

          hasPendingTransaction = unfinished.any(
            (transaction) => transaction.productId == storeId,
          );

          await _refreshStoreKitEntitlements();
        } catch (diagnosticError, diagnosticStack) {
          debugPrint(
            'HUZUR_IAP unfinished transaction check failed: '
            '$diagnosticError\n$diagnosticStack',
          );
        }

        if (state.isPremium &&
            (state.activePlanId == storeId ||
                state.activePlanId == kLifetimeId)) {
          message = (t) => t.thisPlanIsAlreadyActiveOn;
        } else if (hasPendingTransaction) {
          message = (t) => t.anAppleTransactionIsPendingRestore;
        } else {
          message = (t) => t.appleReportsAnUnfinishedPurchaseRestore;
        }
      } else {
        final details =
            '${error.message ?? ''} ${error.details ?? ''}'.toLowerCase();

        if (details.contains('3532') ||
            details.contains('already subscribed') ||
            details.contains('itemalreadyowned')) {
          try {
            await _refreshStoreKitEntitlements();
          } catch (error) {
            debugPrint('StoreKit refresh: ${error.runtimeType}');
          }

          message = state.isPremium
              ? (t) => t.aHuzurPlanIsAlreadyActive
              : (t) => t.appleFoundAnExistingPurchaseRestore;
        }
      }

      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      state = state.copyWith(
        isLoading: false,
        statusMessage: message,
      );
    } catch (error, stackTrace) {
      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      _purchaseWatchdog?.cancel();
      debugPrint(
        'HUZUR_IAP unexpected purchase error: $error\n$stackTrace',
      );

      state = state.copyWith(
        isLoading: false,
        statusMessage: (t) => t.couldNotStartAppStorePurchase,
      );
    }
  }

  Future<void> _onPurchaseUpdate(List<PurchaseDetails> detailsList) async {
    try {
      await _ensureAuthListener();
    } catch (error) {
      debugPrint('Purchase session: ${error.runtimeType}');
      return;
    }
    if (!mounted) return;
    final uid = AppStartupService.currentUid;
    _syncAccount(uid);
    if (uid == null) return;
    final generation = _accountGeneration;
    for (final purchase in detailsList) {
      if (!_sameAccount(uid, generation)) return;
      if (!_productIds.contains(purchase.productID)) continue;
      _purchaseWatchdog?.cancel();
      switch (purchase.status) {
        case PurchaseStatus.pending:
          // Ask to Buy can take days. StoreKit will send another event.
          state = state.copyWith(
            isLoading: false,
            statusMessage: (t) => t.waitingForApplePurchase,
          );
          break;
        case PurchaseStatus.error:
        case PurchaseStatus.canceled:
          state = state.copyWith(
            isLoading: false,
            statusMessage: (t) => t.applePurchaseIncomplete,
          );
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          // Unsolicited StoreKit restore events must not claim old purchases.
          // Only the explicitly initiated restore flow allows legacy claims.
          bool exactPurchaseVerified = false;
          try {
            final transactions = await SK2Transaction.currentEntitlements()
                .timeout(const Duration(seconds: 15));
            for (final transaction in transactions) {
              if (!_sameAccount(uid, generation)) return;
              if (transaction.productId != purchase.productID) continue;
              final receipt = transaction.receiptData;
              if (receipt == null || receipt.isEmpty) continue;
              try {
                final data = await _api.verifyPremiumTransaction(
                  signedTransaction: receipt,
                  expectedUid: uid,
                );
                if (!_sameAccount(uid, generation)) return;
                if (entitlement(data,
                        uid: uid,
                        now: DateTime.now(),
                        transaction: transaction) !=
                    null) {
                  exactPurchaseVerified = true;
                  break;
                }
              } catch (error) {
                debugPrint('Transaction verification: ${error.runtimeType}');
              }
            }
          } catch (error) {
            debugPrint('StoreKit entitlements: ${error.runtimeType}');
          }
          if (!_sameAccount(uid, generation)) return;
          if (exactPurchaseVerified && purchase.pendingCompletePurchase) {
            try {
              await _iap
                  .completePurchase(purchase)
                  .timeout(const Duration(seconds: 25));
            } catch (error) {
              debugPrint('Purchase completion: ${error.runtimeType}');
            }
          }
          if (!_sameAccount(uid, generation)) return;
          // Re-read the account's canonical entitlement after the transaction.
          // Invalidate earlier status requests rather than publishing a stale result.
          if (_restoringGeneration != generation) {
            await verifyPremiumWithServer();
            if (exactPurchaseVerified &&
                _sameAccount(uid, generation) &&
                !state.isPremium) {
              await verifyPremiumWithServer();
            }
          }
          break;
      }
    }
  }

  Future<void> restorePurchases() async {
    if (!Platform.isIOS) return;
    try {
      await _ensureAuthListener();
    } catch (_) {
      if (mounted) _clearAccess(message: (t) => t.secureConnectionNotReady);
      return;
    }
    if (!mounted) return;
    final uid = AppStartupService.currentUid;
    _syncAccount(uid);
    if (uid == null) {
      _clearAccess(message: (t) => t.signInToHuzurToRestore);
      return;
    }
    final generation = _accountGeneration;
    if (_restoringGeneration == generation) return;
    _restoringGeneration = generation;
    state = state.copyWith(
      isLoading: true,
      statusMessage: (t) => t.checkingApplePurchases,
    );
    try {
      await _iap.restorePurchases().timeout(const Duration(minutes: 2));
      if (!_sameAccount(uid, generation)) return;
      await verifyPremiumWithServer(
        allowLegacyClaim: true,
        expectedUid: uid,
        expectedGeneration: generation,
      );
    } catch (_) {
      if (_sameAccount(uid, generation)) {
        _clearAccess(message: (t) => t.couldNotRestorePurchasesTryAgain);
      }
    } finally {
      if (_restoringGeneration == generation) _restoringGeneration = null;
    }
  }

  static RegionalOffer _detectOffer(String locale) {
    final lower = locale.toLowerCase();

    if (lower.contains('tr')) {
      return const RegionalOffer(
        localeCode: 'tr_TR',
        regionLabel: 'Türkiye',
        currencySymbol: 'TL',
        monthlyPrice: null,
        annualPrice: null,
        lifetimePrice: null,
      );
    }

    return const RegionalOffer(
      localeCode: 'en_US',
      regionLabel: 'Global',
      currencySymbol: 'USD',
      monthlyPrice: null,
      annualPrice: null,
      lifetimePrice: null,
    );
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _renew?.cancel();
    _purchaseWatchdog?.cancel();
    _authSub?.cancel();
    _purchaseSub?.cancel();
    _verificationRevision++;
    _api.close();
    super.dispose();
  }
}
