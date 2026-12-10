import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../utils/app_logger.dart';

enum StorePurchaseStatus { pending, purchased, restored, canceled, error }

/// A product as the store sells it. [price] is already formatted for the
/// customer's country and currency by Google Play / the App Store.
class StoreProduct {
  const StoreProduct({required this.id, required this.title, required this.price, this.handle});

  final String id;
  final String title;
  final String price;

  /// Plugin object needed to start the purchase.
  final Object? handle;
}

/// One purchase update from the store.
class StorePurchase {
  const StorePurchase({
    required this.productId,
    required this.status,
    required this.proof,
    this.purchaseId,
    this.errorMessage,
    this.handle,
  });

  final String productId;
  final StorePurchaseStatus status;

  /// Android: the purchase token. iOS: the signed transaction (JWS) from StoreKit 2.
  /// Only the backend can decide what this is worth.
  final String proof;
  final String? purchaseId;
  final String? errorMessage;
  final Object? handle;
}

/// The device's store (Google Play Billing / StoreKit). Behind an interface so
/// the purchase flow can be tested without a store.
abstract interface class PurchaseService {
  /// Purchase updates, including ones from earlier sessions that were never completed.
  Stream<List<StorePurchase>> get purchases;

  Future<bool> isAvailable();

  Future<List<StoreProduct>> loadProducts(Set<String> productIds);

  /// Starts the store's purchase sheet. Returns false if it could not start.
  /// [accountId] ties the purchase to this user inside the store.
  Future<bool> buy(StoreProduct product, {String? accountId});

  Future<void> restore({String? accountId});

  /// Tells the store the purchase was delivered (acknowledges it). Call this only
  /// after the backend has verified the purchase.
  Future<void> complete(StorePurchase purchase);
}

/// Used where there is no store (tests, unsupported platforms): reports the store as unavailable.
class UnavailablePurchaseService implements PurchaseService {
  const UnavailablePurchaseService();

  @override
  Stream<List<StorePurchase>> get purchases => const Stream.empty();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<List<StoreProduct>> loadProducts(Set<String> productIds) async => const [];

  @override
  Future<bool> buy(StoreProduct product, {String? accountId}) async => false;

  @override
  Future<void> restore({String? accountId}) async {}

  @override
  Future<void> complete(StorePurchase purchase) async {}
}

class InAppPurchaseService implements PurchaseService {
  InAppPurchaseService([InAppPurchase? iap]) : _iap = iap ?? InAppPurchase.instance;

  final InAppPurchase _iap;
  final Map<String, ProductDetails> _details = {};

  @override
  Stream<List<StorePurchase>> get purchases =>
      _iap.purchaseStream.map((list) => list.map(_convert).toList());

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<List<StoreProduct>> loadProducts(Set<String> productIds) async {
    if (productIds.isEmpty) return const [];
    final response = await _iap.queryProductDetails(productIds);
    if (response.error != null) {
      AppLogger.error('Store product query failed: ${response.error!.message}');
    }
    final out = <StoreProduct>[];
    for (final d in response.productDetails) {
      _details[d.id] = d;
      out.add(StoreProduct(id: d.id, title: d.title, price: d.price, handle: d));
    }
    return out;
  }

  @override
  Future<bool> buy(StoreProduct product, {String? accountId}) {
    final details = (product.handle as ProductDetails?) ?? _details[product.id];
    if (details == null) return Future.value(false);
    return _iap.buyNonConsumable(
      purchaseParam: PurchaseParam(productDetails: details, applicationUserName: accountId),
    );
  }

  @override
  Future<void> restore({String? accountId}) => _iap.restorePurchases(applicationUserName: accountId);

  @override
  Future<void> complete(StorePurchase purchase) async {
    final details = purchase.handle;
    if (details is PurchaseDetails && details.pendingCompletePurchase) {
      await _iap.completePurchase(details);
    }
  }

  StorePurchase _convert(PurchaseDetails d) {
    var proof = d.verificationData.serverVerificationData;
    // StoreKit 2 normally supplies the JWS; fall back to the numeric transaction id.
    if (proof.isEmpty && d.purchaseID != null) proof = d.purchaseID!;
    return StorePurchase(
      productId: d.productID,
      status: switch (d.status) {
        PurchaseStatus.pending => StorePurchaseStatus.pending,
        PurchaseStatus.purchased => StorePurchaseStatus.purchased,
        PurchaseStatus.restored => StorePurchaseStatus.restored,
        PurchaseStatus.canceled => StorePurchaseStatus.canceled,
        PurchaseStatus.error => StorePurchaseStatus.error,
      },
      proof: proof,
      purchaseId: d.purchaseID,
      errorMessage: d.error?.message,
      handle: d,
    );
  }
}
