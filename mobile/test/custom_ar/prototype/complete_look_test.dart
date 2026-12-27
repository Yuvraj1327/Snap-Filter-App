import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/l10n/l10n.dart';
import 'package:snap_filter_app/features/custom_ar/look/presentation/complete_look_sheet.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_bundled.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_engine.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/look_rules.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/models/filter_models.dart';

import '../renderer/fake_ar_renderer_repository.dart';
import 'custom_ar_prototype_test.dart' show realProfiles;

/// Complete Look: one hairstyle + one beard + one moustache on the same face, and never a second moustache.
void main() {
  final json = (jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>();
  final specs = bundledSpecsFromFitJson(json);
  CustomArFilterSpec spec(String id) => specs.firstWhere((s) => s.modelId == id);
  final library = CustomArLibrary.merge(bundled: specs, remote: const []);

  group('which layer a model belongs to', () {
    test('hairstyles are hair; the Mustache model is the moustache layer; the other beards are the beard layer', () {
      expect(specs.where((s) => s.slot == LookSlot.hair), hasLength(10));
      expect(specs.where((s) => s.slot == LookSlot.moustache).map((s) => s.modelId), ['mustache']);
      expect(specs.where((s) => s.slot == LookSlot.beard).map((s) => s.modelId), unorderedEquals(['light_stubble', 'short_boxed_beard', 'full_beard', 'goatee']));
    });

    test('a moustache is still fitted like a beard (same maths) but has its own native slot', () {
      final mustache = realProfiles()['mustache']!;
      expect(mustache.kind, ArFitKind.beard);
      expect(mustache.slot, 'beard');
      final inSlot = mustache.inSlot('moustache');
      expect(inSlot.slot, 'moustache');
      expect(inSlot.toChannelMap()['kind'], 'beard', reason: 'the native fit maths is the beard one');
      expect(inSlot.withFile('/x.glb').slot, 'moustache', reason: 'the slot survives a download');
    });

    test('beards that carry their own moustache are known: full, boxed and stubble yes, goatee no', () {
      expect(spec('full_beard').includesMoustache, isTrue);
      expect(spec('short_boxed_beard').includesMoustache, isTrue);
      expect(spec('light_stubble').includesMoustache, isTrue);
      expect(spec('goatee').includesMoustache, isFalse);
      expect(spec('mustache').includesMoustache, isFalse);
      expect(spec('classic_short').includesMoustache, isFalse);
    });

    test('stated data wins over the name-based fallback', () {
      const goateeThatHasOne = CustomArFilterSpec(modelId: 'x1', name: 'Odd Goatee', kind: ArFitKind.beard, includesMoustacheHint: true);
      const fullWithout = CustomArFilterSpec(modelId: 'x2', name: 'Full Thing', kind: ArFitKind.beard, includesMoustacheHint: false);
      const moustacheByData = CustomArFilterSpec(modelId: 'x3', name: 'Fu Manchu', kind: ArFitKind.beard, slotHint: LookSlot.moustache);
      expect(goateeThatHasOne.includesMoustache, isTrue);
      expect(fullWithout.includesMoustache, isFalse);
      expect(moustacheByData.slot, LookSlot.moustache);
      expect(moustacheByData.includesMoustache, isFalse);
    });

    test('a downloadable model can state its layer in its fit data', () {
      final s = CustomArFilterSpec.fromSummary(FilterSummary.fromJson({
        'id': 'm1',
        'name': 'Handlebar',
        'category_id': 'c',
        'category_name': 'Beards',
        'sort_order': 0,
        'provider': 'custom_3d',
        'kind': 'beard',
        'model': {
          'sha256': 'a' * 64,
          'bytes': 10,
          'fit': {'kind': 'beard', 'offsetCm': [0.0, 2.45, -3.9], 'slot': 'moustache', 'includesMoustache': false},
        },
      }))!;
      expect(s.slot, LookSlot.moustache);
      expect(s.kindLabel, '3D Moustache');
    });
  });

  group('rules', () {
    test('one of each layer can be chosen independently and stay together', () {
      var look = LookSelection.empty;
      look = look.choose(spec('classic_short')).look;
      look = look.choose(spec('goatee')).look;
      final withMoustache = look.choose(spec('mustache'));
      expect(withMoustache.conflict, isNull);
      expect(withMoustache.look.all.map((s) => s.modelId), ['classic_short', 'goatee', 'mustache']);
    });

    test('changing one layer leaves the others alone', () {
      var look = const LookSelection();
      for (final id in ['classic_short', 'goatee', 'mustache']) {
        look = look.choose(spec(id)).look;
      }
      look = look.choose(spec('side_part')).look;
      expect(look.hair!.modelId, 'side_part');
      expect(look.beard!.modelId, 'goatee');
      expect(look.moustache!.modelId, 'mustache');
    });

    test('choosing what is already on takes it off; removing one layer keeps the rest', () {
      var look = const LookSelection().choose(spec('classic_short')).look.choose(spec('goatee')).look;
      expect(look.choose(spec('goatee')).look.beard, isNull);
      expect(look.without(LookSlot.hair).beard!.modelId, 'goatee');
      expect(look.without(LookSlot.hair).hair, isNull);
    });

    test('a moustache cannot be added to a beard that already has one: no duplicate moustache geometry', () {
      final look = const LookSelection().choose(spec('full_beard')).look;
      expect(look.moustacheBlocked, isTrue);
      final r = look.choose(spec('mustache'));
      expect(r.look.moustache, isNull);
      expect(r.look.beard!.modelId, 'full_beard');
      expect(r.conflict!.kind, LookConflictKind.beardAlreadyHasMoustache);
      expect(r.conflict!.beardName, 'Full Beard');
    });

    test('choosing a beard that has its own moustache takes the separate moustache off', () {
      final look = const LookSelection().choose(spec('mustache')).look.choose(spec('goatee')).look;
      expect(look.moustache, isNotNull);
      final r = look.choose(spec('full_beard'));
      expect(r.look.moustache, isNull);
      expect(r.look.beard!.modelId, 'full_beard');
      expect(r.conflict!.kind, LookConflictKind.moustacheReplacedByBeard);
      expect(r.conflict!.moustacheName, 'Mustache');
    });

    test('a chin-only beard and a moustache are a valid pair', () {
      final r = const LookSelection().choose(spec('goatee')).look.choose(spec('mustache'));
      expect(r.conflict, isNull);
      expect(r.look.all, hasLength(2));
    });

    test('after the carrying beard is removed the moustache can be added', () {
      var look = const LookSelection().choose(spec('full_beard')).look.choose(spec('full_beard')).look;
      expect(look.moustacheBlocked, isFalse);
      look = look.choose(spec('mustache')).look;
      expect(look.moustache!.modelId, 'mustache');
    });
  });

  group('engine: all layers on one face', () {
    late FakeArRendererRepository renderer;
    late CustomArEngine engine;
    late List<LookConflict> conflicts;

    setUp(() async {
      renderer = FakeArRendererRepository();
      conflicts = [];
      engine = CustomArEngine(renderer: renderer, loadProfiles: () async => realProfiles(), loadLibrary: () async => library);
      engine.conflicts.listen(conflicts.add);
      await engine.initialize();
      renderer.pushReady();
      await pumpEventQueue();
    });

    Future<void> pick(String id) => engine.applyFilter(spec(id).toArFilter());

    test('a hairstyle, a beard and a moustache are loaded into three native slots at once', () async {
      await pick('classic_short');
      await pick('goatee');
      await pick('mustache');
      expect(renderer.fitted.map((f) => f.slot), ['hair', 'beard', 'moustache']);
      expect(engine.active.keys, unorderedEquals(LookSlot.values));
      expect(engine.look.all.map((s) => s.modelId), ['classic_short', 'goatee', 'mustache']);
    });

    test('the moustache model uses the same fit maths and the same face as the beard (no separate coordinates)', () async {
      await pick('goatee');
      await pick('mustache');
      final beard = renderer.fitted.firstWhere((f) => f.slot == 'beard');
      final moustache = renderer.fitted.firstWhere((f) => f.slot == 'moustache');
      expect(moustache.toChannelMap()['kind'], beard.toChannelMap()['kind']);
      expect(moustache.offsetCm, beard.offsetCm);
      expect(moustache.jawMorph, 'jawOpen', reason: 'it follows the mouth too');
    });

    test('a beard that has a moustache is not combined with the Mustache model: the second is refused and reported', () async {
      await pick('full_beard');
      await pick('mustache');
      await pumpEventQueue();
      expect(renderer.fitted.map((f) => f.slot), ['beard'], reason: 'the moustache was never loaded');
      expect(engine.look.moustache, isNull);
      expect(conflicts.single.kind, LookConflictKind.beardAlreadyHasMoustache);
    });

    test('choosing a full beard over a moustache unloads the moustache (no duplicate geometry on screen)', () async {
      await pick('goatee');
      await pick('mustache');
      renderer.slotUnloads.clear();
      await pick('full_beard');
      expect(renderer.slotUnloads, ['moustache']);
      expect(engine.look.all.map((s) => s.modelId), ['full_beard']);
      await pumpEventQueue();
      expect(conflicts.single.kind, LookConflictKind.moustacheReplacedByBeard);
    });

    test('removing one layer unloads only that layer', () async {
      await pick('classic_short');
      await pick('goatee');
      await pick('mustache');
      renderer.slotUnloads.clear();
      await engine.removeSlot(LookSlot.beard);
      expect(renderer.slotUnloads, ['beard']);
      expect(engine.look.all.map((s) => s.modelId), ['classic_short', 'mustache']);
    });

    test('Reset all removes every layer', () async {
      await pick('classic_short');
      await pick('goatee');
      await pick('mustache');
      renderer.slotUnloads.clear();
      await engine.applyFilter(null);
      expect(renderer.slotUnloads, [null], reason: 'one call that clears every slot');
      expect(engine.active, isEmpty);
      expect(engine.look.isEmpty, isTrue);
    });

    test('after the surface is recreated every layer is loaded again', () async {
      await pick('classic_short');
      await pick('goatee');
      await pick('mustache');
      renderer.fitted.clear();
      engine.onSurfaceGone();
      renderer.pushReady();
      await pumpEventQueue();
      expect(renderer.fitted.map((f) => f.slot), unorderedEquals(['hair', 'beard', 'moustache']));
    });
  });

  group('the sheet', () {
    LookSelection look = const LookSelection();
    final taps = <String>[];
    final removed = <LookSlot>[];
    var resets = 0;

    Future<void> pump(WidgetTester tester, {bool dark = true}) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: CompleteLookSheet(
              library: library,
              look: look,
              loadingId: null,
              dark: dark,
              onChoose: (s) => taps.add(s.modelId),
              onRemove: removed.add,
              onReset: () => resets++,
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    setUp(() {
      look = const LookSelection();
      taps.clear();
      removed.clear();
      resets = 0;
    });

    testWidgets('shows the three layers; nothing is selected yet and Reset all is off', (tester) async {
      await pump(tester);
      for (final slot in LookSlot.values) {
        expect(find.byKey(Key('look-row-${slot.name}')), findsOneWidget);
      }
      expect(find.text('Complete Look'), findsOneWidget);
      expect(find.text('Nothing selected'), findsNWidgets(3));
      expect(tester.widget<TextButton>(find.byKey(const Key('look-reset'))).onPressed, isNull);
    });

    testWidgets('tapping a style reports it; every layer lists its own styles', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('look-option-custom3d:classic_short')));
      expect(taps, ['classic_short']);
      await tester.ensureVisible(find.byKey(const Key('look-option-custom3d:mustache')));
      await tester.tap(find.byKey(const Key('look-option-custom3d:mustache')));
      expect(taps, ['classic_short', 'mustache']);
    });

    testWidgets('a selected layer shows its name, can be removed on its own, and Reset all is enabled', (tester) async {
      look = const LookSelection().choose(spec('classic_short')).look.choose(spec('goatee')).look;
      await pump(tester);
      expect(find.byKey(const Key('look-status-hair')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('look-status-hair'))).data, 'Classic Short');
      await tester.tap(find.byKey(const Key('look-remove-beard')));
      expect(removed, [LookSlot.beard]);
      expect(find.byKey(const Key('look-remove-moustache')), findsNothing);
      await tester.tap(find.byKey(const Key('look-reset')));
      expect(resets, 1);
    });

    testWidgets('with a beard that has a moustache the moustache layer says so and cannot be chosen', (tester) async {
      look = const LookSelection().choose(spec('full_beard')).look;
      await pump(tester);
      expect(tester.widget<Text>(find.byKey(const Key('look-status-moustache'))).data, 'Already included in Full Beard');
      await tester.ensureVisible(find.byKey(const Key('look-option-custom3d:mustache')));
      await tester.tap(find.byKey(const Key('look-option-custom3d:mustache')), warnIfMissed: false);
      expect(taps, isEmpty);
    });

    testWidgets('the photo wording and the light style work too', (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CompleteLookSheet(library: library, look: look, loadingId: null, photo: true, dark: false, onChoose: (_) {}, onRemove: (_) {}, onReset: () {}),
        ),
      ));
      await tester.pump();
      expect(find.textContaining('this photo'), findsOneWidget);
      expect(find.byType(Builder), findsWidgets);
      // l10n is wired in (not a missing-key placeholder).
      expect(tester.element(find.byKey(const Key('complete-look-sheet'))).l10n.lookTitle, 'Complete Look');
    });
  });
}
