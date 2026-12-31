import '../../l10n/language.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_startup_service.dart';
import 'huzur_api_service.dart';
import 'play_entitlements.dart';

// Resolve messages at display time so a locale change never requires
// invalidating an account or querying StoreKit again.
typedef PremiumMessage = String Function(AppLocalizations text);

// Preserve Apple's localized string, including spacing and bidi marks. No
// numeric conversion or reformatting based on the phone or interface language.
typedef StoreKitPrice = ({
  String displayName,
  String description,
  String displayPrice,
  String currencyCode,
  String currencySymbol,
  String locale,
});

class StoreKitCatalog {
  const StoreKitCatalog._(this.products, this.storefront, this.canPay);
  static const empty = StoreKitCatalog._({}, '', false);
  final Map<String, StoreKitPrice> products;
  final String storefront;
  final bool canPay;
  bool get complete =>
      products.length == PremiumServiceNotifier._productIds.length;

  static StoreKitCatalog decode(Object? data) {
    if (data is! Map || data['products'] is! List) {
      throw const FormatException('Missing StoreKit product list');
    }
    final products = <String, StoreKitPrice>{};
    final duplicates = <String>{};
    for (final row in data['products'] as List) {
      if (row is! Map) continue;
      final id = row['id'];
      if (id is! String || !PremiumServiceNotifier._productIds.contains(id)) {
        continue;
      }
      final price = row['displayPrice'];
      if (price is! String || price.trim().isEmpty) continue;
      if (products.containsKey(id)) duplicates.add(id);
      String text(String key) => row[key] is String ? row[key] as String : '';
      products[id] = (
        displayName: text('displayName'),
        description: text('description'),
        displayPrice: price,
        currencyCode: text('currencyCode'),
        currencySymbol: text('currencySymbol'),
        locale: text('locale')
      );
    }
    for (final id in duplicates) {
      products.remove(id);
    }
    return StoreKitCatalog._(
        Map.unmodifiable(products),
        data['storefront'] is String ? data['storefront'] as String : '',
        data['canMakePayments'] == true);
  }

  // One bounded retry for a cold, empty or incomplete storefront response.
  // Never join two snapshots from possibly different Apple storefronts.
  static Future<StoreKitCatalog> load(
    Future<Object?> Function() query, {
    required bool Function() alive,
    Duration timeout = const Duration(seconds: 15),
    Duration delay = const Duration(milliseconds: 700),
  }) async {
    var catalog = empty;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt != 0) await Future<void>.delayed(delay);
      if (!alive()) return empty;
      try {
        catalog = decode(await query().timeout(timeout));
        if (catalog.complete) break;
      } catch (error) {
        debugPrint('StoreKit catalog: ${error.runtimeType}');
      }
    }
    return catalog;
  }

  RegionalOffer get offer {
    final first = products.values.firstOrNull;
    return RegionalOffer(
      localeCode: first?.locale ?? '',
      regionLabel: storefront,
      currencySymbol: first?.currencySymbol ?? '',
      monthlyPrice: products[PremiumServiceNotifier.kMonthlyId]?.displayPrice,
      annualPrice: products[PremiumServiceNotifier.kAnnualId]?.displayPrice,
      lifetimePrice: products[PremiumServiceNotifier.kLifetimeId]?.displayPrice,
    );
  }
}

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

