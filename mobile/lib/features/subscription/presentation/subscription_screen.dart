import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../application/purchase_controller.dart';
import '../application/subscription_providers.dart';
import '../data/subscription_models.dart';

/// Text announcing the result of a purchase attempt.
String purchaseEventText(AppLocalizations l10n, PurchaseEvent event) {
  switch (event.kind) {
    case PurchaseEventKind.success:
      return l10n.subSuccess;
    case PurchaseEventKind.restoreDone:
      return l10n.subRestoreDone;
    case PurchaseEventKind.restoreNone:
      return l10n.subRestoreNone;
    case PurchaseEventKind.pending:
      return l10n.subPending;
    case PurchaseEventKind.cancelled:
      return l10n.subCancelled;
    case PurchaseEventKind.failed:
      return l10n.subFailed;
    case PurchaseEventKind.storeUnavailable:
      return l10n.subStoreUnavailable;
    case PurchaseEventKind.productUnavailable:
      return l10n.subNotInStore;
    case PurchaseEventKind.verifyFailed:
      final e = event.error;
      final status = e?.statusCode ?? 0;
      // A definite "no" from the backend gets its specific reason; anything temporary
      // tells the customer how to recover if they were charged.
      final definite = e != null && status >= 400 && status < 500 && status != 401 && status != 429;
      return definite ? errorText(l10n, e) : l10n.subVerifyFailed;
  }
}

class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen> {
  @override
  void initState() {
    super.initState();
    // Start from fresh data every time the screen opens.
    Future.microtask(() async {
      if (!mounted) return;
      ref.invalidate(subscriptionStatusProvider);
      ref.invalidate(subscriptionHistoryProvider);
      try {
        final plans = await ref.read(subscriptionPlansProvider.future);
        if (mounted) await ref.read(purchaseControllerProvider.notifier).loadProducts(plans);
      } on Object {
        // The plans list shows its own error and retry.
      }
    });
  }

  Future<void> _reload() async {
    ref.invalidate(subscriptionPlansProvider);
    ref.invalidate(subscriptionStatusProvider);
    ref.invalidate(subscriptionHistoryProvider);
    final plans = await ref.read(subscriptionPlansProvider.future);
    if (mounted) await ref.read(purchaseControllerProvider.notifier).loadProducts(plans);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final purchase = ref.watch(purchaseControllerProvider);
    final controller = ref.read(purchaseControllerProvider.notifier);

    ref.listen<PurchaseEvent?>(purchaseControllerProvider.select((s) => s.event), (_, event) {
      if (event == null) return;
      final text = purchaseEventText(context.l10n, event);
      final good = event.kind == PurchaseEventKind.success ||
          event.kind == PurchaseEventKind.restoreDone ||
          event.kind == PurchaseEventKind.restoreNone ||
          event.kind == PurchaseEventKind.pending ||
          event.kind == PurchaseEventKind.cancelled;
      good ? AppMessages.success(context, text) : AppMessages.error(context, text);
      controller.clearEvent();
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.subTitle)),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            if (purchase.phase == PurchasePhase.verifying) ...[
              _Progress(text: l10n.subVerifying),
              const SizedBox(height: AppSpacing.md),
            ],
            if (purchase.phase == PurchasePhase.restoring) ...[
              _Progress(text: l10n.subRestoring),
              const SizedBox(height: AppSpacing.md),
            ],
            const _CurrentCard(),
            const SizedBox(height: AppSpacing.lg),
            const _PlansSection(),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              key: const Key('restore-purchases'),
              label: l10n.subRestore,
              style: AppButtonStyle.secondary,
              onPressed: purchase.busy ? null : controller.restore,
            ),
            const SizedBox(height: AppSpacing.lg),
            const _HistorySection(),
            const SizedBox(height: AppSpacing.md),
            _Hint(text: l10n.subManageHint),
          ],
        ),
      ),
    );
  }
}

String _date(BuildContext context, DateTime? d) =>
    d == null ? '—' : MaterialLocalizations.of(context).formatMediumDate(d.toLocal());

class _Progress extends StatelessWidget {
  const _Progress({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          key: const Key('purchase-progress'),
          leading: const SizedBox(
              width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          title: Text(text),
        ),
      );
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Text(text,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.sm, bottom: AppSpacing.sm),
      child: Text(text,
          style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
    );
  }
}

String _statusLabel(AppLocalizations l10n, UserSubscription s) => switch (s.status) {
      'active' => l10n.subStatusActive,
      'cancelled' => l10n.subStatusCancelled,
      _ => l10n.subStatusExpired,
    };

