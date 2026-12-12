import 'dart:async';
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

class RegionalOffer {
  final String localeCode;
  final String regionLabel;
  final String currencySymbol;
  final String monthlyPrice;
  final String annualPrice;
  final String annualMonthlyEquivalent;
  final String lifetimePrice;

  const RegionalOffer({
    required this.localeCode,
    required this.regionLabel,
    required this.currencySymbol,
    required this.monthlyPrice,
    required this.annualPrice,
    required this.annualMonthlyEquivalent,
    required this.lifetimePrice,
  });
}

class PremiumState {
  final bool isPremium;
  final bool isSandboxUnlocked;
  final bool isLoading;
  final bool storeAvailable;
  final String activePlanId;
  final String? statusMessage;
  final RegionalOffer regionalOffer;
  final Map<String, ProductDetails> storeProducts;

  const PremiumState({
    required this.isPremium,
    this.isSandboxUnlocked = false,
    this.isLoading = false,
    this.storeAvailable = false,
    required this.activePlanId,
    this.statusMessage,
    required this.regionalOffer,
    this.storeProducts = const {},
  });

  PremiumState copyWith({
    bool? isPremium,
    bool? isSandboxUnlocked,
    bool? isLoading,
    bool? storeAvailable,
    String? activePlanId,
    String? statusMessage,
    RegionalOffer? regionalOffer,
    Map<String, ProductDetails>? storeProducts,
  }) {
    return PremiumState(
      isPremium: isPremium ?? this.isPremium,
      isSandboxUnlocked: isSandboxUnlocked ?? this.isSandboxUnlocked,
      isLoading: isLoading ?? this.isLoading,
      storeAvailable: storeAvailable ?? this.storeAvailable,
      activePlanId: activePlanId ?? this.activePlanId,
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

  final InAppPurchase _iap = InAppPurchase.instance;
  final HuzurApiService _api = HuzurApiService();

  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  StreamSubscription<User?>? _authSub;
  Future<void>? _authSetup;
  String? _accountUid;
  bool _accountInitialized = false;
  int _accountGeneration = 0;
  int _verificationRevision = 0;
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
      currentUid != null && currentUid == verifiedUid && serverVerified;

  bool _sameAccount(String uid, int generation) =>
      mounted &&
      _accountUid == uid &&
      _accountGeneration == generation &&
      FirebaseAuth.instance.currentUser?.uid == uid;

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

  void _clearAccess({String? message, bool loading = false}) {
    _verifiedAt = null;
    _checkedFreeAt = null;
    state = state.copyWith(
      isPremium: false,
      isSandboxUnlocked: false,
      activePlanId: 'free',
      isLoading: loading,
      statusMessage: message,
    );
  }

  void _syncAccount(String? uid) {
    if (!mounted || (_accountInitialized && _accountUid == uid)) return;
    _accountInitialized = true;
    _accountUid = uid;
    _accountGeneration++;
    _verificationRevision++;
    _verificationInFlight = null;
    _restoringGeneration = null;
    _clearAccess(
      loading: uid != null,
      message: uid == null ? null : 'Huzur hesabının Premium durumu kontrol ediliyor.',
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
    _syncAccount(FirebaseAuth.instance.currentUser?.uid);
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted) return;
      final changed = !_accountInitialized || _accountUid != user?.uid;
      _syncAccount(user?.uid);
      if (changed && user != null) {
        unawaited(verifyPremiumWithServer());
      }
    });
  }

  PremiumServiceNotifier()
      : super(
          PremiumState(
            isPremium: false,
            isLoading: true,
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
      final uid = FirebaseAuth.instance.currentUser?.uid;
      _syncAccount(uid);
      if (uid == null) return false;
      final verifiedAt = _verifiedAt;
      if (verifiedAt != null &&
          DateTime.now().difference(verifiedAt) < const Duration(minutes: 2) &&
          isCurrentAccountVerified(
            currentUid: uid,
            verifiedUid: _accountUid,
            serverVerified: state.isPremium,
          )) {
        return true;
      }
      final checkedFreeAt = _checkedFreeAt;
      if (!state.isPremium && checkedFreeAt != null &&
          DateTime.now().difference(checkedFreeAt) < const Duration(seconds: 30)) {
        return false;
      }
      return await verifyPremiumWithServer();
    } catch (_) {
      return false;
    }
  }