/// The last StoreKit-confirmed plan is cached for account-scoped presentation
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
      (expiresAt?.isAfter(now) ?? (plan == PremiumServiceNotifier.kLifetimeId));

  static String _key(String uid) =>
      'huzur.premium.last_verified.v1.${base64Url.encode(utf8.encode(uid))}';

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'plan': plan,
        'checkedAt': checkedAt.toUtc().toIso8601String(),
        'expiresAt': expiresAt?.toUtc().toIso8601String(),
      };

  static LastVerifiedPremium? decode(String raw, String uid, DateTime now) {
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
    final cached =
        previous == null ? null : decode(previous, uid, DateTime.now());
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
  // Not a StoreKit product. Never serialize this short-lived session role.
  static const developerAccess = 'ios-developer-v1';
  bool get isDeveloper => isPremium && activePlanId == developerAccess;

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
  final bool catalogLoading;
  final String activePlanId;
  final PremiumMessage? statusMessage;
  final RegionalOffer regionalOffer;
  final Map<String, StoreKitPrice> storeProducts;

  const PremiumState({
    bool isPremium = false,
    this.accountUid,
    this.isSandboxUnlocked = false,
    this.isLoading = false,
    this.isEntitlementPending = false,
    this.lastVerifiedPremium,
    this.storeAvailable = false,
    this.catalogLoading = false,
    required this.activePlanId,
    this.statusMessage,
    required this.regionalOffer,
    this.storeProducts = const {},
  }) : isPremium = isPremium && accountUid != null && accountUid != '';

  PremiumState withCatalog(StoreKitCatalog catalog) => copyWith(
        catalogLoading: false,
        storeAvailable: catalog.canPay && catalog.products.isNotEmpty,
        storeProducts: catalog.products,
        regionalOffer: catalog.offer,
        statusMessage: statusMessage,
      );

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
    bool? catalogLoading,
    String? activePlanId,
    PremiumMessage? statusMessage,
    RegionalOffer? regionalOffer,
    Map<String, StoreKitPrice>? storeProducts,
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
      catalogLoading: catalogLoading ?? this.catalogLoading,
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

  static const _storeKitBridge =
      MethodChannel('com.ilahi.tefekkur/native_bridge');

  Timer? _updateDebounce;
  StreamSubscription<User?>? _authSub;
  Future<void>? _authSetup;
  String? _accountUid;
  bool _accountInitialized = false;
  int _accountGeneration = 0;
  int _verificationRevision = 0;
  Timer? _refresh;
  Timer? _renew;
  int? _operationGeneration;
  DateTime? _validUntil;
  DateTime? _verifiedAt;
  DateTime? _checkedFreeAt;
  final _play = PlayEntitlements();
  static const _localKeys = {
    'monthly': kMonthlyId,
    'annual': kAnnualId,
    'lifetime': kLifetimeId
  };
  Timer? _playTimeout;
  bool get _busy => _operationGeneration != null;
  Future<bool>? _verificationInFlight;

  // The verified StoreKit entitlement is scoped to the current signed-in session.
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

  void _clearAccess(
      {PremiumMessage? message,
      bool loading = false,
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
      isLoading: loading || _busy,
      isEntitlementPending: loading,
      clearLastVerifiedPremium: clearLastVerifiedPremium,
      statusMessage: message,
    );
  }

  void _syncAccount(String? uid) {
    if (!mounted || (_accountInitialized && _accountUid == uid)) return;
    _accountInitialized = true;
    _accountUid = uid;
    _playTimeout?.cancel();
    _accountGeneration++;
    _verificationRevision++;
    _verificationInFlight = null;
    _operationGeneration = null;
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
    await AppStartupService.ensureFirebaseCoreReady().timeout(
      const Duration(seconds: 15),
    );
    if (!mounted || _authSub != null) return;
    _syncAccount(AppStartupService.currentUid);
    _authSub = AppStartupService.authChanges().listen((user) {
      if (!mounted) return;
      final uid = AppStartupService.accountUid(user);
      if (uid != AppStartupService.currentUid) return;
      final changed = !_accountInitialized || _accountUid != uid;
      _syncAccount(uid);
      if (changed && uid != null) {
        unawaited(verifyStoreKitPremium());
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
            regionalOffer: StoreKitCatalog.empty.offer,
          ),
        ) {
    unawaited(_initStoreKit());
  }

  // Absence of a verified subscription after a StoreKit error is not proof
  // of standard membership. A guest or a confirmed free account may opt in.
  bool get canOfferReward {
    if (!mounted ||
        !_accountInitialized ||
        _accountUid != AppStartupService.currentUid ||
        state.isLoading ||
        state.isEntitlementPending ||
        state.hasLastVerifiedPremium ||
        state.isPremium) {
      return false;
    }
    return _accountUid == null || _checkedFreeAt != null;
  }

  Future<bool> ensurePremiumAccess() async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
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
      return await verifyStoreKitPremium();
    } catch (error) {
      if (mounted) _clearAccess();
      debugPrint('Premium verification: ${error.runtimeType}');
      return false;
    }
  }

  // StoreKit ownership and developer access are validated independently.
  Future<bool> ensureStoreKitPremiumAccess() => Platform.isIOS
      ? verifyStoreKitPremium(expectedUid: AppStartupService.currentUid)
      : ensurePremiumAccess();

  static DateTime? _date(Object? raw) {
    final n = int.tryParse(raw.toString());
    if (n == null) {
      return raw is String && raw.contains('T') ? DateTime.tryParse(raw) : null;
    }
    if (n <= 0 || n > 8640000000000000) return null;
    return DateTime.fromMillisecondsSinceEpoch(n < 100000000000 ? n * 1000 : n);
  }

  // Validate server status and expiry before intersecting it with StoreKit.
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
            !{'active', 'verified', 'grace_period', 'billing_grace_period'}
                .contains(data['status'])) ||
        (data['uid'] != null && data['uid'] != uid) ||
        (data['firebase_uid'] != null && data['firebase_uid'] != uid) ||
        (transaction != null &&
            (transaction.productId != plan ||
                transaction.error != null ||
                (transaction.receiptData?.isEmpty ?? true)))) {
      return null;
    }
    var until = now.add(const Duration(minutes: 2));
    final inGrace =
        {'grace_period', 'billing_grace_period'}.contains(data['status']);
    final expiry = inGrace
        ? data['grace_expires_at'] ?? data['grace_expires_at_ms']
        : data['expires_at'] ?? data['expires_at_ms'] ?? data['expiresAt'];
    if (inGrace && (plan == kLifetimeId || expiry == null)) return null;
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

  // Only called with rows from the native verified StoreKit bridge.
  // currentEntitlements includes active subscriptions in Apple's grace period.
  static ({String plan, DateTime until, DateTime? expiresAt})?
      storeKitEntitlement(Map<Object?, Object?> row, DateTime now) {
    final plan = row['productId'];
    if (plan is! String || !_productIds.contains(plan)) return null;
    if (row['revoked'] == true ||
        row['isUpgraded'] == true ||
        row['verified'] == false ||
        row['revocationDate'] != null) {
      return null;
    }
    final start = _date(row['purchasedAt']);
    if (row['purchasedAt'] != null && (start == null || start.isAfter(now))) {
      return null;
    }
    var expiry = _date(row['expiresAt']);
    var until = now.add(const Duration(minutes: 2));
    if (plan != kLifetimeId) {
      if (expiry == null) return null;
      if (!expiry.isAfter(now)) {
        final end = _date(row['graceExpiresAt']);
        if (row['gracePeriod'] != true || end == null || !end.isAfter(now)) {
          return null;
        }
        expiry = end;
      }
      if (expiry.isBefore(until)) {
        until = expiry;
      }
    }
    return (plan: plan, until: until, expiresAt: expiry);
  }

  // Only current transactions compete. A longer expiry is not evidence that
  // Apple has switched an account to a newly selected plan.
  static Map<Object?, Object?>? activeRow(
      Iterable<Map<Object?, Object?>> rows, DateTime now) {
    Map<Object?, Object?>? best;
    for (final row in rows) {
      if (storeKitEntitlement(row, now) == null) continue;
      if (row['productId'] == kLifetimeId) return row;
      if (best == null ||
          (_date(row['purchasedAt'])?.millisecondsSinceEpoch ?? 0) >
              (_date(best['purchasedAt'])?.millisecondsSinceEpoch ?? 0)) {
        best = row;
      }
    }
    return best;
  }

  static Future<List<Map<Object?, Object?>>> _nativeEntitlements(
      {bool proof = false}) async {
    final rows = await _storeKitBridge.invokeListMethod<Object?>(
        'verifiedPremiumEntitlements',
        {'includeProof': proof}).timeout(const Duration(seconds: 15));
    if (rows == null) throw StateError('Missing StoreKit response');
    return rows.map((row) {
      if (row is! Map || row['verified'] != true) {
        throw PlatformException(code: 'STOREKIT_UNVERIFIED');
      }
      return Map<Object?, Object?>.from(row);
    }).toList();
  }

  /// StoreKit is scoped to the device's media account. Accept only an exact
  /// match to a still-active transaction owned by this Huzur session.
  static List<Map<Object?, Object?>> ownedStoreRows(
      List<Map<Object?, Object?>> rows,
      Map<String, dynamic> result, String uid, DateTime now) {
    final env = result['environment'];
    final owned = result['entitlements'];
    if (uid.isEmpty || result['uid'] != uid || owned is! List ||
        !const {'Production', 'Sandbox'}.contains(env)) {
      throw const FormatException('Ownership response');
    }
    return rows.where((row) {
      final original = row['originalId'];
      final transaction = row['transactionId'];
      if (row['verified'] != true || !validAppleId(original) ||
          !validAppleId(transaction) ||
          row['storeEnvironment'] != env ||
          storeKitEntitlement(row, now) == null) {
        return false;
      }
      return owned.any((item) => item is Map<String, dynamic> &&
          item['transaction_id'] == transaction &&
          item['original_transaction_id'] == original &&
          item['environment'] == env && item['uid'] == uid &&
          item['product_id'] == row['productId'] &&
          item['status'] != null &&
          entitlement(item, uid: uid, now: now) != null);
    }).toList();
  }

  // Signed proof is transient and only used for purchase, restore or bound recovery.
  static Future<List<Map<Object?, Object?>>> communityProof(
      String expectedUid) async {
    if (!Platform.isIOS || AppStartupService.currentUid != expectedUid) {
      return const [];
    }
    final rows = await _nativeEntitlements(proof: true);
    if (AppStartupService.currentUid != expectedUid) return const [];
    return rows;
  }

  // Preserve the local plan preference, but retain other current transactions.
  // Never cache or log the signed representations.
  static List<Map<Object?, Object?>> communityCandidates(
      Iterable<Map<Object?, Object?>> rows, DateTime now) {
    final seen = <String>{};
    final candidates = rows.where((row) {
      final proof = row['signedTransaction'];
      final id = row['transactionId'];
      // Same envelope limits as FastAPI. Only Apple can verify the contents.
      return proof is String &&
          proof.length >= 100 &&
          proof.length <= 100000 &&
          _compactJws.hasMatch(proof) &&
          row['hasAppAccountToken'] is bool &&
          validAppleId(row['originalId']) &&
          validAppleId(id) &&
          storeKitEntitlement(row, now) != null &&
          seen.add(id as String);
    }).toList();
    final preferred = activeRow(candidates, now);
    if (preferred != null && preferred != candidates.first) {
      candidates.remove(preferred);
      candidates.insert(0, preferred);
    }
    return candidates;
  }

  static final _compactJws =
      RegExp(r'^[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+$');

  static bool validAppleId(Object? id) =>
      id is String && RegExp(r'^[1-9][0-9]*$').hasMatch(id);

  // Only consume the authenticated, private /ios/ownership contract.
  // In particular a public is_developer flag is never an access credential.
  static bool developerAccessFor(Map<String, dynamic> response, String uid) {
    final grant = response['developer_access'];
    return uid.trim().isNotEmpty &&
        response['uid'] == uid &&
        const {'Production', 'Sandbox'}.contains(response['environment']) &&
        response['entitlements'] is List &&
        grant is Map<String, dynamic> &&
        grant['purpose'] == PremiumState.developerAccess &&
        grant['ad_free'] == true &&
        grant['ttl'] is int &&
        grant['ttl'] == 120;
  }

  void _grantDeveloper(String uid) {
    _scheduleWindow(uid, DateTime.now().add(const Duration(seconds: 120)));
    state = state.copyWith(
      isPremium: true, isSandboxUnlocked: false,
      activePlanId: PremiumState.developerAccess, isLoading: _busy,
      isEntitlementPending: false, clearLastVerifiedPremium: true,
    );
  }

  void _scheduleWindow(String uid, DateTime until) {
    _refresh?.cancel();
    _renew?.cancel();
    _verifiedAt = DateTime.now();
    _validUntil = until;
    _checkedFreeAt = null;
    final generation = _accountGeneration;
    final validity = until.difference(_verifiedAt!);
    // Refresh an active session before the short validation window closes.
    // The deadline still revokes access if a network request stalls.
    if (validity >= const Duration(seconds: 110)) {
      _renew = Timer(const Duration(seconds: 90), () {
        if (!mounted || generation != _accountGeneration) return;
        unawaited(verifyStoreKitPremium(
            expectedUid: uid, expectedGeneration: generation));
      });
    }
    _refresh = Timer(validity, () {
      if (!mounted || generation != _accountGeneration) return;
      _clearAccess(loading: true);
      unawaited(verifyStoreKitPremium(
          expectedUid: uid, expectedGeneration: generation));
    });
  }

  Future<void> _grantVerifiedAccess(({String plan, DateTime until}) access,
      PremiumMessage message, DateTime? actualExpiry) async {
    final uid = _accountUid;
    if (uid == null) return;
    _scheduleWindow(uid, access.until);
    final snapshot = LastVerifiedPremium(
        uid: uid,
        plan: access.plan,
        checkedAt: _verifiedAt!,
        expiresAt: actualExpiry);
    state = state.copyWith(
      isPremium: true,
      isSandboxUnlocked: false,
      activePlanId: access.plan,
      isLoading: _busy,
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

  Future<bool> verifyStoreKitPremium({
    String? expectedUid,
    int? expectedGeneration,
  }) async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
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
    if (pending != null) {
      final verified = await pending;
      return verified && _sameAccount(uid, generation) && state.isPremium;
    }
    final revision = ++_verificationRevision;
    final request = _verifyForAccount(uid, generation, revision);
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

  // No JWS or purchase token is persisted. On startup and paywall entry,
  // re-read StoreKit and reconcile only this account's signed transactions.
  static bool recoverable(Map<Object?, Object?> row, String token, String? environment) =>
      row['verified']==true && row['hasAppAccountToken']==true &&
      validToken(token) && row['accountToken'] is String &&
      (row['accountToken'] as String).toLowerCase()==token.toLowerCase() &&
      const {'Sandbox','Production'}.contains(environment) &&
      row['storeEnvironment']==environment;

  // A linked monthly subscription may coexist with an interrupted lifetime
  // upgrade. Only reconcile missing native transactions from this store.
  static Set<String> missingTransactions(
      List<Map<Object?, Object?>> rows,
      Map<String, dynamic> ownership, String uid, DateTime now) {
    final owned = ownedStoreRows(rows, ownership, uid, now)
        .map((row) => row['transactionId']).toSet();
    return {
      for (final row in rows)
        if (row['verified'] == true &&
            row['storeEnvironment'] == ownership['environment'] &&
            validAppleId(row['originalId']) && validAppleId(row['transactionId']) &&
            !owned.contains(row['transactionId']) &&
            storeKitEntitlement(row, now) != null)
          row['transactionId'] as String,
    };
  }

  DateTime? _lastRepair;
  String? _lastRepairUid;
  Future<bool> retryInterruptedPurchase() async {
    if(!Platform.isIOS || !mounted || _busy) return false;
    _lastRepair=null;
    return verifyStoreKitPremium();
  }

  Future<bool> _verifyForAccount(
    String uid,
    int generation,
    int revision,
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
      if (Platform.isAndroid) {
        final response = await _play
            .refresh(uid, current)
            .timeout(const Duration(seconds: 35));
        if (!current()) return false;
        final plan = _localKeys[response['plan']];
        final ttl = response['ttl'];
        if (response['verified'] == true &&
            plan != null &&
            ttl is int &&
            ttl > 0 &&
            ttl <= 600) {
          final end = DateTime.now().add(Duration(seconds: ttl.clamp(1, 120)));
          await _grantVerifiedAccess(
              (plan: plan, until: end), (t) => t.verifiedDevice, null);
          return true;
        }
        _clearAccess(clearLastVerifiedPremium: true);
        _checkedFreeAt = DateTime.now();
        return false;
      }
      // A developer does not need a device purchase. Reuse the same read for
      // normal purchase matching. Never trust the feed, a username or prefs.
      Map<String, dynamic>? snapshot;
      final probe = HuzurApiService();
      try {
        await AppStartupService.ensureFirebaseReady();
        if (!current()) return false;
        snapshot = await probe.iosOwnership(uid);
      } on HuzurApiException catch (error) {
        if (!current()) return false;
        if (error.statusCode == 401 || error.statusCode == 403) {
          _clearAccess(clearLastVerifiedPremium: true);
        }
      } catch (_) {
        if (!current()) return false;
      } finally {
        probe.close();
      }
      if (!current()) return false;
      if (snapshot != null && developerAccessFor(snapshot, uid)) {
        _grantDeveloper(uid);
        return true;
      }
      if (state.isDeveloper) {
        if (snapshot == null && (_validUntil?.isAfter(DateTime.now()) ?? false)) {
          return true;
        }
        _clearAccess(loading: true, clearLastVerifiedPremium: true);
      }
      final rows = await _nativeEntitlements();
      if (!current()) return false;
      final hasDevicePurchase = activeRow(rows, DateTime.now()) != null;
      if (hasDevicePurchase) {
        if (snapshot == null) throw const FormatException('Ownership unavailable');
        var ownership = snapshot;
        final api = HuzurApiService();
        try {
          final now = DateTime.now();
          final missing = missingTransactions(rows, ownership, uid, now);
          if (!_busy && missing.isNotEmpty &&
              (_lastRepairUid != uid || _lastRepair == null ||
               now.difference(_lastRepair!) > const Duration(minutes: 2))) {
            _lastRepair = now;
            _lastRepairUid = uid;
            try {
              final token = await api.getPremiumAccountToken(expectedUid: uid)
                  .timeout(const Duration(seconds: 12));
              if (!current()) return false;
              if (validToken(token)) {
                await api.syncPurchases(uid, recoveryToken: token,
                    missing: missing, environment: ownership['environment'] as String)
                    .timeout(const Duration(seconds: 30));
                if (!current()) return false;
                ownership = await api.iosOwnership(uid);
              }
            } catch (_) {
              // Do not lose an independently verified plan during an upgrade.
              // No grant is ever made for an unconfirmed purchase.
              if (!current()) return false;
              if (ownedStoreRows(rows, ownership, uid, now).isEmpty) rethrow;
            }
          }
        } finally {
          api.close();
        }
        if (!current()) return false;
        final now = DateTime.now();
        final active = activeRow(ownedStoreRows(rows, ownership, uid, now), now);
        if (active != null) {
          final grant = storeKitEntitlement(active, now)!;
          final remote = (ownership['entitlements'] as List)
              .cast<Map<String, dynamic>>().firstWhere((item) =>
                  item['original_transaction_id'] == active['originalId'] &&
                  item['transaction_id'] == active['transactionId']);
          final server = entitlement(remote, uid: uid, now: now)!;
          final until = server.until.isBefore(grant.until)
              ? server.until : grant.until;
          await _grantVerifiedAccess((plan: grant.plan, until: until),
              (t) => t.iosPlanLinked, grant.expiresAt);
          return current() && state.isPremium;
        }
      }
      try {
        await LastVerifiedPremium.clearForAccount(uid)
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
      if (!current()) return false;
      _clearAccess(
          clearLastVerifiedPremium: true,
          message: (t) => hasDevicePurchase ? t.iosPlanNotLinked : t.noActivePremiumOnThisHuzur);
      _checkedFreeAt = DateTime.now();
      return false;
    } catch (error) {
      if (current()) {
        if (error is PlatformException && error.code == 'STOREKIT_UNVERIFIED') {
          _clearAccess(
              clearLastVerifiedPremium: true,
              message: (t) => t.serverVerificationFailedTryAgain);
          return false;
        }
        if (state.isPremium &&
            (_validUntil?.isAfter(DateTime.now()) ?? false)) {
          return true;
        }
        _clearAccess(message: (t) => t.serverVerificationFailedTryAgain);
      }
      debugPrint('HUZUR_PREMIUM verification: ${error.runtimeType}');
      return false;
    }
  }

  void _invalidateVerification() {
    _verificationRevision++;
    _verificationInFlight = null;
    _checkedFreeAt = null;
  }

  Future<bool> refreshFromApple() {
    if (!mounted || _busy) return Future.value(false);
    _invalidateVerification();
    return verifyStoreKitPremium();
  }

  Future<void> _initStoreKit() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (Platform.isAndroid) {
      _play.listen((items) {
        if (!mounted) return;
        _playTimeout?.cancel();
        _operationGeneration = null;
        _invalidateVerification();
        state = state.copyWith(isLoading: false);
        unawaited(verifyStoreKitPremium());
      });
      unawaited(reloadCatalog());
    }
    if (Platform.isIOS) {
      _storeKitBridge.setMethodCallHandler((call) async {
        if (!mounted || call.method != 'premiumEntitlementsChanged') return;
        _updateDebounce?.cancel();
        _updateDebounce = Timer(const Duration(milliseconds: 150), () {
          if (mounted && !_busy) unawaited(refreshFromApple());
        });
      });
    }
    unawaited(_cleanLegacyFlags()
        .timeout(const Duration(seconds: 3), onTimeout: () {}));
    try {
      await _ensureAuthListener();
      if (mounted && AppStartupService.currentUid != null) {
        unawaited(verifyStoreKitPremium());
      }
    } catch (_) {
      if (mounted) _clearAccess(message: (t) => t.premiumConnectionNotReady);
    }
    if (mounted && Platform.isAndroid && AppStartupService.currentUid == null) {
      state = state.copyWith(
          isLoading: false,
          isEntitlementPending: false,
          statusMessage: (t) => t.signInToHuzurToAccess);
    }
  }

  Future<void> _cleanLegacyFlags() async {
    // Eski yerel Premium bayrakları artık yetki kaynağı değildir.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('v50_verified_premium');
      await prefs.remove('v50_active_plan_id');
    } catch (_) {
      // Yerel önbellek temizlenemese de doğrulama bundan etkilenmez.
    }
  }

  Future<void> reloadCatalog() async {
    if (!mounted || state.catalogLoading) return;
    if (Platform.isAndroid) {
      state = state.copyWith(catalogLoading: true);
      var catalog = StoreKitCatalog.empty;
      try {
        catalog = StoreKitCatalog.decode(await _play.catalog(_localKeys));
      } catch (_) {
        if (mounted) {
          state = state.copyWith(statusMessage: (t) => t.playUnavailable);
        }
      }
      if (mounted) state = state.withCatalog(catalog);
      return;
    }
    if (!Platform.isIOS) return;
    state = state.copyWith(
        catalogLoading: true, statusMessage: state.statusMessage);
    final catalog = await StoreKitCatalog.load(
      () => _storeKitBridge.invokeMethod<Object?>('premiumProductCatalog'),
      alive: () => mounted,
    );
    // Merge into the latest state so a purchase, restore or account change
    // that finished while prices loaded can never be rolled back.
    if (mounted) state = state.withCatalog(catalog);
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

  static bool validToken(String? token) =>
      token != null &&
      RegExp(r'^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$',
              caseSensitive: false)
          .hasMatch(token);

  Future<void> activatePlan(String planId,
      {String? accountToken, String? tokenOwner}) {
    if (state.isDeveloper) return Future.value();
    final id = _mapPlanToStoreId(planId);
    if (id == null ||
        state.catalogLoading ||
        !state.storeAvailable ||
        !state.storeProducts.containsKey(id)) {
      state = state.copyWith(
          statusMessage: (t) =>
              id == null ? t.invalidPremiumPlan : t.storePriceUnavailable);
      return Future.value();
    }
    if (state.isPremium &&
        (state.activePlanId == id || state.activePlanId == kLifetimeId)) {
      state = state.copyWith(statusMessage: (t) => t.activeOnYourAccount);
      return Future.value();
    }
    if (Platform.isAndroid) return _playOperation(planId);
    return _perform('purchasePremiumProduct',
        product: id, token: tokenOwner == _accountUid ? accountToken : null);
  }

  Future<void> _playOperation(String? plan) async {
    if (_busy || !mounted) return;
    final uid = AppStartupService.currentUid;
    if (uid == null || uid != _accountUid) {
      state = state.copyWith(statusMessage: (t) => t.signInToHuzurToAccess);
      return;
    }
    final generation = _accountGeneration;
    _operationGeneration = generation;
    bool current() =>
        _sameAccount(uid, generation) && _operationGeneration == generation;
    state = state.copyWith(isLoading: true);
    void finish(PremiumMessage? message) {
      if (!current()) return;
      _operationGeneration = null;
      state = state.copyWith(isLoading: false, statusMessage: message);
    }

    try {
      if (plan == null) {
        _invalidateVerification();
        final granted = await verifyStoreKitPremium(
            expectedUid: uid, expectedGeneration: generation);
        finish(granted
            ? (t) => t.premiumVerifiedForYourHuzurAccount
            : (t) => t.playPending);
        return;
      }
      final active = _localKeys.entries
          .where((e) => e.value == state.activePlanId)
          .firstOrNull
          ?.key;
      await _play.buy(uid, plan, active, current);
      if (current()) {
        _playTimeout = Timer(
            const Duration(minutes: 2), () => finish((t) => t.playPending));
      }
    } catch (_) {
      finish((t) => t.playUnavailable);
    }
  }

  Future<void> restorePurchases() => Platform.isAndroid
      ? _playOperation(null)
      : _perform('syncPremiumPurchases');

  Future<void> manageAppleSubscriptions() async {
    if (!Platform.isAndroid) return _perform('managePremiumSubscriptions');
    try {
      final ok = await const MethodChannel('com.ilahi.tefekkur/native_bridge')
          .invokeMethod<bool>('openExternalUrl', {
        'url': 'https://play.google.com/store/account/subscriptions'
      }).timeout(const Duration(seconds: 10));
      if (ok != true) throw StateError('Play');
    } catch (_) {
      if (mounted) {
        state = state.copyWith(statusMessage: (t) => t.playUnavailable);
      }
    }
  }

  Future<void> _perform(String method, {String? product, String? token}) async {
    if (!mounted || !Platform.isIOS || state.isLoading || _busy) return;
    final uid = AppStartupService.currentUid;
    if (uid == null || _accountUid != uid) {
      state = state.copyWith(statusMessage: (t) => t.signInWithAppleForHuzur);
      return;
    }
    final generation = _accountGeneration;
    final restore = method == 'syncPremiumPurchases';
    _operationGeneration = generation;
    _invalidateVerification();
    state = state.copyWith(
        isLoading: true,
        isEntitlementPending: false,
        statusMessage: restore ? (t) => t.checkingApplePurchases : null);
    PremiumMessage? message;
    bool current() =>
        _sameAccount(uid, generation) && _operationGeneration == generation;
    bool refreshed = false;
    try {
      if (product != null) {
        // Do not start a charge if this deployment cannot verify its owner.
        final access = HuzurApiService();
        try {
          final snapshot = await access.iosOwnership(uid);
          if (!current()) return;
          if (developerAccessFor(snapshot, uid)) {
            _grantDeveloper(uid);
            refreshed = true;
            return;
          }
          if (snapshot['uid'] != uid || snapshot['entitlements'] is! List ||
              !const {'Production', 'Sandbox'}.contains(snapshot['environment'])) {
            throw const FormatException('Ownership');
          }
        } catch (_) {
          message = (t) => t.serverVerificationFailedTryAgain;
          return;
        } finally {
          access.close();
        }
        // Avoid repurchasing when the store shows a plan owned by another UID.
        final rows = await _nativeEntitlements();
        if (!current()) return;
        if (activeRow(rows, DateTime.now()) != null && !state.isPremium) {
          message = (t) => t.iosPlanNotLinked;
          return;
        }
      }
      if (product != null && !validToken(token)) {
        final api = HuzurApiService();
        try {
          token = await api
              .getPremiumAccountToken(expectedUid: uid)
              .timeout(const Duration(seconds: 12));
          if (!current() || !validToken(token)) {
            message = (t) => t.linkPending;
            return;
          }
        } catch (_) {
          message = (t) => t.linkPending;
          return;
        } finally {
          api.close();
        }
      }
      final outcome = await _storeKitBridge.invokeMethod<Object>(method, {
        if (product != null) 'productId': product,
        if (token != null) 'accountToken': token,
      }).timeout(Duration(minutes: restore ? 2 : 3));
      if (!current()) return;
      if (outcome == 'pending' || outcome == 'cancelled') {
        message = outcome == 'pending'
            ? (t) => t.waitingForApplePurchase
            : (t) => t.applePurchaseIncomplete;
        return;
      }
      if (outcome != (product == null ? true : 'success')) {
        throw StateError('StoreKit response');
      }
      _invalidateVerification();
      // Sync first. A new purchase cannot already have a server entitlement.
      if (restore || product != null) {
        final api = HuzurApiService();
        try {
          await api.syncPurchases(uid).timeout(const Duration(seconds: 24));
        } catch (error) {
          message = (t) {
            if (error is! HuzurApiException) return t.communityLater;
            if (error.isOwnershipIssue) return t.ownershipHelp;
            if (error.apiCode == 'apple_environment_mismatch') {
              return t.scopeHelp;
            }
            if (error.statusCode == 401) return t.aiSessionFailed;
            return t.communityLater;
          };
        } finally {
          api.close();
        }
        if (!current()) return;
      }
      _invalidateVerification();
      await verifyStoreKitPremium(
          expectedUid: uid, expectedGeneration: generation);
      if (!current()) return;
      refreshed = true;
      if (message == null && product != null &&
          (!state.isPremium || state.activePlanId != product)) {
        message = (t) => t.planChangeCheckApple;
      }
    } catch (error) {
      debugPrint('StoreKit operation: ${error.runtimeType}');
      message = restore
          ? (t) => t.couldNotRestorePurchasesTryAgain
          : product == null
              ? (t) => t.couldNotOpenTheAppStore
              : (error is TimeoutException ||
                      error is PlatformException &&
                          error.code == 'STOREKIT_TIMEOUT')
                  ? (t) => t.waitingForApplePurchase
                  : (t) => t.couldNotStartAppStorePurchase;
    } finally {
      if (current()) {
        _operationGeneration = null;
        state = state.copyWith(
            isLoading: false, statusMessage: message ?? state.statusMessage);
        // An Apple "already subscribed" error, cancellation or a delayed
        // approval can still coincide with an entitlement change.
        if (!refreshed) {
          _invalidateVerification();
          unawaited(_reconcile(uid, generation, message));
        }
      }
    }
  }

  Future<void> _reconcile(
      String uid, int generation, PremiumMessage? message) async {
    final revision = _verificationRevision;
    await verifyStoreKitPremium(
        expectedUid: uid, expectedGeneration: generation);
    if (_sameVerification(uid, generation, revision + 1) &&
        !_busy &&
        message != null) {
      state = state.copyWith(statusMessage: message);
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _renew?.cancel();
    _authSub?.cancel();
    _updateDebounce?.cancel();
    _playTimeout?.cancel();
    _play.dispose();
    if (Platform.isIOS) _storeKitBridge.setMethodCallHandler(null);
    _verificationRevision++;
    super.dispose();
  }
}