class _CurrentCard extends ConsumerWidget {
  const _CurrentCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final status = ref.watch(subscriptionStatusProvider);
    final history = ref.watch(subscriptionHistoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(l10n.subCurrent),
        status.when(
          loading: () => const Card(
              child: Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: Center(child: CircularProgressIndicator()))),
          error: (e, _) => Card(
            child: ListTile(
              title: Text(e is AppException ? errorText(l10n, e) : l10n.errorUnknown),
              trailing: TextButton(
                onPressed: () => ref.invalidate(subscriptionStatusProvider),
                child: Text(l10n.commonTryAgain),
              ),
            ),
          ),
          data: (info) {
            final sub = info.subscription;
            if (info.isSubscribed && sub != null) {
              final until = _date(context, sub.expiresAt);
              return Card(
                child: ListTile(
                  key: const Key('subscription-active'),
                  leading: const Icon(Icons.workspace_premium_outlined),
                  title: Text(sub.status == 'cancelled'
                      ? l10n.subCancelledUntil(sub.planName, until)
                      : l10n.subActiveUntil(sub.planName, until)),
                  trailing: Chip(label: Text(_statusLabel(l10n, sub))),
                ),
              );
            }
            // Not subscribed: say so, and tell the customer if a subscription lapsed.
            final lapsed = history.maybeWhen(
              data: (items) => items.any((i) => i.status == 'expired' || !i.isValid),
              orElse: () => false,
            );
            return Card(
              child: ListTile(
                key: const Key('subscription-none'),
                leading: const Icon(Icons.workspace_premium_outlined),
                title: Text(l10n.subNone),
                subtitle: lapsed ? Text(l10n.subExpiredNotice) : null,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _PlansSection extends ConsumerWidget {
  const _PlansSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final plans = ref.watch(subscriptionPlansProvider);
    final purchase = ref.watch(purchaseControllerProvider);
    final currentPlanId = ref.watch(subscriptionStatusProvider).maybeWhen(
          data: (s) => s.isSubscribed ? s.subscription?.planId : null,
          orElse: () => null,
        );
    final platform = ref.watch(purchasePlatformProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(l10n.subPlans),
        plans.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.md),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Card(
            child: ListTile(
              title: Text(e is AppException ? errorText(l10n, e) : l10n.subPlansLoadFailed),
              trailing: TextButton(
                onPressed: () => ref.invalidate(subscriptionPlansProvider),
                child: Text(l10n.commonTryAgain),
              ),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(l10n.subPlansEmpty, key: const Key('plans-empty')),
              );
            }
            return Column(
              children: [
                for (final plan in list)
                  _PlanCard(
                    plan: plan,
                    platform: platform,
                    purchase: purchase,
                    isCurrent: plan.id == currentPlanId,
                  ),
                _Hint(text: l10n.subStoreLoadingPrices),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _PlanCard extends ConsumerWidget {
  const _PlanCard({
    required this.plan,
    required this.platform,
    required this.purchase,
    required this.isCurrent,
  });

  final SubscriptionPlan plan;
  final String platform;
  final PurchaseState purchase;
  final bool isCurrent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final productId = plan.productIdFor(platform);
    final product = productId == null ? null : purchase.products[productId];
    // The store's own price is what the customer pays; the backend's recorded price is
    // shown only until/unless the store cannot supply one.
    final price = product?.price ??
        '${plan.priceAmount.toStringAsFixed(plan.priceAmount % 1 == 0 ? 0 : 2)} ${plan.currencyCode}';
    final duration = l10n.subDurationDays(plan.durationDays);
    final canBuy = product != null && purchase.storeAvailable && !purchase.busy && !isCurrent;

    return Card(
      key: Key('plan-${plan.id}'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(plan.name, style: theme.textTheme.titleMedium)),
                if (isCurrent) Chip(label: Text(l10n.subCurrentPlanBadge)),
              ],
            ),
            if (plan.description != null && plan.description!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(plan.description!, style: theme.textTheme.bodyMedium),
              ),
            const SizedBox(height: AppSpacing.sm),
            Text(l10n.subPriceFor(price, duration),
                key: Key('plan-price-${plan.id}'), style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.md),
            if (!purchase.storeAvailable)
              Text(l10n.subStoreUnavailable,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))
            else if (product == null && purchase.phase != PurchasePhase.loadingProducts)
              Text(l10n.subNotInStore,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            if (purchase.storeAvailable && (product != null || isCurrent))
              AppButton(
                key: Key('subscribe-${plan.id}'),
                label: l10n.subSubscribe,
                loading: purchase.phase == PurchasePhase.purchasing &&
                    purchase.activeProductId == productId,
                onPressed: canBuy
                    ? () => ref.read(purchaseControllerProvider.notifier).buy(plan)
                    : null,
              ),
          ],
        ),
      ),
    );
  }
}

class _HistorySection extends ConsumerWidget {
  const _HistorySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final history = ref.watch(subscriptionHistoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(l10n.subHistory),
        history.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.md),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Card(
            child: ListTile(
              title: Text(e is AppException ? errorText(l10n, e) : l10n.errorUnknown),
              trailing: TextButton(
                onPressed: () => ref.invalidate(subscriptionHistoryProvider),
                child: Text(l10n.commonTryAgain),
              ),
            ),
          ),
          data: (items) => items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(l10n.subHistoryEmpty, key: const Key('history-empty')),
                )
              : Card(
                  child: Column(
                    children: [
                      for (final s in items)
                        ListTile(
                          key: Key('history-${s.id}'),
                          leading: const Icon(Icons.receipt_long_outlined),
                          title: Text(s.planName),
                          subtitle: Text(l10n.subHistoryRange(
                              _date(context, s.startsAt), _date(context, s.expiresAt))),
                          trailing: Chip(label: Text(_statusLabel(l10n, s))),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
