import 'custom_ar_catalog.dart';

/// Why a choice changed something else (or was refused). The camera turns it into a short message.
enum LookConflictKind {
  /// A beard that has its own moustache was chosen, so the separate moustache was taken off (it would have been drawn twice).
  moustacheReplacedByBeard,

  /// A moustache was chosen while the beard on already has one: the moustache was not added.
  beardAlreadyHasMoustache,
}

class LookConflict {
  const LookConflict(this.kind, {required this.beardName, this.moustacheName});

  final LookConflictKind kind;

  /// The beard that carries the moustache.
  final String beardName;
  final String? moustacheName;
}

/// What is on the face: at most one hairstyle, one beard and one moustache.
class LookSelection {
  const LookSelection({this.hair, this.beard, this.moustache});

  static const empty = LookSelection();

  final CustomArFilterSpec? hair;
  final CustomArFilterSpec? beard;
  final CustomArFilterSpec? moustache;

  CustomArFilterSpec? operator [](LookSlot slot) => switch (slot) {
        LookSlot.hair => hair,
        LookSlot.beard => beard,
        LookSlot.moustache => moustache,
      };

  bool get isEmpty => hair == null && beard == null && moustache == null;

  /// Every selected model, hair first.
  List<CustomArFilterSpec> get all => [?hair, ?beard, ?moustache];

  /// The moustache slot cannot be used because the beard on already includes a moustache.
  bool get moustacheBlocked => beard?.includesMoustache ?? false;

  LookSelection _with(LookSlot slot, CustomArFilterSpec? spec) => LookSelection(
        hair: slot == LookSlot.hair ? spec : hair,
        beard: slot == LookSlot.beard ? spec : beard,
        moustache: slot == LookSlot.moustache ? spec : moustache,
      );

  /// Removes one layer.
  LookSelection without(LookSlot slot) => _with(slot, null);

  /// The result of choosing [spec]: it goes to its own layer (choosing the one that is already on takes it off, like the filter
  /// strip always did), and the rules that keep a look from drawing a moustache twice are applied.
  ({LookSelection look, LookConflict? conflict}) choose(CustomArFilterSpec spec) {
    final slot = spec.slot;
    if (this[slot]?.filterId == spec.filterId) return (look: without(slot), conflict: null);
    switch (slot) {
      case LookSlot.hair:
        return (look: _with(slot, spec), conflict: null);
      case LookSlot.beard:
        if (spec.includesMoustache && moustache != null) {
          return (
            look: _with(LookSlot.beard, spec).without(LookSlot.moustache),
            conflict: LookConflict(LookConflictKind.moustacheReplacedByBeard, beardName: spec.name, moustacheName: moustache!.name),
          );
        }
        return (look: _with(slot, spec), conflict: null);
      case LookSlot.moustache:
        final carrier = beard;
        if (carrier != null && carrier.includesMoustache) {
          return (look: this, conflict: LookConflict(LookConflictKind.beardAlreadyHasMoustache, beardName: carrier.name, moustacheName: spec.name));
        }
        return (look: _with(slot, spec), conflict: null);
    }
  }
}