  // Preserve existing callers; local Apple entitlement does not bypass account verification.
  Future<bool> ensureStoreKitPremiumAccess() => ensurePremiumAccess();

  String _verifiedPlan(Map<String, dynamic> data) {
    final candidate = data['product_id'] ?? data['active_plan_id'];
    return candidate is String && _productIds.contains(candidate)
        ? candidate
        : 'verified';
  }

  void _grantVerifiedAccess(String plan, String message) {
    _verifiedAt = DateTime.now();
    _checkedFreeAt = null;
    state = state.copyWith(
      isPremium: true,
      isSandboxUnlocked: false,
      activePlanId: plan,
      isLoading: false,
      statusMessage: message,
    );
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
        _clearAccess(message: 'Güvenli bağlantı hazır değil. Premium doğrulanamadı.');
      }
      return false;
    }
    if (!mounted) return false;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    _syncAccount(uid);
    if (uid == null) {
      _clearAccess(message: 'Premium erişimi için Huzur hesabına giriş yap.');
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
    final request = _verifyForAccount(uid, generation, revision, allowLegacyClaim);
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
      final serverStatus = await _api.getMyPremiumStatus(expectedUid: uid);
      if (!current()) return false;
      if (serverStatus['is_premium'] == true) {
        _grantVerifiedAccess(_verifiedPlan(serverStatus),
            'Premium erişimin Huzur hesabında doğrulandı.');
        return true;
      }
      // Explicit negative server response revokes any previous local access.
      _clearAccess(loading: true);

      final transactions = await SK2Transaction.currentEntitlements();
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
          final productId = data['product_id'];
          if (data['verified'] == true &&
              data['is_premium'] == true &&
              productId is String &&
              _productIds.contains(productId)) {
            _grantVerifiedAccess(productId,
                'Premium erişimin Apple ve Huzur hesabında doğrulandı.');
            return true;
          }
        } catch (error) {
          debugPrint('HUZUR_PREMIUM transaction check: ${error.runtimeType}');
        }
      }
      if (current()) {
        _clearAccess(message: candidates.isEmpty
            ? 'Bu Huzur hesabında aktif Premium bulunamadı.'
            : 'Apple hesabında bir satın alma bulundu ancak bu Huzur hesabına doğrulanmadı. Satın aldığın hesapla giriş yapıp geri yükleyebilirsin.');
        _checkedFreeAt = DateTime.now();
      }
      return false;
    } catch (error) {
      if (current()) {
        _clearAccess(message: 'Premium sunucu doğrulaması tamamlanamadı. Tekrar deneyebilirsin.');
      }
      debugPrint('HUZUR_PREMIUM verification: ${error.runtimeType}');
      return false;
    }
  }

  Future<void> _initStoreKit() async {
    // Eski yerel Premium bayrakları artık yetki kaynağı değildir.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('v50_verified_premium');
      await prefs.remove('v50_active_plan_id');
    } catch (_) {
      // Yerel önbellek temizlenemese de doğrulama bundan etkilenmez.
    }

    _purchaseSub = _iap.purchaseStream.listen(
      _onPurchaseUpdate,
      onError: (Object error) {
        state = state.copyWith(
          isLoading: false,
          statusMessage: 'App Store ödeme iletişimi kesildi.',
        );
      },
    );

    if (!Platform.isIOS) {
      state = state.copyWith(
        isPremium: false,
        activePlanId: 'free',
        isLoading: false,
        storeAvailable: false,
        statusMessage:
            'Premium satın alımları şu anda iOS App Store üzerinden destekleniyor.',
      );
      return;
    }

    // Start observing accounts without granting access from local StoreKit data.
    try {
      await _ensureAuthListener();
      if (FirebaseAuth.instance.currentUser != null) {
        unawaited(verifyPremiumWithServer());
      }
    } catch (_) {
      if (mounted) _clearAccess(message: 'Premium bağlantısı henüz hazır değil.');
    }

    try {
      final available = await _iap.isAvailable();

      if (!available) {
        state = state.copyWith(
          storeAvailable: false,
          isLoading: false,
          statusMessage:
              state.isPremium ? null : 'App Store şu anda kullanılamıyor.',
        );
        return;
      }

      final response = await _iap.queryProductDetails(_productIds);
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
        monthlyPrice:
            products[kMonthlyId]?.price ?? 'App Store fiyatı alınamadı',
        annualPrice: products[kAnnualId]?.price ?? 'App Store fiyatı alınamadı',
        annualMonthlyEquivalent:
            products[kAnnualId] == null ? 'Fiyat alınamadı' : 'Yıllık abonelik',
        lifetimePrice:
            products[kLifetimeId]?.price ?? 'App Store fiyatı alınamadı',
      );

      state = state.copyWith(
        storeAvailable: true,
        storeProducts: products,
        regionalOffer: liveOffer,
        statusMessage: state.statusMessage ?? (response.notFoundIDs.isNotEmpty
            ? 'Bazı Premium ürünleri App Store Connect üzerinde bulunamadı.'
            : null),
      );
    } catch (_) {
      state = state.copyWith(
        storeAvailable: false,
        statusMessage:
            state.isPremium ? null : 'App Store ürünleri şu anda yüklenemedi.',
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
      if (mounted) _clearAccess(message: 'Güvenli bağlantı hazır değil.');
      return;
    }
    if (!mounted) return;
    final purchaseUid = FirebaseAuth.instance.currentUser?.uid;
    _syncAccount(purchaseUid);
    if (purchaseUid == null) {
      state = state.copyWith(statusMessage: 'Huzur Özel için önce Apple ile giriş yap.');
      return;
    }
    final purchaseGeneration = _accountGeneration;

    final storeId = _mapPlanToStoreId(planId);

    if (storeId == null) {
      state = state.copyWith(
        statusMessage: 'Geçersiz Premium planı seçildi.',
      );
      return;
    }

    // Aynı aktif aboneliği tekrar satın alma isteği gönderme.
    if (state.isPremium &&
        (state.activePlanId == storeId || state.activePlanId == kLifetimeId || state.activePlanId == 'verified')) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: state.activePlanId == kLifetimeId
            ? 'Bu Huzur hesabında ömür boyu erişim doğrulandı.'
            : 'Bu Huzur hesabında etkin Premium bulunuyor.',
      );
      return;
    }

    state = state.copyWith(
      isLoading: true,
      statusMessage: null,
    );

    try {
      final available = await _iap.isAvailable();
      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;

      if (!available) {
        state = state.copyWith(
          isLoading: false,
          statusMessage: 'App Store şu anda kullanılamıyor.',
        );
        return;
      }

      ProductDetails? product = state.storeProducts[storeId];

      if (product == null) {
        final response = await _iap.queryProductDetails(_productIds);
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
          statusMessage:
              'Seçilen Premium ürünü App Store Connect üzerinde bulunamadı.',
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
          statusMessage:
              'Huzur Özel satın alımı için önce Apple ile giriş yapmalısın.',
        );
        return;
      }

      // The stable UUID is persisted by the backend per Firebase UID.
      final accountToken = await _api.getPremiumAccountToken(expectedUid: purchaseUid).timeout(
            const Duration(seconds: 20),
          );

      debugPrint(
        'HUZUR_IAP purchase request: '
        'plan=$planId product=${product.id} price=${product.price}',
      );

      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      final started = await _iap.buyNonConsumable(
        purchaseParam: Sk2PurchaseParam(
          productDetails: product,
          applicationUserName: accountToken,
        ),
      );

      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      if (!started) {
        state = state.copyWith(
          isLoading: false,
          statusMessage: 'App Store satın alma penceresi açılamadı.',
        );
      }
    } on PlatformException catch (error, stackTrace) {
      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      debugPrint(
        'HUZUR_IAP activatePlan failed: '
        'plan=$planId product=$storeId '
        'code=${error.code} message=${error.message} '
        'details=${error.details}\n$stackTrace',
      );

      var message = 'App Store işlemi başlatılamadı. Kod: ${error.code}.';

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
          message = 'Bu Apple hesabında seçilen Huzur planı zaten etkin.';
        } else if (hasPendingTransaction) {
          message = 'Bu ürün için önceki bir Apple işlemi hâlâ beklemede. '
              'Satın alımları geri yükleyin ve önceki işlemin sonuçlanmasını bekleyin.';
        } else {
          message =
              'Apple önceki bir satın alma işlemini tamamlanmamış görüyor. '
              'Satın alımları geri yükleyip tekrar deneyin.';
        }
      } else {
        final details =
            '${error.message ?? ''} ${error.details ?? ''}'.toLowerCase();

        if (details.contains('3532') ||
            details.contains('already subscribed') ||
            details.contains('itemalreadyowned')) {
          try {
            await _refreshStoreKitEntitlements();
          } catch (_) {}

          message = state.isPremium
              ? 'Bu Apple hesabında zaten etkin bir Huzur planı var.'
              : 'Apple hesabınızda mevcut bir satın alma görünüyor. '
                  'Satın alımları geri yükleyin.';
        }
      }

      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      state = state.copyWith(
        isLoading: false,
        statusMessage: message,
      );
    } catch (error, stackTrace) {
      if (!_sameAccount(purchaseUid, purchaseGeneration)) return;
      debugPrint(
        'HUZUR_IAP unexpected purchase error: $error\n$stackTrace',
      );

      state = state.copyWith(
        isLoading: false,
        statusMessage: 'App Store satın alma işlemi başlatılamadı.',
      );
    }
  }

  Future<void> _onPurchaseUpdate(List<PurchaseDetails> detailsList) async {
    try {
      await _ensureAuthListener();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    _syncAccount(uid);
    if (uid == null) return;
    final generation = _accountGeneration;
    for (final purchase in detailsList) {
      if (!_sameAccount(uid, generation)) return;
      if (!_productIds.contains(purchase.productID)) continue;
      switch (purchase.status) {
        case PurchaseStatus.pending:
          state = state.copyWith(
            isLoading: true,
            statusMessage: 'Apple satın alma işlemi bekleniyor...',
          );
          break;
        case PurchaseStatus.error:
        case PurchaseStatus.canceled:
          state = state.copyWith(
            isLoading: false,
            statusMessage: 'Apple satın alma işlemi tamamlanmadı.',
          );
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          // Unsolicited StoreKit restore events must not claim old purchases.
          // Only the explicitly initiated restore flow allows legacy claims.
          bool exactPurchaseVerified = false;
          try {
            final transactions = await SK2Transaction.currentEntitlements();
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
                if (data['verified'] == true &&
                    data['is_premium'] == true &&
                    data['product_id'] == purchase.productID) {
                  exactPurchaseVerified = true;
                  break;
                }
              } catch (_) {}
            }
          } catch (_) {}
          if (!_sameAccount(uid, generation)) return;
          if (exactPurchaseVerified && purchase.pendingCompletePurchase) {
            try {
              await _iap.completePurchase(purchase);
            } catch (_) {}
          }
          if (!_sameAccount(uid, generation)) return;
          // Re-read the account's canonical entitlement after the transaction.
          // Invalidate earlier status requests rather than publishing a stale result.
          if (_restoringGeneration != generation) {
            await verifyPremiumWithServer();
            if (exactPurchaseVerified && _sameAccount(uid, generation) && !state.isPremium) {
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
      if (mounted) _clearAccess(message: 'Güvenli bağlantı hazır değil.');
      return;
    }
    if (!mounted) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    _syncAccount(uid);
    if (uid == null) {
      _clearAccess(message: 'Satın alımları geri yüklemek için Huzur hesabına giriş yap.');
      return;
    }
    final generation = _accountGeneration;
    if (_restoringGeneration == generation) return;
    _restoringGeneration = generation;
    state = state.copyWith(
      isLoading: true,
      statusMessage: 'Apple satın alımları kontrol ediliyor...',
    );
    try {
      await _iap.restorePurchases();
      if (!_sameAccount(uid, generation)) return;
      await verifyPremiumWithServer(
        allowLegacyClaim: true,
        expectedUid: uid,
        expectedGeneration: generation,
      );
    } catch (_) {
      if (_sameAccount(uid, generation)) {
        _clearAccess(message: 'Satın alımlar geri yüklenemedi. Tekrar deneyebilirsin.');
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
        monthlyPrice: 'App Store fiyatı yükleniyor',
        annualPrice: 'App Store fiyatı yükleniyor',
        annualMonthlyEquivalent: 'Yıllık abonelik',
        lifetimePrice: 'App Store fiyatı yükleniyor',
      );
    }

    return const RegionalOffer(
      localeCode: 'en_US',
      regionLabel: 'Global',
      currencySymbol: 'USD',
      monthlyPrice: 'App Store price loading',
      annualPrice: 'App Store price loading',
      annualMonthlyEquivalent: 'Annual plan',
      lifetimePrice: 'App Store price loading',
    );
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _purchaseSub?.cancel();
    _verificationRevision++;
    _api.close();
    super.dispose();
  }
}
