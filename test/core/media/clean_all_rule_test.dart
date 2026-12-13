import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

/// What "Clean all groups" and the tile's count trash when groups overlap.
void main() {
  DuplicateGroup group(int id, DuplicateKind kind, List<int> ids) =>
      DuplicateGroup(
        id: id,
        kind: kind,
        items: [for (final i in ids) testItem(i)],
      );

  /// The default picks: every item but the first.
  Set<String> extras(DuplicateGroup g) => {for (final i in g.extras) i.id};

  List<String> trashed(List<DuplicateGroup> groups) => [
    for (final item in itemsToTrash(groups, extras)) item.id,
  ];

  test('an item that is Best in a group is not trashed for another', () {
    // 1 is the best of the similar group {1, 2}; 2 the best of manual {2, 1}.
    final groups = [
      group(1, DuplicateKind.similar, [1, 2]),
      group(-1, DuplicateKind.manual, [2, 1]),
    ];
    expect(trashed(groups), isEmpty);
  });

  test('an extra of a group and the best of another is kept', () {
    final groups = [
      group(1, DuplicateKind.exact, [1, 2]),
      group(-1, DuplicateKind.manual, [2, 3]),
    ];
    expect(trashed(groups), ['3']);
  });

  test('two manual groups of the same items do not trash them all', () {
    final groups = [
      group(-1, DuplicateKind.manual, [3, 5]),
      group(-2, DuplicateKind.manual, [5, 3]),
    ];
    expect(trashed(groups), isEmpty);
  });

  test('an item that is an extra everywhere is trashed once', () {
    final groups = [
      group(1, DuplicateKind.exact, [1, 3]),
      group(-1, DuplicateKind.manual, [2, 3]),
    ];
    expect(trashed(groups), ['3']);
  });

  test('an automatic group covered by a manual group is left out', () {
    final exact = group(1, DuplicateKind.exact, [1, 2]);
    final manual = group(-1, DuplicateKind.manual, [3, 2, 1]);
    final other = group(2, DuplicateKind.burst, [4, 5]);
    expect(withoutCoveredGroups([exact, manual, other]), [manual, other]);
    expect(withoutCoveredGroups([exact, other]), [exact, other]);
  });
}
