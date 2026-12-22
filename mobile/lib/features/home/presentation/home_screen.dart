import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/filter_models.dart';
import '../../../shared/widgets/wave_page.dart';
import '../../ads/presentation/ad_banner.dart';
import '../../filters/application/filter_providers.dart';
import '../../notifications/application/inbox_providers.dart';
import 'widgets/collections_section.dart';
import 'widgets/home_banner.dart';
import 'widgets/home_header.dart';
import 'widgets/quick_categories.dart';
import 'widgets/trending_section.dart';
import 'widgets/try_new_look_section.dart';

/// Home: the hero banner (opens the camera), category shortcuts, trending looks and popular
/// collections from the catalogue, with the bottom navigation bar.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = WaveStyle.of(context);
    final categories = ref.watch(filterCategoriesProvider).value ?? const <FilterCategory>[];

    Future<void> refresh() async {
      ref.read(filtersRevisionProvider.notifier).bump();
      ref.invalidate(inboxProvider);
      await ref.read(featuredFiltersProvider.future).catchError((_) => <FilterSummary>[]);
    }

    return Scaffold(
      key: const Key('home-screen'),
      backgroundColor: style.light ? const Color(0xFFF4F8FE) : null,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: style.light
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFE9F3FE), Color(0xFFF7FAFF), Colors.white],
                  stops: [0, 0.4, 1],
                )
              : null,
        ),
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: RefreshIndicator(
                onRefresh: refresh,
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    const HomeHeader(),
                    const SizedBox(height: 8),
                    const HomeBanner(),
                    const SizedBox(height: 18),
                    QuickCategories(categories: categories),
                    const TryNewLookSection(),
                    const TrendingSection(),
                    const CollectionsSection(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: const AdBanner(),
    );
  }
}
