import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/providers/providers.dart';
import '../../../utils/app_logger.dart';
import '../data/purchase_service.dart';
import '../data/subscription_models.dart';
import 'subscription_providers.dart';

enum PurchasePhase { idle, loadingProducts, purchasing, verifying, restoring }

enum PurchaseEventKind {
  /// Verified by the backend: the subscription is active.
  success,
  restoreDone,
  restoreNone,
  pending,
  cancelled,
  failed,

  /// Paid in the store but the backend could not confirm it (yet).
  verifyFailed,
  storeUnavailable,
  productUnavailable,
}

/// A one-off result for the screen to announce.
class PurchaseEvent {
  const PurchaseEvent(this.kind, {this.error});

  final PurchaseEventKind kind;
  final AppException? error;
}

class PurchaseState {
  const PurchaseState({
    this.phase = PurchasePhase.idle,
    this.storeAvailable = true,
    this.products = const {},
    this.activeProductId,
    this.event,
  });

  final PurchasePhase phase;
  final bool storeAvailable;

  /// Store products by product id (with the store's own localized price).
  final Map<String, StoreProduct> products;
  final String? activeProductId;
  final PurchaseEvent? event;

  bool get busy => phase != PurchasePhase.idle && phase != PurchasePhase.loadingProducts;

  PurchaseState copyWith({
    PurchasePhase? phase,
    bool? storeAvailable,
    Map<String, StoreProduct>? products,
    String? activeProductId,
    bool clearActive = false,
    PurchaseEvent? event,
    bool clearEvent = false,
  }) =>
      PurchaseState(
        phase: phase ?? this.phase,
        storeAvailable: storeAvailable ?? this.storeAvailable,
        products: products ?? this.products,
        activeProductId: clearActive ? null : (activeProductId ?? this.activeProductId),
        event: clearEvent ? null : (event ?? this.event),
      );
}

/// How long to wait for the store to report restorable purchases before
/// concluding there are none (the stores send no "nothing to restore" signal).
final restoreWaitProvider = Provider<Duration>((ref) => const Duration(seconds: 8));

final purchaseControllerProvider =
    NotifierProvider<PurchaseController, PurchaseState>(PurchaseController.new);

/// Runs the purchase flow: store sheet -> store proof -> **backend verification** ->
/// acknowledge. The app never activates a subscription itself; a purchase only
/// counts once `POST /subscriptions/verify-purchase` accepts it, and the screens
/// then re-read the status from the backend.
class PurchaseController extends Notifier<PurchaseState> {
  StreamSubscription<List<StorePurchase>>? _sub;
  Timer? _restoreTimer;
  bool _restoreSawPurchase = false;
  Future<void> _queue = Future.value();

  PurchaseService get _store => ref.read(purchaseServiceProvider);

  @override
  PurchaseState build() {
    // Listen from the start: the stores re-deliver unfinished purchases at launch.
    _sub = _store.purchases.listen(
      (list) {
        for (final p in list) {
          // One at a time, in order.
          _queue = _queue.then((_) => _handle(p)).catchError((Object e, StackTrace st) {
            AppLogger.error('Purchase update failed', e, st);
          });
        }
      },
      onError: (Object e) => AppLogger.error('Purchase stream error', e),
    );
    ref.onDispose(() {
      _sub?.cancel();
      _restoreTimer?.cancel();
    });
    return const PurchaseState();
  }

  String? get _accountId => ref.read(authControllerProvider).profile?.id;

  /// Looks the plans' product ids up in the store to get real, localized prices.
  Future<void> loadProducts(List<SubscriptionPlan> plans) async {
    final platform = ref.read(purchasePlatformProvider);
    final ids = {
      for (final p in plans) ?p.productIdFor(platform),
    };
    state = state.copyWith(phase: PurchasePhase.loadingProducts);
    try {
      final available = await _store.isAvailable();
      if (!available) {
        state = state.copyWith(phase: PurchasePhase.idle, storeAvailable: false, products: {});
        return;
      }
      final found = await _store.loadProducts(ids);
      state = state.copyWith(
        phase: PurchasePhase.idle,
        storeAvailable: true,
        products: {for (final p in found) p.id: p},
      );
    } on Object catch (e, st) {
      AppLogger.error('Could not load store products', e, st);
      state = state.copyWith(phase: PurchasePhase.idle, storeAvailable: false, products: {});
    }
  }

