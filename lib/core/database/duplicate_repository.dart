import 'package:clean_gallery/analysis/analysis_version.dart';
import 'package:clean_gallery/analysis/best_picker.dart';
import 'package:clean_gallery/analysis/photo_analysis.dart';
import 'package:clean_gallery/analysis/similarity.dart';
import 'package:clean_gallery/core/database/among.dart';
import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/media_index_repository.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:drift/drift.dart';

/// Content hash stored for an item that could not be read, so it is not
/// tried again until its file changes. Never grouped.
const unreadableHash = '';

/// Writes of the duplicate detection: content and perceptual hashes in
/// `assets`, the groups in `duplicate_groups` and `duplicate_members`, and
/// the pairs the user marked "Not duplicates" in `ignored_pairs`.
///
/// Reads for screens are in `MediaIndexRepository.duplicateGroups`. See
/// `docs/analysis-engine.md#exact-duplicates` and
/// `docs/analysis-engine.md#similar-photos`.
final class DuplicateRepository {
  /// Creates the repository on [_db].
  const DuplicateRepository(this._db);

  final AppDatabase _db;

  /// Condition on `assets` (aliased `a`) selecting photos whose perceptual
  /// hashes were not computed by the current [analysisVersion].
  static const _perceptualCandidate =
      "a.kind = 'photo' AND a.analysis_version < $analysisVersion "
      'AND a.id NOT IN (SELECT asset_id FROM trash_entries)';

  /// SQL condition on the capture date of `assets` aliased [alias] for
  /// [period] (always true without one), and its variables.
  static (String, List<Variable>) _inPeriod(
    DateFilter? period, {
    String alias = 'a',
  }) {
    final date = 'COALESCE($alias.capture_at, $alias.taken_at)';
    final start = period?.start;
    final end = period?.end;
    return (
      [
        if (start != null) '$date >= ?',
        if (end != null) '$date < ?',
        if (start == null && end == null) '1',
      ].join(' AND '),
      [
        if (start != null) Variable.withDateTime(start),
        if (end != null) Variable.withDateTime(end),
      ],
    );
  }

  /// Condition selecting items to hash within [period]: their size is
  /// shared by another item of the period.
  static (String, List<Variable>) _candidateIn(DateFilter? period) {
    final (inA, varsA) = _inPeriod(period);
    final (inB, varsB) = _inPeriod(period, alias: 'b');
    return (
      'a.content_hash IS NULL AND a.size_bytes > 0 AND $inA '
          'AND a.id NOT IN (SELECT asset_id FROM trash_entries) '
          'AND a.size_bytes IN (SELECT b.size_bytes FROM assets b '
          'WHERE b.size_bytes > 0 AND $inB '
          'GROUP BY b.size_bytes HAVING COUNT(*) > 1)',
      [...varsA, ...varsB],
    );
  }

  /// Up to [limit] items to hash, smallest files first so progress shows
  /// early. Only items of [period] that share their size with another item
  /// of it; trashed items are skipped.
  Future<List<MediaItem>> hashCandidates({
    required int limit,
    DateFilter? period,
  }) async {
    final (candidate, variables) = _candidateIn(period);
    final rows = await _db
        .customSelect(
          'SELECT a.* FROM assets a WHERE $candidate '
          'ORDER BY a.size_bytes, a.id LIMIT ?',
          variables: [...variables, Variable.withInt(limit)],
          readsFrom: {_db.assets, _db.trashEntries},
        )
        .get();
    return [for (final row in rows) _db.assets.map(row.data).toMediaItem()];
  }

