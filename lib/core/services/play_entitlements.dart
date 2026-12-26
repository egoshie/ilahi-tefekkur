import 'dart:async';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'huzur_api_service.dart';

/// Only real Play Console identifiers may cross the BillingClient boundary.
class PlayEntitlements {
  static const sku = {
    'monthly': String.fromEnvironment('PLAY_MONTHLY_ID'),
    'annual': String.fromEnvironment('PLAY_ANNUAL_ID'),
    'lifetime': String.fromEnvironment('PLAY_LIFETIME_ID'),
  };
  static bool get configured =>
      sku.values.toSet().length == 3 && !sku.values.contains('');
  final _api = HuzurApiService();
  final _details = <String, ProductDetails>{};
  InAppPurchase get _store => InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _updates;
  static const _timeout = Duration(seconds: 15);

  void listen(void Function(List<PurchaseDetails>) notify) {
    if (!configured) return;
    _updates =
        _store.purchaseStream.listen(notify, onError: (Object _) => notify([]));
  }

  Future<Map<String, dynamic>> catalog(Map<String, String> localKeys) async {
    _details.clear();
    if (!configured || !await _store.isAvailable().timeout(_timeout)) {
      throw StateError('Play unavailable');
    }
    final results =
        await _store.queryProductDetails(sku.values.toSet()).timeout(_timeout);
    if (results.error != null) throw StateError('Play catalog');
    final rows = <Map<String, String>>[];
    for (final entry in sku.entries) {
      final matches =
          results.productDetails.where((d) => d.id == entry.value).toList();
      // An ambiguous base plan must be selected explicitly in Console.
      if (matches.length != 1) continue;
      final item = matches.single;
      if (item is! GooglePlayProductDetails ||
          (item.offerToken == null) != (entry.key == 'lifetime')) {
        continue;
      }
      _details[entry.key] = item;
      rows.add({
        'id': localKeys[entry.key]!,
        'displayName': item.title,
        'displayPrice': item.price,
        'currencySymbol': item.currencySymbol,
        'currencyCode': item.currencyCode,
        'description': item.description
      });
    }
    return {
      'products': rows,
      'storefront': 'Google Play',
      'canMakePayments': _details.isNotEmpty
    };
  }

  Future<List<GooglePlayPurchaseDetails>> _owned() async {
    final result = await _store
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
        .queryPastPurchases()
        .timeout(_timeout);
    if (result.error != null) throw StateError('Play history');
    return result.pastPurchases;
  }

  Future<void> buy(
      String uid, String plan, String? active, bool Function() current) async {
    final item = _details[plan];
    if (item == null || !configured) throw StateError('Play catalog');
    final status = await _api.playStatus(uid);
    final account = status['account'];
    if (account is! String || account.isEmpty || !current()) {
      throw StateError('Play account');
    }
    ChangeSubscriptionParam? change;
    if (active != null && plan != 'lifetime') {
      final old =
          (await _owned()).where((p) => p.productID == sku[active]).single;
      await _verify(uid, old, current);
      change = ChangeSubscriptionParam(oldPurchaseDetails: old);
    }
    if (!current()) throw StateError('Session');
    final opened = await _store
        .buyNonConsumable(
            purchaseParam: GooglePlayPurchaseParam(
                productDetails: item,
                applicationUserName: account,
                changeSubscriptionParam: change))
        .timeout(_timeout);
    if (!opened) throw StateError('Play declined');
  }

  Future<void> _verify(
      String uid, PurchaseDetails item, bool Function() current) async {
    if (!current() ||
        !sku.values.contains(item.productID) ||
        ![PurchaseStatus.purchased, PurchaseStatus.restored]
            .contains(item.status)) {
      return;
    }
    final result = await _api.playStatus(uid,
        product: item.productID,
        token: item.verificationData.serverVerificationData);
    if (result['verified'] != true ||
        sku[result['plan']] != item.productID ||
        !current()) {
      throw StateError('Play proof');
    }
    if (item.pendingCompletePurchase) {
      await _store.completePurchase(item).timeout(_timeout);
    }
  }

  Future<Map<String, dynamic>> refresh(
      String uid, bool Function() current) async {
    if (configured) {
      try {
        for (final item in await _owned()) {
          if (!current()) throw StateError('Session');
          try {
            await _verify(uid, item, current);
          } on HuzurApiException catch (e) {
            if (![403, 409].contains(e.statusCode)) rethrow;
          }
        }
      } on TimeoutException {
        if (!current()) rethrow;
      }
    }
    if (!current()) throw StateError('Session');
    return _api.playStatus(uid);
  }

  void dispose() {
    _updates?.cancel();
    _api.close();
  }
}
