import 'dart:async';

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

/// Groups [items] by hand into a new manual group and opens it in the
/// duplicates screen, to compare them and trash the extra ones. Says so
/// when fewer than two items are given.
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
  final id = await ref.read(manualGroupRepositoryProvider).create([
    for (final item in items) item.id,
  ]);
  if (id == null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.compareNeedTwo)));
    return;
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
      final id = await repository.create(ids);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              id == null ? l10n.compareNeedTwo : l10n.manualGroupCreated,
            ),
            action: id == null ? null : _openAction(l10n, router),
          ),
        );
    case _ExistingGroup(:final group):
      final added = await repository.add(group.manualId, ids);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text(l10n.manualGroupAdded(added)),
            action: _openAction(l10n, router),
          ),
        );
  }
}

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
/// of their items, an item in several counted once. The manual groups among
/// them are replaced by the result (the first of them keeps its place);
/// automatic groups are rebuilt by each analysis, so they stay as found,
/// and are left out of the lists while a manual group holds all their
/// items. Returns whether a group was made.
Future<bool> mergeGroups(
  BuildContext context,
  WidgetRef ref,
  List<DuplicateGroup> groups,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final id = await ref
      .read(manualGroupRepositoryProvider)
      .merge(
        [
          for (final group in groups)
            if (group.isManual) group.manualId,
        ],
        [
          for (final group in groups)
            for (final item in group.items) item.id,
        ],
      );
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(id == null ? l10n.compareNeedTwo : l10n.duplicatesMerged),
      ),
    );
  return id != null;
}

/// Deletes the manual [group]: its items stay where they are.
Future<void> ungroup(
  BuildContext context,
  WidgetRef ref,
  DuplicateGroup group,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = AppLocalizations.of(context).duplicatesUngrouped;
  await ref.read(manualGroupRepositoryProvider).delete(group.manualId);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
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