  /// Number of items of [period] still to hash.
  Future<int> pendingHashCount({DateFilter? period}) async {
    final (candidate, variables) = _candidateIn(period);
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS n FROM assets a WHERE $candidate',
          variables: variables,
          readsFrom: {_db.assets, _db.trashEntries},
        )
        .getSingle();
    return row.read<int>('n');
  }

  /// Stores the content [hashes] of [items], by id. Items missing from
  /// [hashes] could not be read and get [unreadableHash].
  Future<void> saveHashes(List<MediaItem> items, Map<String, String> hashes) =>
      _db.batch((batch) {
        for (final item in items) {
          batch.update(
            _db.assets,
            AssetsCompanion(
              contentHash: Value(hashes[item.id] ?? unreadableHash),
            ),
            where: (t) => t.id.equals(int.parse(item.id)),
          );
        }
      });

  /// Up to [limit] photos whose perceptual hashes are to compute: those of
  /// [period] first, since only they are grouped, then the others, whose
  /// sharpness the blurry photo list still needs; newest first within each.
  /// Trashed items are skipped.
  Future<List<MediaItem>> perceptualCandidates({
    required int limit,
    DateFilter? period,
  }) async {
    final (inPeriod, variables) = _inPeriod(period);
    final rows = await _db
        .customSelect(
          'SELECT a.* FROM assets a WHERE $_perceptualCandidate '
          'ORDER BY ($inPeriod) DESC, '
          'COALESCE(a.capture_at, a.taken_at) DESC, a.id DESC '
          'LIMIT ?',
          variables: [...variables, Variable.withInt(limit)],
          readsFrom: {_db.assets, _db.trashEntries},
        )
        .get();
    return [for (final row in rows) _db.assets.map(row.data).toMediaItem()];
  }

  /// Number of photos whose perceptual hashes are to compute.
  Future<int> pendingPerceptualCount() async {
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS n FROM assets a WHERE $_perceptualCandidate',
          readsFrom: {_db.assets, _db.trashEntries},
        )
        .getSingle();
    return row.read<int>('n');
  }

  /// Stores the perceptual hashes and quality of [photos] from [results],
  /// by id, and marks them analysed by the current [analysisVersion].
  /// Photos missing from [results] had no readable thumbnail: they keep no
  /// hash and no quality, so they are neither compared nor offered as
  /// blurry, until their file changes.
  Future<void> savePhotoAnalysis(
    List<MediaItem> photos,
    Map<String, PhotoAnalysis> results,
  ) => _db.batch((batch) {
    for (final photo in photos) {
      final result = results[photo.id];
      batch.update(
        _db.assets,
        AssetsCompanion(
          dHash: Value(result?.hashes.dHash),
          pHash: Value(result?.hashes.pHash),
          blurScore: Value(result?.quality.sharpness),
          brightness: Value(result?.quality.brightness),
          contrast: Value(result?.quality.contrast),
          analysisVersion: const Value(analysisVersion),
        ),
        where: (t) => t.id.equals(int.parse(photo.id)),
      );
    }
  });

  /// Every photo of [period] with perceptual hashes, trashed ones
  /// included, dated by its resolved capture date when known.
  Future<List<HashedPhoto>> hashedPhotos({DateFilter? period}) async {
    final a = _db.assets;
    final query = _db.selectOnly(a)
      ..addColumns([
        a.id,
        a.dHash,
        a.pHash,
        a.width,
        a.height,
        a.captureAt,
        a.takenAt,
        a.cameraModel,
        a.latitude,
        a.longitude,
      ])
      ..where(a.kind.equalsValue(MediaKind.photo) & a.pHash.isNotNull());
    final date = coalesce([a.captureAt, a.takenAt]);
    if (period?.start case final start?) {
      query.where(date.isBiggerOrEqualValue(start));
    }
    if (period?.end case final end?) query.where(date.isSmallerThanValue(end));
    return [
      for (final row in await query.get())
        HashedPhoto(
          id: row.read(a.id)!,
          hashes: (dHash: row.read(a.dHash) ?? 0, pHash: row.read(a.pHash)!),
          width: row.read(a.width)!,
          height: row.read(a.height)!,
          takenAt: row.read(a.captureAt) ?? row.read(a.takenAt)!,
          cameraModel: row.read(a.cameraModel),
          latitude: row.read(a.latitude),
          longitude: row.read(a.longitude),
        ),
    ];
  }

  /// Pairs the user marked "Not duplicates", as `(a, b)` with `a < b`.
  Future<Set<(int, int)>> ignoredPairs() async => {
    for (final row in await _db.select(_db.ignoredPairs).get())
      (row.assetA, row.assetB),
  };

  /// Marks every pair of the items with [ids] "Not duplicates": they are
  /// never grouped as similar photos again.
  Future<void> ignorePairs(List<String> ids) {
    final keys = [for (final id in ids) int.parse(id)]..sort();
    return _db.batch((batch) {
      for (var i = 0; i < keys.length; i++) {
        for (var j = i + 1; j < keys.length; j++) {
          if (keys[i] == keys[j]) continue;
          batch.insert(
            _db.ignoredPairs,
            IgnoredPairsCompanion.insert(assetA: keys[i], assetB: keys[j]),
            mode: InsertMode.insertOrIgnore,
          );
        }
      }
    });
  }

  /// Takes the items with [ids] out of their automatic groups, or out of
  /// group [groupId] only, for good: each is marked apart from the other
  /// items of the group, so no later analysis puts them back together. The
  /// other items stay grouped, with their best chosen again; a group left
  /// with fewer than two items goes. No file changes.
  ///
  /// Returns what [restoreSeparated] needs to undo it, or `null` when no
  /// automatic group holds the items.
  Future<SeparatedGroups?> separate(Iterable<String> ids, {int? groupId}) =>
      _db.transaction(() async {
        final out = {for (final id in ids) ?int.tryParse(id)};
        final members = <int, List<DuplicateMemberRow>>{};
        for (final row
            in await (_db.select(_db.duplicateMembers)..where(
                  (t) => groupId == null
                      ? const Constant(true)
                      : t.groupId.equals(groupId),
                ))
                .get()) {
          (members[row.groupId] ??= []).add(row);
        }
        members.removeWhere(
          (_, rows) => !rows.any((row) => out.contains(row.assetId)),
        );
        if (members.isEmpty) return null;
        final groups = [
          for (final row in await _db.select(_db.duplicateGroups).get())
            if (members.containsKey(row.id)) row,
        ];

        // Whether each pair is certain, `true` winning over `false`.
        final pairs = <(int, int), bool>{};
        for (final group in groups) {
          final certain = group.kind != DuplicateKind.similar;
          final keys = [for (final row in members[group.id]!) row.assetId];
          for (final a in keys) {
            if (!out.contains(a)) continue;
            for (final b in keys) {
              if (a == b) continue;
              final pair = a < b ? (a, b) : (b, a);
              pairs[pair] = certain || (pairs[pair] ?? false);
            }
          }
        }
        final known = {
          for (final row in await _db.select(_db.ignoredPairs).get())
            (row.assetA, row.assetB): row,
        };
        await _db.batch((batch) {
          for (final MapEntry(key: pair, value: certain) in pairs.entries) {
            batch.insert(
              _db.ignoredPairs,
              IgnoredPairsCompanion.insert(
                assetA: pair.$1,
                assetB: pair.$2,
                certain: Value(certain || (known[pair]?.certain ?? false)),
              ),
              mode: InsertMode.insertOrReplace,
            );
          }
        });

        for (final group in groups) {
          final rows = members[group.id]!;
          final rest = [
            for (final row in rows)
              if (!out.contains(row.assetId)) row.assetId,
          ];
          await _deleteGroup(group.id);
          if (rest.length < 2) continue;
          final items = await _items(rest);
          if (items.length < 2) continue;
          await _insertGroup(
            group.kind,
            items,
            group.computedAt,
            scores: {for (final row in rows) row.assetId: row.score},
            id: group.id,
          );
        }
        return SeparatedGroups._(
          groups: groups,
          members: [for (final rows in members.values) ...rows],
          pairs: pairs.keys.toSet(),
          known: [for (final pair in pairs.keys) ?known[pair]],
        );
      });

  /// Undoes [separate]: the pairs can be grouped again, and the groups come
  /// back as they were. What an analysis made of their items meanwhile is
  /// replaced; the next one settles the rest.
  Future<void> restoreSeparated(SeparatedGroups undo) => _db.transaction(
    () async {
      await _db.batch((batch) {
        for (final (a, b) in undo.pairs) {
          batch.deleteWhere(
            _db.ignoredPairs,
            (t) => t.assetA.equals(a) & t.assetB.equals(b),
          );
        }
        batch.insertAll(
          _db.ignoredPairs,
          undo.known,
          mode: InsertMode.insertOrReplace,
        );
      });
      // Items deleted from the device meanwhile have no row any more.
      final present = {
        for (final item in await _items([
          for (final row in undo.members) row.assetId,
        ]))
          int.parse(item.id),
      };
      final kinds = {for (final group in undo.groups) group.id: group.kind};
      final current = {
        for (final row in await _db.select(_db.duplicateGroups).get())
          row.id: row.kind,
      };
      final wanted = {
        for (final row in undo.members) (kinds[row.groupId], row.assetId),
      };
      final replaced = {
        ...kinds.keys,
        for (final row in await _db.select(_db.duplicateMembers).get())
          if (wanted.contains((current[row.groupId], row.assetId))) row.groupId,
      };
      for (final id in replaced) {
        await _deleteGroup(id);
      }
      await _db.batch((batch) {
        batch
          ..insertAll(_db.duplicateGroups, undo.groups)
          ..insertAll(_db.duplicateMembers, [
            for (final row in undo.members)
              if (present.contains(row.assetId)) row,
          ]);
      });
    },
  );

  /// Deletes the group with [id] and its memberships.
  Future<void> _deleteGroup(int id) =>
      (_db.delete(_db.duplicateGroups)..where((g) => g.id.equals(id))).go();

  Future<List<MediaItem>> _items(List<int> keys) async => [
    for (final row in await (_db.select(
      _db.assets,
    )..where((t) => t.id.among(keys))).get())
      row.toMediaItem(),
  ];

  /// Group id of every item in an exact or burst group, by item id.
  Future<Map<int, int>> certainGroups() async {
    final members = _db.duplicateMembers;
    final groups = _db.duplicateGroups;
    final query = _db.select(members).join([
      innerJoin(groups, groups.id.equalsExp(members.groupId)),
    ])..where(groups.kind.equalsValue(DuplicateKind.similar).not());
    return {
      for (final row in await query.get())
        row.readTable(members).assetId: row.readTable(members).groupId,
    };
  }

  /// Replaces the similar photo groups with [groups] (ids and confidence of
  /// each member, see `findSimilarGroups`), the item to keep marked
  /// ([pickBest]).
  Future<void> replaceSimilarGroups(
    List<SimilarGroup> groups, {
    DateTime? now,
  }) => _db.transaction(() async {
    final computedAt = now ?? DateTime.now();
    await (_db.delete(
      _db.duplicateGroups,
    )..where((g) => g.kind.equalsValue(DuplicateKind.similar))).go();
    for (final group in groups) {
      final rows = await (_db.select(
        _db.assets,
      )..where((t) => t.id.among(group.keys))).get();
      final items = [for (final row in rows) row.toMediaItem()];
      if (items.length < 2) continue;
      await _insertGroup(
        DuplicateKind.similar,
        items,
        computedAt,
        scores: group,
      );
    }
  });

  /// Replaces the exact duplicate and burst groups with the current ones,
  /// the item to keep marked ([pickBest]):
  ///
  /// - `exact`: items with the same content hash;
  /// - `burst`: items with the same burst id, unless they are all already
  ///   in one exact group.
  ///
  /// Items the user ungrouped ([separate]) are never in the same group.
  ///
  /// Only items of [period] are grouped. Trashed items stay in their
  /// groups; screens leave them out, so undoing a trash brings the group
  /// back.
  Future<void> rebuildGroups({DateTime? now, DateFilter? period}) =>
      _db.transaction(() async {
        final computedAt = now ?? DateTime.now();
        await (_db.delete(_db.duplicateGroups)..where(
              (g) =>
                  g.kind.equalsValue(DuplicateKind.exact) |
                  g.kind.equalsValue(DuplicateKind.burst),
            ))
            .go();
        final apart = {
          for (final row in await (_db.select(
            _db.ignoredPairs,
          )..where((t) => t.certain.equals(true))).get())
            (row.assetA, row.assetB),
        };
        final exact = [
          for (final items in await _itemsSharing(
            'content_hash',
            excluded: "''",
            period: period,
          ))
            ...splitApart(items, apart),
        ];
        for (final items in exact) {
          await _insertGroup(DuplicateKind.exact, items, computedAt);
        }
        final exactSets = {for (final items in exact) _key(items)};
        final bursts = [
          for (final items in await _itemsSharing('burst_id', period: period))
            ...splitApart(items, apart),
        ];
        for (final items in bursts) {
          // A burst saved twice is already an exact group.
          if (exactSets.contains(_key(items))) {
            continue;
          }
          await _insertGroup(DuplicateKind.burst, items, computedAt);
        }
      });

  /// The ids of [items], in order, as one string.
  static String _key(List<MediaItem> items) =>
      [for (final item in items) item.id].join(',');

  /// Items of [period] grouped by the value of [column], for every value
  /// held by two items or more of it; `NULL` and [excluded] (an SQL
  /// literal) are skipped.
  Future<List<List<MediaItem>>> _itemsSharing(
    String column, {
    String? excluded,
    DateFilter? period,
  }) async {
    final skip = excluded == null ? '' : 'AND b.$column != $excluded ';
    final (inA, varsA) = _inPeriod(period);
    final (inB, varsB) = _inPeriod(period, alias: 'b');
    final rows = await _db
        .customSelect(
          'SELECT a.* FROM assets a WHERE $inA AND a.$column IN ( '
          'SELECT b.$column FROM assets b '
          'WHERE b.$column IS NOT NULL $skip AND $inB '
          'GROUP BY b.$column HAVING COUNT(*) > 1) '
          'ORDER BY a.$column, a.id',
          variables: [...varsA, ...varsB],
          readsFrom: {_db.assets},
        )
        .get();
    final groups = <String, List<MediaItem>>{};
    for (final row in rows) {
      final key = row.read<String>(column);
      (groups[key] ??= []).add(_db.assets.map(row.data).toMediaItem());
    }
    return groups.values.toList();
  }

  Future<void> _insertGroup(
    DuplicateKind kind,
    List<MediaItem> items,
    DateTime computedAt, {
    Map<int, double> scores = const {},
    int? id,
  }) async {
    final groupId = await _db
        .into(_db.duplicateGroups)
        .insert(
          DuplicateGroupsCompanion.insert(
            id: Value.absentIfNull(id),
            kind: kind,
            computedAt: computedAt,
          ),
        );
    final best = pickBest(items);
    await _db.batch((batch) {
      batch.insertAll(_db.duplicateMembers, [
        for (final item in items)
          DuplicateMembersCompanion.insert(
            groupId: groupId,
            assetId: int.parse(item.id),
            isSuggestedKeep: Value(item.id == best.id),
            score: Value(scores[int.parse(item.id)] ?? 1),
          ),
      ]);
    });
  }
}

