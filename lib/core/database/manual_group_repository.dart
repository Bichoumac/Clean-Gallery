import 'package:clean_gallery/analysis/best_picker.dart';
import 'package:clean_gallery/core/database/among.dart';
import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/media_index_repository.dart';
import 'package:drift/drift.dart';

/// The groups the user built by hand, in the `manual_groups` and
/// `manual_group_items` tables (issue #24).
///
/// They are kept apart from the automatic groups, which each analysis
/// rebuilds, so a manual group survives any analysis. Only rows change
/// here: no file is moved, copied or deleted. Reads for screens are in
/// `MediaIndexRepository.duplicateGroups`.
///
/// The item to keep (position 0) of a new or merged group is chosen by
/// [pickBest], the rule of the automatic groups; adding keeps the current
/// one.
final class ManualGroupRepository {
  /// Creates the repository on [_db].
  const ManualGroupRepository(this._db);

  final AppDatabase _db;

  /// A number increased on every change to the manual groups, so the
  /// duplicate lists reload.
  Stream<int> watchChanges() {
    var changes = 0;
    return _db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            _db.manualGroups,
            _db.manualGroupItems,
          ]),
        )
        .map((_) => ++changes);
  }

  /// The id of the group that holds exactly the items with [ids], in any
  /// order, or `null`.
  Future<int?> findExact(Iterable<String> ids) async {
    final wanted = _keys(ids).toSet();
    if (wanted.length < 2) return null;
    // A group shows only its items outside the trash: compare with those.
    final trashed = {
      for (final row in await _db.select(_db.trashEntries).get()) row.assetId,
    };
    final members = <int, Set<int>>{};
    for (final row in await _db.select(_db.manualGroupItems).get()) {
      if (!trashed.contains(row.assetId)) {
        (members[row.groupId] ??= {}).add(row.assetId);
      }
    }
    for (final MapEntry(:key, :value) in members.entries) {
      if (value.length == wanted.length && value.containsAll(wanted)) {
        return key;
      }
    }
    return null;
  }

  /// Creates a group of the items with [ids], the best of them first.
  /// Returns its id, or `null` when fewer than two different items are
  /// given.
  Future<int?> create(Iterable<String> ids, {DateTime? now}) async =>
      (await createChecked(ids, now: now))?.groupId;

  /// As [create], also telling whether a pair marked "Not duplicates" is
  /// together in the new group, with what undoes it.
  Future<ManualChange?> createChecked(
    Iterable<String> ids, {
    DateTime? now,
  }) async {
    final keys = _keys(ids);
    if (keys.length < 2) return null;
    return await _db.transaction(() async {
      final id = await _db
          .into(_db.manualGroups)
          .insert(
            ManualGroupsCompanion.insert(createdAt: now ?? DateTime.now()),
          );
      await _insert(id, await _bestFirst(keys), from: 0);
      return ManualChange(
        groupId: id,
        ignoredPair: await _ignoredTogether(keys, const []),
        undo: ManualBackup._(const [], const [], drop: id),
      );
    });
  }

  /// Adds the items with [ids] to group [groupId], after its own, the best
  /// one staying the same. `null` when the group no longer exists (it was
  /// ungrouped or merged meanwhile).
  Future<ManualAdd?> add(int groupId, Iterable<String> ids) async {
    return await _db.transaction(() async {
      if (!await _exists(groupId)) return null;
      final present = await _members(groupId);
      final added = [
        for (final key in _keys(ids))
          if (!present.contains(key)) key,
      ];
      final ignored = await _ignoredTogether(
        [...present, ...added],
        [present.toSet()],
      );
      await _insert(groupId, added, from: await _nextPosition(groupId));
      return ManualAdd(added: added, ignoredPair: ignored);
    });
  }

  /// Removes the items with [keys] from group [groupId] (the undo of
  /// [add]).
  Future<void> removeItems(int groupId, Iterable<int> keys) => (_db.delete(
    _db.manualGroupItems,
  )..where((t) => t.groupId.equals(groupId) & t.assetId.among(keys))).go();

  /// Merges the manual groups [groupIds] and the groups [others] (lists of
  /// item ids, e.g. the items of automatic groups) into one group: the union
  /// of everything, an item in several counted once. The best of the union
  /// comes first, the others in the order of the groups. The result is the
  /// first of [groupIds] that still exists (the other groups are deleted),
  /// or a new group when none does. `null` when the union has fewer than two
  /// items.
  Future<ManualChange?> merge(
    List<int> groupIds,
    Iterable<Iterable<String>> others, {
    DateTime? now,
  }) async {
    return await _db.transaction(() async {
      final existing = [
        for (final id in groupIds)
          if (await _exists(id)) id,
      ];
      final sources = <List<int>>[
        for (final id in existing) await _members(id),
        for (final group in others) _keys(group),
      ];
      final union = <int>{for (final source in sources) ...source};
      if (union.length < 2) return null;
      final ignored = await _ignoredTogether(union, [
        for (final source in sources) source.toSet(),
      ]);
      final backup = await _backup(existing);
      if (existing.isEmpty) {
        final id = (await create(union.map((k) => '$k'), now: now))!;
        return ManualChange(
          groupId: id,
          ignoredPair: ignored,
          undo: ManualBackup._(const [], const [], drop: id),
        );
      }
      final target = existing.first;
      final present = await _members(target);
      await _insert(target, [
        for (final key in union)
          if (!present.contains(key)) key,
      ], from: await _nextPosition(target));
      for (final other in existing.skip(1)) {
        await _deleteRow(other);
      }
      await _reorder(target, await _bestFirst(union.toList()));
      return ManualChange(groupId: target, ignoredPair: ignored, undo: backup);
    });
  }

  /// Takes the item with [assetKey] out of group [groupId]; the file and
  /// the item's other groups are untouched. When it was the best shown (the
  /// first item outside the trash), the best of the rest outside the trash
  /// ([pickBest]) takes position 0 and the others keep their order. A group
  /// left with fewer than two items outside the trash is deleted. Returns
  /// what [restore] needs to put the item back at its place, or `null` when
  /// the group or the item is not there.
  Future<ManualBackup?> removeItem(int groupId, int assetKey) =>
      _db.transaction(() async {
        final members = await _members(groupId);
        if (!members.contains(assetKey)) return null;
        final backup = await _backup([groupId]);
        final shownBest = (await _outsideTrash(members)).firstOrNull;
        await removeItems(groupId, [assetKey]);
        await _settle(groupId, [
          for (final key in members)
            if (key != assetKey) key,
        ], wasBest: shownBest == assetKey);
        return backup;
      });

  /// Takes the items with [ids] out of every manual group; a group left with
  /// fewer than two items outside the trash is deleted. Returns what
  /// [restore] needs to undo it, or `null` when no group holds them.
  Future<ManualBackup?> removeEverywhere(Iterable<String> ids) =>
      _db.transaction(() async {
        final out = _keys(ids).toSet();
        final groupIds = {
          for (final row in await _db.select(_db.manualGroupItems).get())
            if (out.contains(row.assetId)) row.groupId,
        };
        if (groupIds.isEmpty) return null;
        final backup = await _backup(groupIds.toList());
        for (final id in groupIds) {
          final members = await _members(id);
          final shownBest = (await _outsideTrash(members)).firstOrNull;
          await removeItems(id, members.where(out.contains));
          await _settle(id, [
            for (final key in members)
              if (!out.contains(key)) key,
          ], wasBest: out.contains(shownBest));
        }
        return backup;
      });

  /// Moves the items with [assetKeys] out of group [groupId] into a new
  /// group, the best of them ([pickBest], outside the trash) first. The
  /// original keeps the rest, its best chosen again when it left, and is
  /// deleted with fewer than two items. Returns the new group and what
  /// [restore] needs to put both groups back as they were. `null` when the
  /// group is missing, fewer than two of the items are in it, or they are
  /// all its items.
  Future<ManualSplit?> split(
    int groupId,
    Iterable<int> assetKeys, {
    DateTime? now,
  }) => _db.transaction(() async {
    final members = await _members(groupId);
    final moved = [
      for (final key in members)
        if (assetKeys.contains(key)) key,
    ];
    if (moved.length < 2 || moved.length == members.length) return null;
    final backup = await _backup([groupId]);
    final shownBest = (await _outsideTrash(members)).firstOrNull;
    final rest = [
      for (final key in members)
        if (!moved.contains(key)) key,
    ];
    final id = await _db
        .into(_db.manualGroups)
        .insert(ManualGroupsCompanion.insert(createdAt: now ?? DateTime.now()));
    await _insert(id, await _bestFirst(moved), from: 0);
    await removeItems(groupId, moved);
    await _settle(groupId, rest, wasBest: moved.contains(shownBest));
    return ManualSplit(
      groupId: id,
      undo: ManualBackup._(backup.groups, backup.items, drop: id),
    );
  });

  /// After items left group [groupId], [rest] being the ones that stay in
  /// order: deletes the group when fewer than two of them are outside the
  /// trash, else puts the best of them first when the best shown left.
  Future<void> _settle(
    int groupId,
    List<int> rest, {
    required bool wasBest,
  }) async {
    if ((await _outsideTrash(rest)).length < 2) {
      await _deleteRow(groupId);
    } else if (wasBest) {
      await _reorder(groupId, await _bestFirst(rest));
    }
  }

  /// The items of [keys] that are not in the trash, in order. The first of
  /// a group is the one the screens show as its best.
  Future<List<int>> _outsideTrash(List<int> keys) async {
    final trashed = {
      for (final row in await _db.select(_db.trashEntries).get()) row.assetId,
    };
    return [
      for (final key in keys)
        if (!trashed.contains(key)) key,
    ];
  }

  /// Deletes group [id] and its list; the files stay. Returns what
  /// [restore] needs to bring it back, or `null` when there was no such
  /// group.
  Future<ManualBackup?> delete(int id) => _db.transaction(() async {
    final backup = await _backup([id]);
    if (backup.groups.isEmpty) return null;
    await _deleteRow(id);
    return backup;
  });

  /// Brings back the groups of [backup] with their ids, items and order,
  /// first deleting the group the change made, if any (Undo).
  Future<void> restore(ManualBackup backup) => _db.transaction(() async {
    for (final id in [
      for (final group in backup.groups) group.id,
      ?backup.drop,
    ]) {
      await _deleteRow(id);
    }
    await _db.batch((batch) {
      batch
        ..insertAll(_db.manualGroups, backup.groups)
        ..insertAll(_db.manualGroupItems, backup.items);
    });
  });

  /// Removes the items with [ids] from every group, once they are deleted
  /// from the device for good.
  Future<void> forget(Iterable<String> ids) {
    final keys = [for (final id in ids) ?int.tryParse(id)];
    return (_db.delete(
      _db.manualGroupItems,
    )..where((t) => t.assetId.among(keys))).go();
  }

  Future<ManualBackup> _backup(List<int> groupIds) async {
    final groups = await (_db.select(
      _db.manualGroups,
    )..where((t) => t.id.among(groupIds))).get();
    final items = await (_db.select(
      _db.manualGroupItems,
    )..where((t) => t.groupId.among(groupIds))).get();
    return ManualBackup._(groups, items);
  }

  Future<void> _deleteRow(int id) =>
      (_db.delete(_db.manualGroups)..where((t) => t.id.equals(id))).go();

  Future<bool> _exists(int groupId) async =>
      await (_db.select(
        _db.manualGroups,
      )..where((t) => t.id.equals(groupId))).getSingleOrNull() !=
      null;

  /// The position after the last item of group [groupId], so that
  /// positions stay distinct after items were removed.
  Future<int> _nextPosition(int groupId) async {
    final last = _db.manualGroupItems.position.max();
    final query = _db.selectOnly(_db.manualGroupItems)
      ..addColumns([last])
      ..where(_db.manualGroupItems.groupId.equals(groupId));
    final row = await query.getSingle();
    return (row.read(last) ?? -1) + 1;
  }

  /// Items of group [groupId] in their order, trashed or not.
  Future<List<int>> _members(int groupId) async {
    final items = _db.manualGroupItems;
    final rows =
        await (_db.select(items)
              ..where((t) => t.groupId.equals(groupId))
              ..orderBy([(t) => OrderingTerm.asc(t.position)]))
            .get();
    return [for (final row in rows) row.assetId];
  }

  Future<void> _insert(int groupId, List<int> keys, {required int from}) =>
      _db.batch((batch) {
        batch.insertAll(_db.manualGroupItems, [
          for (final (i, key) in keys.indexed)
            ManualGroupItemsCompanion.insert(
              groupId: groupId,
              assetId: key,
              position: from + i,
            ),
        ]);
      });

  /// Gives the items of group [groupId] the positions of [ordered].
  Future<void> _reorder(int groupId, List<int> ordered) async {
    for (final (i, key) in ordered.indexed) {
      await (_db.update(_db.manualGroupItems)
            ..where((t) => t.groupId.equals(groupId) & t.assetId.equals(key)))
          .write(ManualGroupItemsCompanion(position: Value(i)));
    }
  }

  /// [keys] with the best item ([pickBest]) first and the others in their
  /// order. Items that are not indexed or are in the trash cannot be
  /// ranked and keep their place: a trashed item never becomes the best.
  Future<List<int>> _bestFirst(List<int> keys) async {
    final trashed = _db.selectOnly(_db.trashEntries)
      ..addColumns([_db.trashEntries.assetId]);
    final rows = await (_db.select(
      _db.assets,
    )..where((t) => t.id.among(keys) & t.id.isNotInQuery(trashed))).get();
    if (rows.isEmpty) return keys;
    final best = pickBest([for (final row in rows) row.toMediaItem()]);
    final bestKey = int.parse(best.id);
    return [bestKey, ...keys.where((key) => key != bestKey)];
  }

  /// Whether a pair of [items] marked "Not duplicates" is together in the
  /// group made of them, and was not together in any of the [before] sets
  /// (a group each item came from): one query on `ignored_pairs`.
  Future<bool> _ignoredTogether(
    Iterable<int> items,
    List<Set<int>> before,
  ) async {
    final all = items.toSet();
    if (all.length < 2) return false;
    final pairs = _db.ignoredPairs;
    final rows = await (_db.select(
      pairs,
    )..where((t) => t.assetA.among(all) & t.assetB.among(all))).get();
    return rows.any(
      (pair) => !before.any(
        (set) => set.contains(pair.assetA) && set.contains(pair.assetB),
      ),
    );
  }

  /// The distinct item ids of [ids], in order, as database keys.
  static List<int> _keys(Iterable<String> ids) => [
    ...{for (final id in ids) ?int.tryParse(id)},
  ];
}

