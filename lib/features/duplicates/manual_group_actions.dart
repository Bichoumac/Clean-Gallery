import 'dart:async';

import 'package:clean_gallery/core/database/manual_group_repository.dart';
import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/features/duplicates/duplicates_screen.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Groups [items] by hand into a new manual group (its best item first)
/// and opens it in the duplicates screen, to compare them and trash the
/// extra ones. A group that already holds exactly these items is opened
/// instead, and the snackbar says so. Says so too when fewer than two items
/// are given.
///
/// Only a list changes: no file is moved, copied or deleted.
Future<void> compareItems(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final repository = ref.read(manualGroupRepositoryProvider);
  final ids = [for (final item in items) item.id];
  final existing = await repository.findExact(ids);
  final created = existing == null ? await repository.createChecked(ids) : null;
  if (existing == null && created == null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.compareNeedTwo)));
    return;
  }
  if (existing != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.compareAlreadyGrouped)));
  } else if (created!.ignoredPair) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(_createdIgnoredSnack(l10n, repository, created));
  }
  unawaited(
    router.push(
      DuplicatesScreen.location(DuplicateKind.manual),
      extra: MediaSelection.all,
    ),
  );
}

/// Asks which manual group to add [items] to, an existing one or a new
/// one, adds them and says so.
Future<void> addToManualGroup(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
) async {
  if (items.isEmpty) return;
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final repository = ref.read(manualGroupRepositoryProvider);
  final groups = [
    for (final group in await ref.read(
      duplicateGroupsProvider(MediaSelection.all).future,
    ))
      if (group.isManual) group,
  ];
  if (!context.mounted) return;
  final choice = await showModalBottomSheet<_GroupChoice>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _AddToGroupSheet(count: items.length, groups: groups),
  );
  if (choice == null) return;
  final ids = [for (final item in items) item.id];
  switch (choice) {
    case _NewGroup():
      final created = await repository.createChecked(ids);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          created == null
              ? SnackBar(content: Text(l10n.compareNeedTwo))
              : created.ignoredPair
              ? _createdIgnoredSnack(l10n, repository, created)
              : SnackBar(
                  persist: false,
                  content: Text(l10n.manualGroupCreated),
                  action: _openAction(l10n, router),
                ),
        );
    case _ExistingGroup(:final group):
      final result = await repository.add(group.manualId, ids);
      final added = result?.added.length;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              added == null
                  ? l10n.manualGroupGone
                  : result!.ignoredPair
                  ? l10n.manualGroupAddedIgnored(added)
                  : l10n.manualGroupAdded(added),
            ),
            action: result == null || added == 0
                ? null
                : SnackBarAction(
                    label: l10n.actionUndo,
                    onPressed: () => unawaited(
                      repository.removeItems(group.manualId, result.added),
                    ),
                  ),
          ),
        );
  }
}

/// "Group created", warning that photos marked "Not duplicates" are in it,
/// with Undo.
SnackBar _createdIgnoredSnack(
  AppLocalizations l10n,
  ManualGroupRepository repository,
  ManualChange created,
) => SnackBar(
  persist: false,
  content: Text(l10n.manualGroupCreatedIgnored),
  action: SnackBarAction(
    label: l10n.actionUndo,
    onPressed: () => unawaited(repository.restore(created.undo)),
  ),
);

SnackBarAction _openAction(AppLocalizations l10n, GoRouter router) =>
    SnackBarAction(
      label: l10n.actionOpen,
      onPressed: () => unawaited(
        router.push(
          DuplicatesScreen.location(DuplicateKind.manual),
          extra: MediaSelection.all,
        ),
      ),
    );