  Future<void> buy(SubscriptionPlan plan) async {
    if (state.busy) return;
    final productId = plan.productIdFor(ref.read(purchasePlatformProvider));
    final product = productId == null ? null : state.products[productId];
    if (product == null) {
      _emit(PurchaseEventKind.productUnavailable);
      return;
    }
    state = state.copyWith(phase: PurchasePhase.purchasing, activeProductId: product.id);
    try {
      final started = await _store.buy(product, accountId: _accountId);
      if (!started) _finish(PurchaseEventKind.failed);
      // Otherwise the result arrives on the purchase stream.
    } on Object catch (e, st) {
      AppLogger.error('Could not start purchase', e, st);
      _finish(PurchaseEventKind.failed);
    }
  }

  /// Asks the store for the account's existing purchases and re-verifies each with the backend.
  Future<void> restore() async {
    if (state.busy) return;
    state = state.copyWith(phase: PurchasePhase.restoring, clearActive: true);
    _restoreSawPurchase = false;
    try {
      if (!await _store.isAvailable()) {
        _finish(PurchaseEventKind.storeUnavailable);
        return;
      }
      await _store.restore(accountId: _accountId);
      _restoreTimer?.cancel();
      _restoreTimer = Timer(ref.read(restoreWaitProvider), () {
        if (state.phase == PurchasePhase.restoring && !_restoreSawPurchase) {
          _finish(PurchaseEventKind.restoreNone);
        }
      });
    } on Object catch (e, st) {
      AppLogger.error('Restore failed', e, st);
      _finish(PurchaseEventKind.failed);
    }
  }

  void clearEvent() => state = state.copyWith(clearEvent: true);

  // ------------------------------------------------------------------ updates

  Future<void> _handle(StorePurchase p) async {
    switch (p.status) {
      case StorePurchaseStatus.pending:
        // Waiting on the store (e.g. cash payment or parental approval). Nothing is
        // active until it completes and the backend verifies it.
        _finish(PurchaseEventKind.pending);
      case StorePurchaseStatus.canceled:
        await _safeComplete(p);
        _finish(PurchaseEventKind.cancelled);
      case StorePurchaseStatus.error:
        AppLogger.error('Store reported a purchase error: ${p.errorMessage}');
        await _safeComplete(p);
        _finish(PurchaseEventKind.failed);
      case StorePurchaseStatus.purchased:
      case StorePurchaseStatus.restored:
        await _verifyAndComplete(p);
    }
  }

  Future<void> _verifyAndComplete(StorePurchase p) async {
    // Only a signed-in account can claim a purchase. Left uncompleted, the store
    // delivers it again next time.
    if (!ref.read(authControllerProvider).isAuthenticated) return;

    _restoreSawPurchase = true;
    state = state.copyWith(phase: PurchasePhase.verifying, activeProductId: p.productId);
    final wasRestore = p.status == StorePurchaseStatus.restored;
    try {
      await ref.read(subscriptionRepositoryProvider).verifyPurchase(
            platform: ref.read(purchasePlatformProvider),
            productId: p.productId,
            proof: p.proof,
          );
    } on AppException catch (e) {
      // A definite "no" (invalid, belongs to someone else, ...) is acknowledged so the
      // store stops re-sending it. Anything temporary (offline, server or store down,
      // verification not configured) is left to retry via Restore purchases.
      if (_isDefiniteRejection(e)) await _safeComplete(p);
      _finish(PurchaseEventKind.verifyFailed, error: e);
      return;
    } on Object catch (e, st) {
      AppLogger.error('Verification failed unexpectedly', e, st);
      _finish(PurchaseEventKind.verifyFailed);
      return;
    }

    await _safeComplete(p);
    _refreshFromBackend();
    _finish(wasRestore ? PurchaseEventKind.restoreDone : PurchaseEventKind.success);
  }

  bool _isDefiniteRejection(AppException e) {
    final status = e.statusCode ?? 0;
    return status >= 400 && status < 500 && status != 401 && status != 408 && status != 429;
  }

  Future<void> _safeComplete(StorePurchase p) async {
    try {
      await _store.complete(p);
    } on Object catch (e, st) {
      AppLogger.error('Could not complete purchase', e, st);
    }
  }

  void _refreshFromBackend() {
    ref.invalidate(subscriptionStatusProvider);
    ref.invalidate(subscriptionHistoryProvider);
  }

  void _finish(PurchaseEventKind kind, {AppException? error}) {
    _restoreTimer?.cancel();
    state = state.copyWith(
      phase: PurchasePhase.idle,
      clearActive: true,
      event: PurchaseEvent(kind, error: error),
    );
  }

  void _emit(PurchaseEventKind kind) => state = state.copyWith(event: PurchaseEvent(kind));
}