/// [items] of one certain group, cut so that no pair of [apart] (ids, the
/// smaller first) is in the same part; parts of fewer than two items are
/// left out. Each item joins the first part it fits in. Public for tests.
List<List<MediaItem>> splitApart(List<MediaItem> items, Set<(int, int)> apart) {
  if (apart.isEmpty) return [items];
  bool separated(MediaItem a, MediaItem b) {
    final (x, y) = (int.parse(a.id), int.parse(b.id));
    return apart.contains(x < y ? (x, y) : (y, x));
  }

  final parts = <List<MediaItem>>[];
  for (final item in items) {
    final part = parts
        .where((part) => !part.any((other) => separated(item, other)))
        .firstOrNull;
    if (part == null) {
      parts.add([item]);
    } else {
      part.add(item);
    }
  }
  return [
    for (final part in parts)
      if (part.length > 1) part,
  ];
}

/// Groups as they were before [DuplicateRepository.separate], to bring back
/// with [DuplicateRepository.restoreSeparated] (Undo).
final class SeparatedGroups {
  const SeparatedGroups._({
    required this.groups,
    required this.members,
    required this.pairs,
    required this.known,
  });

  /// The rows of the groups.
  final List<DuplicateGroupRow> groups;

  /// The rows of their items.
  final List<DuplicateMemberRow> members;

  /// Every pair marked apart.
  final Set<(int, int)> pairs;

  /// Those of [pairs] that were marked already, as they were.
  final List<IgnoredPairRow> known;
}
