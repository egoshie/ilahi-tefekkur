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
  late final Future<void> _initialization;

  PremiumServiceNotifier()
      : super(
          PremiumState(
            isPremium: false,
            isLoading: true,
            activePlanId: 'free',
            regionalOffer: _detectOffer(Platform.localeName),
          ),
        ) {
    _initialization = _initStoreKit();
  }

  Future<bool> ensurePremiumAccess() async {
    if (!state.isLoading) return state.isPremium;

    try {
      await _initialization.timeout(const Duration(seconds: 15));
      return state.isPremium;
    } on TimeoutException {
      state = state.copyWith(
        isLoading: false,
        statusMessage:
            'Apple erişimi zamanında doğrulanamadı. Tekrar kontrol edilecek.',
      );
      return state.isPremium;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Apple erişimi doğrulanamadı.',
      );
      return state.isPremium;
    }
  }

  Future<bool> ensureStoreKitPremiumAccess() async {
    try {
      await _initialization.timeout(const Duration(seconds: 15));

      if (!Platform.isIOS) return false;

      return await _refreshStoreKitEntitlements();
    } on TimeoutException {
      state = state.copyWith(
        isLoading: false,
        statusMessage:
            'Apple erişimi zamanında doğrulanamadı. Tekrar kontrol edilecek.',
      );
      return false;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Apple erişimi doğrulanamadı.',
      );
      return false;
    }
  }

  Future<bool> verifyPremiumWithServer({bool allowLegacyClaim = false}) async {
    if (!Platform.isIOS) return false;

    try {
      await AppStartupService.ensureFirebaseReady().timeout(
        const Duration(seconds: 15),
      );
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Firebase bağlantısı henüz hazır değil.',
      );
      return false;
    }

    if (FirebaseAuth.instance.currentUser == null) {
      state = state.copyWith(
        statusMessage:
            'Sunucu Premium doğrulaması için hesabına giriş yapmalısın.',
      );
      return false;
    }

    try {
      final serverStatus = await _api.getMyPremiumStatus();
      if (serverStatus['is_premium'] == true) {
        state = state.copyWith(
          isPremium: true,
          isLoading: false,
          statusMessage: 'Premium erişimin Huzur sunucusunda doğrulandı.',
        );
        return true;
      }

      final transactions = await SK2Transaction.currentEntitlements();
      final candidates = transactions
          .where((transaction) => _productIds.contains(transaction.productId))
          .toList();

      candidates.sort((a, b) {
        if (a.productId == kLifetimeId && b.productId != kLifetimeId) {
          return -1;
        }
        if (b.productId == kLifetimeId && a.productId != kLifetimeId) {
          return 1;
        }
        return _purchaseDateMillis(b).compareTo(_purchaseDateMillis(a));
      });

      for (final transaction in candidates) {
        final signedTransaction = transaction.receiptData;
        if (signedTransaction == null || signedTransaction.isEmpty) continue;

        try {
          final data = await _api.verifyPremiumTransaction(
            signedTransaction: signedTransaction,
            allowLegacyClaim: allowLegacyClaim,
          );
          final productId = data['product_id'] as String?;

          if (data['verified'] == true &&
              data['is_premium'] == true &&
              productId != null &&
              _productIds.contains(productId)) {
            state = state.copyWith(
              isPremium: true,
              activePlanId: productId,
              isLoading: false,
              statusMessage:
                  'Premium erişimin Apple ve Huzur sunucusunda doğrulandı.',
            );
            return true;
          }
        } catch (error) {
          debugPrint(
            'HUZUR_PREMIUM server verification attempt failed: '
            '${error.runtimeType}',
          );
        }
      }

      state = state.copyWith(
        isLoading: false,
        statusMessage:
            'Bu Huzur hesabında sunucu tarafından doğrulanmış aktif Premium bulunamadı.',
      );
      return false;
    } catch (error, stackTrace) {
      debugPrint(
        'HUZUR_PREMIUM status check failed: ${error.runtimeType}\n$stackTrace',
      );
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Premium sunucu doğrulaması şu anda tamamlanamadı.',
      );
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

    // Ürün sorgusundan bağımsız olarak mevcut Apple yetkilerini kontrol et.
    try {
      await _refreshStoreKitEntitlements();
    } catch (_) {
      state = state.copyWith(
        isPremium: false,
        activePlanId: 'free',
        isLoading: false,
        statusMessage: 'Apple Premium durumu şu anda doğrulanamadı.',
      );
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
        statusMessage: response.notFoundIDs.isNotEmpty
            ? 'Bazı Premium ürünleri App Store Connect üzerinde bulunamadı.'
            : null,
      );
    } catch (_) {
      state = state.copyWith(
        storeAvailable: false,
        statusMessage:
            state.isPremium ? null : 'App Store ürünleri şu anda yüklenemedi.',
      );
    }

    try {
      await AppStartupService.ensureFirebaseReady().timeout(
        const Duration(seconds: 15),
      );
      if (FirebaseAuth.instance.currentUser != null) {
        await verifyPremiumWithServer();
      }
    } catch (error) {
      debugPrint(
          'HUZUR_PREMIUM: Firebase startup deferred: ${error.runtimeType}');
      state = state.copyWith(
        isLoading: false,
        statusMessage:
            'Premium durumu bağlantı hazır olduğunda yeniden kontrol edilecek.',
      );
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

  /// StoreKit 2'nin currentEntitlements listesi:
  /// Apple tarafından doğrulanmış ve şu anda erişim hakkı veren
  /// işlemleri döndürür.
  ///
  /// Bu listede bulunmayan bir ürün Premium erişimi açamaz.
  bool _applyCurrentEntitlements(
    List<SK2Transaction> transactions, {
    String? message,
  }) {
    final validProducts = transactions
        .where((transaction) => _productIds.contains(transaction.productId))
        .toList();

    if (validProducts.isEmpty) {
      state = state.copyWith(
        isPremium: false,
        activePlanId: 'free',
        isLoading: false,
        statusMessage: message,
      );
      return false;
    }

    // Ömür boyu ürün mevcutsa önceliği ona ver.
    final lifetime = validProducts.where(
      (transaction) => transaction.productId == kLifetimeId,
    );

    late final SK2Transaction selected;

    if (lifetime.isNotEmpty) {
      selected = lifetime.first;
    } else {
      validProducts.sort(
        (a, b) => _purchaseDateMillis(b).compareTo(_purchaseDateMillis(a)),
      );
      selected = validProducts.first;
    }

    state = state.copyWith(
      isPremium: true,
      activePlanId: selected.productId,
      isLoading: false,
      statusMessage: message,
    );

    return true;
  }

  Future<bool> _refreshStoreKitEntitlements({
    String? successMessage,
  }) async {
    if (!Platform.isIOS) {
      return false;
    }

    final transactions = await SK2Transaction.currentEntitlements();

    return _applyCurrentEntitlements(
      transactions,
      message: successMessage,
    );
  }

  Future<void> activatePlan(String planId) async {
    if (state.isLoading) return;

    if (!Platform.isIOS) {
      state = state.copyWith(
        statusMessage:
            'StoreKit 2 satın alımları yalnızca iOS üzerinde kullanılabilir.',
      );
      return;
    }

    final storeId = _mapPlanToStoreId(planId);

    if (storeId == null) {
      state = state.copyWith(
        statusMessage: 'Geçersiz Premium planı seçildi.',
      );
      return;
    }

    // Aynı aktif aboneliği tekrar satın alma isteği gönderme.
    if (state.isPremium &&
        (state.activePlanId == storeId || state.activePlanId == kLifetimeId)) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: state.activePlanId == kLifetimeId
            ? 'Bu Apple hesabında ömür boyu Huzur erişimi zaten etkin.'
            : 'Seçilen Huzur planı bu Apple hesabında zaten etkin.',
      );
      return;
    }

    state = state.copyWith(
      isLoading: true,
      statusMessage: null,
    );

    try {
      final available = await _iap.isAvailable();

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

      if (FirebaseAuth.instance.currentUser == null) {
        state = state.copyWith(
          isLoading: false,
          statusMessage:
              'Huzur Özel satın alımı için önce Apple ile giriş yapmalısın.',
        );
        return;
      }

      // The stable UUID is persisted by the backend per Firebase UID.
      final accountToken = await _api.getPremiumAccountToken().timeout(
            const Duration(seconds: 20),
          );

      debugPrint(
        'HUZUR_IAP purchase request: '
        'plan=$planId product=${product.id} price=${product.price}',
      );

      final started = await _iap.buyNonConsumable(
        purchaseParam: Sk2PurchaseParam(
          productDetails: product,
          applicationUserName: accountToken,
        ),
      );

      if (!started) {
        state = state.copyWith(
          isLoading: false,
          statusMessage: 'App Store satın alma penceresi açılamadı.',
        );
      }
    } on PlatformException catch (error, stackTrace) {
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

      state = state.copyWith(
        isLoading: false,
        statusMessage: message,
      );
    } catch (error, stackTrace) {
      debugPrint(
        'HUZUR_IAP unexpected purchase error: $error\n$stackTrace',
      );

      state = state.copyWith(
        isLoading: false,
        statusMessage: 'App Store satın alma işlemi başlatılamadı.',
      );
    }
  }

  Future<void> _onPurchaseUpdate(
    List<PurchaseDetails> detailsList,
  ) async {
    for (final purchase in detailsList) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          state = state.copyWith(
            isLoading: true,
            statusMessage: 'Apple satın alma işlemi bekleniyor...',
          );
          break;

        case PurchaseStatus.error:
          state = state.copyWith(
            isLoading: false,
            statusMessage: 'Ödeme işlemi tamamlanamadı.',
          );
          break;

        case PurchaseStatus.canceled:
          state = state.copyWith(
            isLoading: false,
            statusMessage: 'Satın alma işlemi iptal edildi.',
          );
          break;

        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (!Platform.isIOS) {
            state = state.copyWith(
              isLoading: false,
              statusMessage:
                  'Bu platform için satın alma doğrulaması yapılandırılmadı.',
            );
            break;
          }

          bool exactPurchaseVerified = false;

          try {
            final transactions = await SK2Transaction.currentEntitlements();
            final candidates = transactions
                .where((transaction) =>
                    transaction.productId == purchase.productID &&
                    _productIds.contains(transaction.productId))
                .toList();

            for (final transaction in candidates) {
              final signedTransaction = transaction.receiptData;
              if (signedTransaction == null || signedTransaction.isEmpty) {
                continue;
              }

              try {
                final data = await _api.verifyPremiumTransaction(
                  signedTransaction: signedTransaction,
                  allowLegacyClaim: purchase.status == PurchaseStatus.restored,
                );
                final verifiedProduct = data['product_id'] as String?;

                if (data['verified'] == true &&
                    data['is_premium'] == true &&
                    verifiedProduct == purchase.productID &&
                    _productIds.contains(verifiedProduct)) {
                  exactPurchaseVerified = true;
                  state = state.copyWith(
                    isPremium: true,
                    activePlanId: verifiedProduct,
                    isLoading: false,
                    statusMessage:
                        'Premium satın alımın Apple ve Huzur sunucusunda doğrulandı.',
                  );
                  break;
                }
              } catch (verificationError) {
                debugPrint(
                  'HUZUR_IAP backend verification failed: '
                  '${verificationError.runtimeType}',
                );
              }
            }

            if (!exactPurchaseVerified) {
              state = state.copyWith(
                isLoading: false,
                statusMessage:
                    'Apple işlemi alındı ancak bu Huzur hesabı için sunucu doğrulaması tamamlanmadı. İşlem beklemede bırakıldı.',
              );
            }
          } catch (error, stackTrace) {
            debugPrint(
              'HUZUR_IAP entitlement verification failed: '
              '${error.runtimeType}\n$stackTrace',
            );
            state = state.copyWith(
              isLoading: false,
              statusMessage:
                  'Apple satın alımı şu anda Huzur sunucusunda doğrulanamadı.',
            );
          }

          // Complete only after the backend confirms account ownership.
          if (exactPurchaseVerified && purchase.pendingCompletePurchase) {
            try {
              await _iap.completePurchase(purchase);
            } catch (_) {
              state = state.copyWith(
                statusMessage:
                    'Premium doğrulandı; App Store işleminin tamamlanması bekleniyor.',
              );
            }
          }
          break;
      }
    }
  }

  Future<void> restorePurchases() async {
    if (!Platform.isIOS) {
      state = state.copyWith(
        isLoading: false,
        statusMessage:
            'Satın alım geri yükleme yalnızca iOS App Store için yapılandırıldı.',
      );
      return;
    }

    try {
      await AppStartupService.ensureFirebaseReady().timeout(
        const Duration(seconds: 15),
      );
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Güvenli bağlantı hazır değil. Biraz sonra tekrar dene.',
      );
      return;
    }

    if (FirebaseAuth.instance.currentUser == null) {
      state = state.copyWith(
        isLoading: false,
        statusMessage:
            'Satın alımları Huzur hesabına bağlamak için önce Apple ile giriş yapmalısın.',
      );
      return;
    }

    state = state.copyWith(
      isLoading: true,
      statusMessage: 'Apple satın alımlarınız kontrol ediliyor...',
    );

    try {
      await _iap.restorePurchases();
      // Legacy transactions without appAccountToken may only be claimed
      // through this explicit StoreKit restore action. The server still checks
      // Apple's JWS and rejects transactions owned by a different Huzur UID.
      final restored = await verifyPremiumWithServer(
        allowLegacyClaim: true,
      ).timeout(
        const Duration(seconds: 45),
      );

      if (!restored) {
        state = state.copyWith(
          isLoading: false,
          statusMessage:
              'Bu Huzur hesabında sunucu tarafından doğrulanmış aktif Premium bulunamadı. Eski, hesap tokenı olmayan satın alımlar ayrıca güvenli eşleştirme gerektirebilir.',
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        'HUZUR_IAP restore failed: ${error.runtimeType}\n$stackTrace',
      );
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Satın alımlar geri yüklenirken bir hata oluştu.',
      );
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
    _purchaseSub?.cancel();
    _api.close();
    super.dispose();
  }
}
