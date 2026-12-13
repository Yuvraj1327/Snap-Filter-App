import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../utils/app_logger.dart';
import '../data/favorites_store.dart';

/// Overridden in `main()` with the real store (and in tests).
final favoritesStoreProvider = Provider<FavoritesStore>((ref) => InMemoryFavoritesStore());

/// The ids of the favourite filters. A tap shows at once and is saved on the device.
final favoritesProvider = NotifierProvider<FavoritesController, Set<String>>(FavoritesController.new);

class FavoritesController extends Notifier<Set<String>> {
  FavoritesStore get _store => ref.read(favoritesStoreProvider);

  @override
  Set<String> build() => _store.read();

  Future<void> toggle(String filterId) async {
    final next = {...state};
    if (!next.remove(filterId)) next.add(filterId);
    state = next;
    try {
      await _store.write(next);
    } on Object catch (e, st) {
      AppLogger.error('Could not save the favourite filters', e, st);
    }
  }
}