/// Merges [groups], of any kind, into one manual group holding the union
/// of their items, an item in several counted once; its best item is chosen
/// as for a new group. The manual groups among them are replaced by the
/// result (the first of them keeps its place); automatic groups are rebuilt
/// by each analysis, so they stay, and are left out of the duplicates screen
/// and tile while a manual group holds all their items. The snackbar offers
/// Undo, and warns when photos marked "Not duplicates" are now together.
/// Returns whether a group was made.
Future<bool> mergeGroups(
  BuildContext context,
  WidgetRef ref,
  List<DuplicateGroup> groups,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final repository = ref.read(manualGroupRepositoryProvider);
  final change = await repository.merge(
    [
      for (final group in groups)
        if (group.isManual) group.manualId,
    ],
    [
      for (final group in groups) [for (final item in group.items) item.id],
    ],
  );
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text(
          change == null
              ? l10n.compareNeedTwo
              : change.ignoredPair
              ? l10n.duplicatesMergedIgnored
              : l10n.duplicatesMerged,
        ),
        action: change == null
            ? null
            : SnackBarAction(
                label: l10n.actionUndo,
                onPressed: () => unawaited(repository.restore(change.undo)),
              ),
      ),
    );
  return change != null;
}

/// Deletes the manual [group]: its items stay where they are. The snackbar
/// offers Undo, which brings the group back with its id and order (and so
/// its picks); once it is gone, only the group is lost.
Future<void> ungroup(
  BuildContext context,
  WidgetRef ref,
  DuplicateGroup group,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final repository = ref.read(manualGroupRepositoryProvider);
  final backup = await repository.delete(group.manualId);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text(l10n.duplicatesUngrouped),
        action: backup == null
            ? null
            : SnackBarAction(
                label: l10n.actionUndo,
                onPressed: () => unawaited(repository.restore(backup)),
              ),
      ),
    );
}

/// Takes [item] out of the manual [group]: the photo is not trashed and its
/// file is not touched, and it stays in its other groups. The snackbar
/// offers Undo, which puts it back at its place and restores the best.
Future<void> removeFromGroup(
  BuildContext context,
  WidgetRef ref,
  DuplicateGroup group,
  MediaItem item,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final repository = ref.read(manualGroupRepositoryProvider);
  final backup = await repository.removeItem(
    group.manualId,
    int.parse(item.id),
  );
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text(
          backup == null
              ? l10n.manualGroupGone
              : l10n.duplicatesRemovedFromGroup,
        ),
        action: backup == null
            ? null
            : SnackBarAction(
                label: l10n.actionUndo,
                onPressed: () => unawaited(repository.restore(backup)),
              ),
      ),
    );
}

/// Moves the photos with [ids] out of the manual [group] into a new group
/// (its best chosen by `pickBest`). The snackbar offers Undo, which puts both
/// groups back as they were. Returns whether a group was made.
Future<bool> splitGroup(
  BuildContext context,
  WidgetRef ref,
  DuplicateGroup group,
  List<String> ids,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final repository = ref.read(manualGroupRepositoryProvider);
  final result = await repository.split(group.manualId, [
    for (final id in ids) ?int.tryParse(id),
  ]);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text(
          result == null ? l10n.manualGroupGone : l10n.duplicatesSplitDone,
        ),
        action: result == null
            ? null
            : SnackBarAction(
                label: l10n.actionUndo,
                onPressed: () => unawaited(repository.restore(result.undo)),
              ),
      ),
    );
  return result != null;
}

/// Groups [items] in one tap: a group built by hand that lies entirely among
/// them takes the others in (several become one), else a new group is made.
/// The snackbar offers *Undo*. Nothing changes when one
/// group holds them all already.
Future<void> groupItems(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final repository = ref.read(manualGroupRepositoryProvider);
  final ids = {for (final item in items) item.id};
  final groups = await ref.read(
    duplicateGroupsProvider(MediaSelection.all).future,
  );
  bool among(DuplicateGroup group) =>
      group.items.every((item) => ids.contains(item.id));
  final SnackBar snack;
  if (ids.length < 2) {
    snack = SnackBar(content: Text(l10n.compareNeedTwo));
  } else if (groups.any(
    (g) => g.items.map((i) => i.id).toSet().containsAll(ids),
  )) {
    snack = SnackBar(content: Text(l10n.compareAlreadyGrouped));
  } else {
    final change = await repository.merge(
      [
        for (final group in groups)
          if (group.isManual && among(group)) group.manualId,
      ],
      [ids],
    );
    snack = change == null
        ? SnackBar(content: Text(l10n.compareNeedTwo))
        : SnackBar(
            persist: false,
            content: Text(l10n.groupedSnack(ids.length)),
            action: SnackBarAction(
              label: l10n.actionUndo,
              onPressed: () => unawaited(repository.restore(change.undo)),
            ),
          );
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(snack);
}

/// Takes [items] out of every group, built by hand or found by the app, for
/// good: no later analysis groups them with those photos again. The files
/// are untouched. The snackbar offers *Undo*; [onUndone] then runs.
Future<void> ungroupItems(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items, {
  VoidCallback? onUndone,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final repository = ref.read(manualGroupRepositoryProvider);
  final scan = ref.read(duplicateScanProvider.notifier);
  final ids = [for (final item in items) item.id];
  final manual = await repository.removeEverywhere(ids);
  final automatic = await scan.separate(ids);
  if (manual == null && automatic == null) return;
  Future<void> undo() async {
    if (manual != null) await repository.restore(manual);
    if (automatic != null) await scan.undoSeparate(automatic);
    onUndone?.call();
  }

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text(l10n.ungroupedSnack(ids.length)),
        action: SnackBarAction(
          label: l10n.actionUndo,
          onPressed: () => unawaited(undo()),
        ),
      ),
    );
}