/// What [ManualGroupRepository.add] did.
final class ManualAdd {
  /// Wraps the result.
  const ManualAdd({required this.added, required this.ignoredPair});

  /// The items that were not in the group yet (their database keys).
  final List<int> added;

  /// Whether a pair marked "Not duplicates" is now together in the group
  /// for the first time.
  final bool ignoredPair;
}

/// What [ManualGroupRepository.split] did.
final class ManualSplit {
  /// Wraps the result.
  const ManualSplit({required this.groupId, required this.undo});

  /// The new group.
  final int groupId;

  /// Gives to [ManualGroupRepository.restore] to put both groups back.
  final ManualBackup undo;
}

/// What [ManualGroupRepository.merge] did.
final class ManualChange {
  /// Wraps the result.
  const ManualChange({
    required this.groupId,
    required this.ignoredPair,
    required this.undo,
  });

  /// The group that holds the result.
  final int groupId;

  /// Whether a pair marked "Not duplicates" is now together in the group
  /// for the first time.
  final bool ignoredPair;

  /// Gives to [ManualGroupRepository.restore] to undo the change.
  final ManualBackup undo;
}

/// Groups as they were, to bring back with [ManualGroupRepository.restore]
/// (Undo): same ids, items and order.
final class ManualBackup {
  const ManualBackup._(this.groups, this.items, {this.drop});

  /// The rows of the groups.
  final List<ManualGroupRow> groups;

  /// The rows of their items.
  final List<ManualGroupItemRow> items;

  /// A group to delete on restore: the one the change created.
  final int? drop;
}
