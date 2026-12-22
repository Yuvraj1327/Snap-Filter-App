import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/home/presentation/widgets/home_nav_bar.dart';
import 'package:snap_filter_app/app.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/filters/application/favorites_controller.dart';
import 'package:snap_filter_app/features/filters/application/filter_providers.dart';
import 'package:snap_filter_app/features/filters/data/favorites_store.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';

import '../camera/camera_fakes.dart';
import '../support/fakes.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeProfileRepository profiles;
  late FakeCameraService camera;
  late FakeFilterRepository catalog;
  late InMemoryFavoritesStore favourites;

  Future<void> pumpHome(
    WidgetTester tester, {
    Size size = const Size(1080, 2340),
    double ratio = 3,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(testConfig),
        localeStoreProvider.overrideWithValue(FakeLocaleStore()),
        authRepositoryProvider.overrideWithValue(auth),
        profileRepositoryProvider.overrideWithValue(profiles),
        cameraServiceProvider.overrideWithValue(camera),
        faceTrackerProvider.overrideWithValue(FakeFaceTracker()),
        filterRepositoryProvider.overrideWithValue(catalog),
        favoritesStoreProvider.overrideWithValue(favourites),
        bundledFiltersProvider.overrideWithValue(const []), // these tests are about the API catalogue
      ],
      child: const SnapFilterApp(),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    auth = FakeAuthRepository(hasSession: true);
    profiles = FakeProfileRepository();
    camera = FakeCameraService();
    favourites = InMemoryFavoritesStore();
    catalog = FakeFilterRepository()
      ..categoryList = [
        testCategory('c-hair', 'Hair Styles', order: 1, count: 3),
        testCategory('c-beard', 'Beard Looks', order: 2, count: 1),
        testCategory('c-fun', 'Fun', order: 3, count: 0),
      ]
      ..filterList = [
        testSummaryIn('f1', 'Wave Cut', 'Hair Styles', category: 'c-hair'),
        testSummaryIn('f2', 'Fade', 'Hair Styles', category: 'c-hair'),
        testSummaryIn('f3', 'Quiff', 'Hair Styles', category: 'c-hair'),
        testSummaryIn('f4', 'Full Beard', 'Beard Looks', category: 'c-beard'),
      ]
      ..featuredList = [testSummaryIn('f4', 'Full Beard', 'Beard Looks', category: 'c-beard')];
  });

  testWidgets('shows the header, banner, shortcuts and the bottom bar', (tester) async {
    await pumpHome(tester);
    expect(find.text('New Looks'), findsOneWidget);
    expect(find.textContaining('Find Your New Look'), findsOneWidget);
    expect(find.byKey(const Key('home-banner')), findsOneWidget);
    expect(find.text('Hair Styles'), findsWidgets);
    expect(find.text('Beard Styles'), findsOneWidget);
    expect(find.text('Face Filters'), findsOneWidget);
    expect(find.text('Categories'), findsOneWidget);
    for (final label in ['Home', 'Explore', 'Gallery', 'Settings']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.byKey(const Key('home-camera')), findsOneWidget);
  });

  testWidgets('the banner is shown at its own proportions, not stretched', (tester) async {
    await pumpHome(tester, size: const Size(800, 1600), ratio: 2);
    final size = tester.getSize(find.byKey(const Key('home-banner')));
    expect(size.width / size.height, closeTo(2172 / 724, 0.02));
  });

  testWidgets('the banner and the centre button open the camera', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('home-banner')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close camera'), findsOneWidget);
    await tester.tap(find.byTooltip('Close camera'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('home-camera')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close camera'), findsOneWidget);
  });

  testWidgets('Trending Looks shows the featured filters from the API', (tester) async {
    await pumpHome(tester);
    expect(find.text('Trending Looks'), findsOneWidget);
    final trending = find.descendant(of: find.byKey(const Key('trending-list')), matching: find.byType(Semantics));
    expect(trending, findsWidgets);
    expect(find.descendant(of: find.byKey(const Key('trending-list')), matching: find.text('Full Beard')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('trending-list')), matching: find.text('Wave Cut')), findsNothing);
  });

  testWidgets('with nothing featured it falls back to the catalogue', (tester) async {
    catalog.featuredList = const [];
    await pumpHome(tester);
    expect(find.descendant(of: find.byKey(const Key('trending-list')), matching: find.text('Wave Cut')), findsOneWidget);
  });

  testWidgets('when nothing can be loaded it says so and offers to retry', (tester) async {
    catalog
      ..featuredError = const AppException.network()
      ..filtersError = const AppException.network();
    await pumpHome(tester);
    expect(find.byKey(const Key('trending-empty')), findsOneWidget);
    expect(find.text("Couldn't load looks right now."), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the heart marks a favourite, saves it, and unmarks it', (tester) async {
    await pumpHome(tester);
    final heart = find.byKey(const Key('favourite-f4'));
    expect(find.descendant(of: heart, matching: find.byIcon(Icons.favorite_border)), findsOneWidget);

    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(find.descendant(of: heart, matching: find.byIcon(Icons.favorite)), findsOneWidget);
    expect(favourites.read(), {'f4'});
    // Tapping the heart does not open the camera.
    expect(find.byTooltip('Close camera'), findsNothing);

    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(favourites.read(), isEmpty);
  });

  testWidgets('favourites saved earlier are shown filled', (tester) async {
    favourites = InMemoryFavoritesStore({'f4'});
    await pumpHome(tester);
    expect(find.descendant(of: find.byKey(const Key('favourite-f4')), matching: find.byIcon(Icons.favorite)), findsOneWidget);
  });

  testWidgets('tapping a trending look opens the camera', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('filter-card-f4')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close camera'), findsOneWidget);
  });

  testWidgets('Popular Collections lists real categories with their looks count', (tester) async {
    await pumpHome(tester);
    await tester.scrollUntilVisible(find.text('Popular Collections'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Popular Collections'), findsOneWidget);
    expect(find.text('3 Looks'), findsOneWidget);
    expect(find.text('1 Look'), findsOneWidget);
    // A category with no looks is not advertised.
    expect(find.byKey(const Key('collection-c-fun')), findsNothing);
  });

  testWidgets('a shortcut opens Explore on the matching category', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('home-cat-hair')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-grid')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-2d:f1')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-2d:f4')), findsNothing); // the Hairstyles chip is selected
  });

  testWidgets('See All opens Explore with everything; chips narrow it down', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('trending-see-all')));
    await tester.pumpAndSettle();
    expect(find.text('Explore'), findsWidgets);
    expect(find.byKey(const Key('explore-card-2d:f1')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-2d:f4')), findsOneWidget);

    await tester.tap(find.byKey(const Key('explore-beards')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-card-2d:f1')), findsNothing);
    expect(find.byKey(const Key('explore-card-2d:f4')), findsOneWidget);

    await tester.tap(find.byKey(const Key('explore-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-card-2d:f1')), findsOneWidget);
  });

  testWidgets('Try On opens the camera (browsing the card list did not)', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('nav-explore')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close camera'), findsNothing); // Explore alone never opens the camera
    await tester.tap(find.byKey(const Key('explore-tryon-2d:f2')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close camera'), findsOneWidget);
  });

  testWidgets('the bar opens Gallery and Settings; the avatar (top right) opens Profile; the bell notifications',
      (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('nav-gallery')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-screen')), findsNothing);
    expect(find.byKey(const Key('nav-home')), findsOneWidget); // the bar stays
    await tester.tap(find.byKey(const Key('nav-home')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-screen')), findsOneWidget);

    expect(find.byKey(const Key('nav-profile')), findsNothing, reason: 'Profile is no longer in the bar');
    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-profile')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-home')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-account')), findsOneWidget);
    await tester.tap(find.byKey(const Key('home-account')));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.byKey(const Key('settings-profile')), findsNothing, reason: 'the avatar opens Profile, not Settings');
  });

  group('responsive: no overflow', () {
    const sizes = {
      'small phone (320x568)': (Size(320, 568), 1.0),
      'iPhone SE (375x667)': (Size(375, 667), 1.0),
      'typical (393x852)': (Size(393, 852), 1.0),
      'large text (360x640)': (Size(360, 640), 1.6),
      'tablet (820x1180)': (Size(820, 1180), 1.0),
      'landscape phone (800x360)': (Size(800, 360), 1.0),
    };
    for (final entry in sizes.entries) {
      testWidgets(entry.key, (tester) async {
        final (size, scale) = entry.value;
        await pumpHome(tester, size: size, ratio: 1, textScale: scale);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(find.text('Popular Collections'), 300,
            scrollable: find.byType(Scrollable).first);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('home-camera')), findsOneWidget);
      });
    }
  });

  group('the bottom bar stays while pages change', () {
    testWidgets('it is on Explore, Gallery, Settings, Profile and the pages opened from them', (tester) async {
      await pumpHome(tester);
      for (final tab in ['nav-explore', 'nav-gallery', 'nav-settings']) {
        await tester.tap(find.byKey(Key(tab)));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nav-home')), findsOneWidget, reason: tab);
        expect(find.byKey(const Key('home-camera')), findsOneWidget, reason: tab);
      }
      // Profile (from the Home avatar) and a settings sub-page keep the bar too.
      await tester.tap(find.byKey(const Key('nav-home')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-account')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-home')), findsOneWidget);
      await tester.tap(find.byKey(const Key('nav-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-appearance')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-home')), findsOneWidget);
    });

    testWidgets('the camera is full screen, without the bar', (tester) async {
      await pumpHome(tester);
      await tester.tap(find.byKey(const Key('nav-explore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-camera')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close camera'), findsOneWidget);
      expect(find.byKey(const Key('nav-home')), findsNothing);
      await tester.tap(find.byTooltip('Close camera'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-explore')), findsOneWidget);
    });

    test('the selected tab follows the page', () {
      expect(navTabFor('/home'), 'home');
      expect(navTabFor('/explore'), 'explore');
      expect(navTabFor('/gallery'), 'gallery');
      expect(navTabFor('/settings'), 'settings');
      expect(navTabFor('/settings/appearance'), 'settings');
      expect(navTabFor('/profile'), isNull, reason: 'Profile is opened from the avatar, it is not a tab');
      expect(navTabFor('/profile/edit'), isNull);
    });

    testWidgets('the camera button works across its whole circle, also above the bar', (tester) async {
      await pumpHome(tester);
      final rect = tester.getRect(find.byKey(const Key('home-camera')));
      final bar = tester.getTopLeft(find.byKey(const Key('nav-home')));
      expect(rect.top, lessThan(bar.dy)); // it rises above the bar
      await tester.tapAt(rect.topCenter + const Offset(0, 6));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close camera'), findsOneWidget);
    });
  });
}