/// *Group* and *Ungroup* for the items picked in a grid, one tap each, as
/// labelled buttons above the selection bar: *Group* from two items that are
/// not in one group yet, *Ungroup* when one of them is in a group.
class SelectionGroupButtons extends ConsumerWidget {
  /// Creates the buttons for [items]; [onDone] ends the selection.
  const SelectionGroupButtons({
    required this.items,
    required this.onDone,
    super.key,
  });

  /// The items picked.
  final List<MediaItem> items;

  /// Called once an action started.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final groups =
        ref.watch(duplicateGroupsProvider(MediaSelection.all)).value ??
        const <DuplicateGroup>[];
    final ids = {for (final item in items) item.id};
    final grouped = groups.any(
      (group) => group.items.any((item) => ids.contains(item.id)),
    );
    final oneGroup = groups.any(
      (group) => group.items.map((item) => item.id).toSet().containsAll(ids),
    );
    Widget button(IconData icon, String label, VoidCallback action) =>
        FilledButton.icon(
          style: FilledButton.styleFrom(elevation: 3),
          onPressed: () {
            action();
            onDone();
          },
          icon: Icon(icon),
          label: Text(label),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        if (ids.length > 1 && !oneGroup)
          button(
            Icons.filter_none_rounded,
            l10n.actionGroup,
            () => unawaited(groupItems(context, ref, items)),
          ),
        if (grouped)
          button(
            Icons.link_off_rounded,
            l10n.duplicatesUngroup,
            () => unawaited(ungroupItems(context, ref, items)),
          ),
      ],
    );
  }
}

/// What the user picked in the [_AddToGroupSheet].
sealed class _GroupChoice {
  const _GroupChoice();
}

final class _NewGroup extends _GroupChoice {
  const _NewGroup();
}

final class _ExistingGroup extends _GroupChoice {
  const _ExistingGroup(this.group);

  final DuplicateGroup group;
}

/// *New group*, then the manual groups, each with its best item and its
/// number of items.
class _AddToGroupSheet extends StatelessWidget {
  const _AddToGroupSheet({required this.count, required this.groups});

  final int count;
  final List<DuplicateGroup> groups;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget square(Color color, Widget child) => ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: 48,
        child: ColoredBox(
          color: color,
          child: Center(child: child),
        ),
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                l10n.addToGroupTitle(count),
                style: theme.textTheme.titleLarge,
              ),
            ),
            ListTile(
              leading: square(
                theme.colorScheme.primaryContainer,
                Icon(
                  Icons.add_rounded,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              title: Text(l10n.manualGroupNew),
              onTap: () => Navigator.pop(context, const _NewGroup()),
            ),
            for (final group in groups)
              ListTile(
                leading: square(
                  theme.colorScheme.surfaceContainerHigh,
                  MediaThumbnail(item: group.best, pixelSize: 144, hero: false),
                ),
                title: Text(l10n.manualGroupItems(group.items.length)),
                onTap: () => Navigator.pop(context, _ExistingGroup(group)),
              ),
          ],
        ),
      ),
    );
  }
}
