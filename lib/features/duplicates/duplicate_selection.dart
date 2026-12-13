import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'duplicate_selection.g.dart';

/// Items picked for the trash in the duplicates screen of one scope.
///
/// By default every item but the one to keep is picked; the state only
/// records the groups the user changed, by group id, with the item to keep
/// they were made for: while the item to keep differs (a photo removed from
/// a manual group, a split, a merge, an Undo), the saved picks are ignored
/// and the defaults apply, so the new item to keep is never picked. They are
/// not deleted: they apply again if the item to keep comes back (Undo).
@riverpod
class DuplicateSelection extends _$DuplicateSelection {
  @override
  Picks build(MediaSelection scope) => const {};

  /// Picks or unpicks the item with [id] in [group].
  void toggle(DuplicateGroup group, String id) {
    final picked = {...pickedIn(state, group)};
    if (!picked.remove(id)) picked.add(id);
    state = {...state, group.id: (best: group.best.id, ids: picked)};
  }
}

/// The picks the user made, by group id, see [DuplicateSelection].
typedef Picks = Map<int, ({String best, Set<String> ids})>;

/// Ids picked for the trash in [group], given the [changes] of a
/// [DuplicateSelection].
Set<String> pickedIn(Picks changes, DuplicateGroup group) {
  final saved = changes[group.id];
  return saved != null && saved.best == group.best.id
      ? saved.ids
      : {for (final item in group.extras) item.id};
}

/// Items picked for the trash in [group].
List<MediaItem> pickedItems(Picks changes, DuplicateGroup group) {
  final picked = pickedIn(changes, group);
  return [
    for (final item in group.items)
      if (picked.contains(item.id)) item,
  ];
}
