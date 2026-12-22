import 'dart:async';

import 'package:clean_gallery/analysis/image_quality.dart';
import 'package:clean_gallery/core/brand/best_pill.dart';
import 'package:clean_gallery/core/brand/empty_state.dart';
import 'package:clean_gallery/core/media/analysis_progress.dart';
import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/media/media_actions.dart';
import 'package:clean_gallery/core/media/media_formatting.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/router/app_router.dart';
import 'package:clean_gallery/core/settings/settings_controller.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/features/duplicates/duplicate_period.dart';
import 'package:clean_gallery/features/duplicates/duplicate_selection.dart';
import 'package:clean_gallery/features/duplicates/manual_group_actions.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Side of a member's thumbnail in a group, in logical pixels.
const _thumbSide = 136.0;

/// Duplicate groups of one folder or tab ([scope]), of three kinds:
/// identical copies, bursts and similar photos. Choice chips at the top
/// show all of them, in one section per kind, or a single kind. Each group
/// shows its items side by side, the one to keep marked "Best" and the
/// others picked for the trash. The user can change the picks, trash a
/// group, mark similar photos "Not duplicates", or clean every group shown
/// at once. Groups the user built by hand are a fourth kind; groups can be
/// merged. See `docs/features/duplicates.md`.
class DuplicatesScreen extends ConsumerStatefulWidget {
  /// Creates the screen for the items of [scope], showing only the groups
  /// of [kind] at first, or every group when it is `null`.
  const DuplicatesScreen({required this.scope, this.kind, super.key});

  /// Filter and folder the duplicates are looked for in.
  final MediaSelection scope;

  /// The kind of groups shown at first, or `null` for all of them.
  final DuplicateKind? kind;

  /// Route location of the screen showing only the groups of [kind], to
  /// push with the scope as `extra`.
  static String location(DuplicateKind kind) =>
      '${AppRoutes.duplicates}?kind=${kind.name}';

  @override
  ConsumerState<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends ConsumerState<DuplicatesScreen> {
  /// The kind of groups shown, or `null` for all of them.
  late DuplicateKind? _kind = widget.kind;

  /// Whether the groups with the most items come first, rather than the
  /// newest.
  bool _largestFirst = false;

  /// Whether the groups can be ticked to merge them.
  bool _merging = false;

  /// Ids of the groups ticked to merge.
  final Set<int> _marked = {};

  /// The manual group whose photos are being ticked to split them out, and
  /// the ticked ids.
  int? _splitId;
  final Set<String> _splitMarked = {};

  MediaSelection get scope => widget.scope;

  /// Leaves the merge or split mode, nothing changed.
  void _leaveMode() => setState(() {
    _merging = false;
    _marked.clear();
    _splitId = null;
    _splitMarked.clear();
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final groups = ref.watch(duplicateGroupsProvider(scope));
    final scan = ref.watch(duplicateScanProvider);
    final scanning = scan.running;
    final changes = ref.watch(duplicateSelectionProvider(scope));
    final all = withoutCoveredGroups(groups.value ?? const <DuplicateGroup>[]);
    // A group merged or ungrouped meanwhile cannot stay ticked.
    _marked.retainAll({for (final group in all) group.id});
    if (_splitId != null) {
      final splitGroup = all.where((g) => g.id == _splitId).firstOrNull;
      if (splitGroup == null) {
        _splitId = null;
        _splitMarked.clear();
      } else {
        // Only photos still in the group stay ticked.
        _splitMarked.retainAll({for (final item in splitGroup.items) item.id});
      }
    }
    final counts = {
      for (final kind in DuplicateKind.values)
        kind: all.where((g) => g.kind == kind).length,
    };
    final shown = [
      for (final group in all)
        if (_kind == null || group.kind == _kind) group,
    ];
    if (_largestFirst) {
      // Groups of one size stay newest first.
      final order = {for (final (i, g) in shown.indexed) g.id: i};
      shown.sort((a, b) {
        final bySize = b.items.length.compareTo(a.items.length);
        return bySize != 0 ? bySize : order[a.id]!.compareTo(order[b.id]!);
      });
    }
    // An item in several groups is shown in each, but only the first one
    // (in the order of the sections) can fly to the viewer: Hero tags must
    // be unique on a page.
    final heroGroup = <String, int>{};
    for (final kind in DuplicateKind.values) {
      for (final group in shown) {
        if (group.kind != kind) continue;
        for (final item in group.items) {
          heroGroup.putIfAbsent(item.id, () => group.id);
        }
      }
    }
    // An item in several groups is trashed only if it is picked in each.
    final picked = itemsToTrash(shown, (group) => pickedIn(changes, group));
    final kinds = counts.values.where((n) => n > 0).length;
    // Chips only help when there is more than one kind to choose from, or
    // to go back to all of them.
    final filters = kinds > 1 || (_kind != null && kinds > 0);
    final period = ref.watch(
      appSettingsControllerProvider.select((s) => s.duplicatePeriod),
    );

    // Nothing left to merge (a trash, a sync): the mode would be stuck.
    if (all.length < 2) {
      _merging = false;
      _marked.clear();
    }
    return PopScope(
      canPop: !_merging && _splitId == null,
      // Back leaves the merge or split mode first.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leaveMode();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _merging || _splitId != null
              ? IconButton(
                  tooltip: l10n.selectionClose,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _leaveMode,
                )
              : null,
          title: Text(l10n.duplicatesTitle),
          actions: [
            if (!_merging && _splitId == null && all.length > 1)
              IconButton(
                tooltip: l10n.duplicatesMergeGroups,
                icon: const Icon(Icons.merge_rounded),
                onPressed: () => setState(() => _merging = true),
              ),
            PopupMenuButton<bool>(
              tooltip: l10n.sortTitle,
              icon: const Icon(Icons.sort_rounded),
              initialValue: _largestFirst,
              onSelected: (value) => setState(() => _largestFirst = value),
              itemBuilder: (context) => [
                CheckedPopupMenuItem(
                  value: false,
                  checked: !_largestFirst,
                  child: Text(l10n.sortNewest),
                ),
                CheckedPopupMenuItem(
                  value: true,
                  checked: _largestFirst,
                  child: Text(l10n.sortMostDuplicates),
                ),
              ],
            ),
          ],
          bottom: scanning
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(
                    value: analysisFraction(scan),
                    minHeight: 2,
                  ),
                )
              : null,
        ),
        body: Column(
          children: [
            // Says why photos of other dates are missing (issue #19).
            if (period != null && _kind != DuplicateKind.manual)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: InputChip(
                    avatar: const Icon(Icons.date_range_rounded, size: 18),
                    label: Text(
                      l10n.duplicatesPeriodChip(formatPeriod(context, period)),
                    ),
                    deleteButtonTooltipMessage: l10n.periodReset,
                    onDeleted: () => unawaited(
                      ref
                          .read(appSettingsControllerProvider.notifier)
                          .setDuplicatePeriod(null),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: switch (groups) {
                AsyncData() when all.isEmpty => _Empty(scanning: scanning),
                AsyncData() => ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    if (filters) ...[
                      _KindChips(
                        selected: _kind,
                        counts: counts,
                        onSelected: (kind) => setState(() => _kind = kind),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (shown.isEmpty)
                      _Empty(scanning: scanning)
                    else
                      for (final kind in DuplicateKind.values)
                        if (shown.where((g) => g.kind == kind).toList()
                            case final section when section.isNotEmpty) ...[
                          // A single kind is named by its chip.
                          if (_kind == null)
                            _SectionTitle(_kindTitle(l10n, kind)),
                          for (final group in section)
                            _GroupCard(
                              key: ValueKey(group.id),
                              scope: scope,
                              group: group,
                              heroGroup: heroGroup,
                              merging: _merging,
                              locked: _merging || _splitId != null,
                              splitting: _splitId == group.id,
                              splitMarked: _splitMarked,
                              onSplitMark: (id) => setState(
                                () =>
                                    _splitMarked.add(id) ||
                                    _splitMarked.remove(id),
                              ),
                              onStartSplit: () => setState(() {
                                _splitId = group.id;
                                _splitMarked.clear();
                              }),
                              marked: _marked.contains(group.id),
                              onMark: (on) => setState(
                                () => on
                                    ? _marked.add(group.id)
                                    : _marked.remove(group.id),
                              ),
                            ),
                        ],
                  ],
                ),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
          ],
        ),
        bottomNavigationBar: _splitId != null
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: FilledButton.icon(
                    onPressed:
                        _splitMarked.length < 2 ||
                            _splitMarked.length >=
                                (all
                                    .firstWhere((g) => g.id == _splitId)
                                    .items
                                    .length)
                        ? null
                        : () => unawaited(
                            _split(all.firstWhere((g) => g.id == _splitId)),
                          ),
                    icon: const Icon(Icons.call_split_rounded),
                    label: Text(
                      l10n.duplicatesSplitButton(_splitMarked.length),
                    ),
                  ),
                ),
              )
            : _merging
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: FilledButton.icon(
                    onPressed: _marked.length < 2
                        ? null
                        : () => unawaited(
                            _merge([
                              for (final group in all)
                                if (_marked.contains(group.id)) group,
                            ]),
                          ),
                    icon: const Icon(Icons.merge_rounded),
                    label: Text(l10n.duplicatesMergeButton(_marked.length)),
                  ),
                ),
              )
            : picked.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: FilledButton.icon(
                    onPressed: () => _cleanAll(context, ref, picked),
                    icon: const Icon(Icons.cleaning_services_rounded),
                    label: Text(l10n.duplicatesCleanAll),
                  ),
                ),
              ),
      ),
    );
  }

  /// Merges the ticked [groups] into one manual group, then leaves the
  /// merge mode. Saved picks of the kept group count only while its best is
  /// unchanged (see [DuplicateSelection]).
  Future<void> _merge(List<DuplicateGroup> groups) async {
    final merged = await mergeGroups(context, ref, groups);
    if (merged && mounted) {
      setState(() {
        _merging = false;
        _marked.clear();
      });
    }
  }

  /// Moves the ticked photos of the manual [group] into a new group, then
  /// leaves the split mode.
  Future<void> _split(DuplicateGroup group) async {
    final done = await splitGroup(context, ref, group, _splitMarked.toList());
    if (done && mounted) {
      setState(() {
        _splitId = null;
        _splitMarked.clear();
      });
    }
  }

  /// Confirms with a summary, then moves every picked item shown to the
  /// trash.
  Future<void> _cleanAll(
    BuildContext context,
    WidgetRef ref,
    List<MediaItem> picked,
  ) async {
    final l10n = AppLocalizations.of(context);
    final bytes = picked.fold<int>(0, (sum, item) => sum + item.sizeBytes);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          l10n.duplicatesCleanTitle(picked.length, formatBytes(context, bytes)),
        ),
        content: Text(l10n.duplicatesCleanBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.duplicatesMove),
          ),
        ],
      ),
    );
    if ((confirmed ?? false) && context.mounted) {
      await trashWithUndo(context, ref, picked);
    }
  }
}

/// Title of a section of groups.
/// Name of the section and chip of [kind] groups.
String _kindTitle(AppLocalizations l10n, DuplicateKind kind) => switch (kind) {
  DuplicateKind.exact => l10n.duplicatesKindExact,
  DuplicateKind.burst => l10n.duplicatesBursts,
  DuplicateKind.similar => l10n.duplicatesSimilar,
  DuplicateKind.manual => l10n.duplicatesKindManual,
};

/// "All" and one choice chip per kind of group that has any, with its
/// number of groups. Wraps onto several lines with large text.
class _KindChips extends StatelessWidget {
  const _KindChips({
    required this.selected,
    required this.counts,
    required this.onSelected,
  });

  final DuplicateKind? selected;
  final Map<DuplicateKind, int> counts;
  final ValueChanged<DuplicateKind?> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final total = counts.values.fold(0, (sum, n) => sum + n);
    ChoiceChip chip(DuplicateKind? kind, String label, int count) => ChoiceChip(
      label: Text('$label · $count'),
      selected: selected == kind,
      showCheckmark: false,
      onSelected: (_) => onSelected(kind),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        chip(null, l10n.duplicatesFilterAll, total),
        for (final kind in DuplicateKind.values)
          // The chosen kind keeps its chip once its last group is cleaned.
          if (counts[kind]! > 0 || kind == selected)
            chip(kind, _kindTitle(l10n, kind), counts[kind]!),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

/// One group: its items side by side and a button to trash the picked ones;
/// similar photos also get "Not duplicates", manual groups "Ungroup", the
/// others a button to add them to a manual group. While [merging], a
/// checkbox ticks the group.
class _GroupCard extends ConsumerWidget {
  const _GroupCard({
    required this.scope,
    required this.group,
    required this.heroGroup,
    required this.merging,
    required this.locked,
    required this.splitting,
    required this.splitMarked,
    required this.onSplitMark,
    required this.onStartSplit,
    required this.marked,
    required this.onMark,
    super.key,
  });

  final MediaSelection scope;
  final DuplicateGroup group;

  /// The group each item's hero belongs to, by item id.
  final Map<String, int> heroGroup;
  final bool merging;

  /// Whether a merge or a split is under way: no button changes groups.
  final bool locked;

  /// Whether this group is the one being split, [splitMarked] its ticked
  /// photos.
  final bool splitting;
  final Set<String> splitMarked;
  final ValueChanged<String> onSplitMark;
  final VoidCallback onStartSplit;
  final bool marked;
  final ValueChanged<bool> onMark;

  /// Opens [item] full screen, swiping through the group.
  void _open(BuildContext context, MediaItem item) {
    // The viewer lists the group like any selection: newest first, then by
    // id (see MediaIndexRepository), so find the item's index in that order.
    final order = [...group.items]
      ..sort((a, b) {
        final byDate = b.takenAt.compareTo(a.takenAt);
        return byDate != 0
            ? byDate
            : (int.tryParse(b.id) ?? 0).compareTo(int.tryParse(a.id) ?? 0);
      });
    unawaited(
      context.push(
        AppRoutes.viewer,
        extra: ViewerArgs(
          selection: MediaSelection(ids: [for (final i in group.items) i.id]),
          initialIndex: order.indexWhere((i) => i.id == item.id),
        ),
      ),
    );
  }

  /// Undoes an automatic group for good, or takes [item] out of it.
  Future<void> _separate(
    BuildContext context,
    WidgetRef ref, [
    MediaItem? item,
  ]) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    final scan = ref.read(duplicateScanProvider.notifier);
    final undo = item == null
        ? await scan.ignore(group)
        : await scan.separate([item.id], groupId: group.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          content: Text(
            item == null
                ? l10n.duplicatesIgnored
                : l10n.duplicatesRemovedFromGroup,
          ),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: l10n.actionUndo,
                  onPressed: () => unawaited(scan.undoSeparate(undo)),
                ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final changes = ref.watch(duplicateSelectionProvider(scope));
    final picked = pickedIn(changes, group);
    final toTrash = pickedItems(changes, group);
    final pixels = (_thumbSide * MediaQuery.devicePixelRatioOf(context))
        .round();

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (merging)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: marked,
                title: Text(l10n.duplicatesMergeSelect),
                onChanged: (on) => onMark(on ?? false),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in group.items)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _Member(
                        item: item,
                        pixelSize: pixels,
                        isBest: item.id == group.best.id,
                        hero: heroGroup[item.id] == group.id,
                        splitMode: splitting,
                        picked: splitting
                            ? splitMarked.contains(item.id)
                            : picked.contains(item.id),
                        onOpen: () => _open(context, item),
                        onToggle: splitting
                            ? () => onSplitMark(item.id)
                            : () => ref
                                  .read(
                                    duplicateSelectionProvider(scope).notifier,
                                  )
                                  .toggle(group, item.id),
                        onRemove: locked
                            ? null
                            : () => unawaited(
                                group.isManual
                                    ? removeFromGroup(context, ref, group, item)
                                    : _separate(context, ref, item),
                              ),
                      ),
                    ),
                ],
              ),
            ),
            // Side by side when they fit, stacked otherwise (large text).
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                if (!group.isManual)
                  TextButton(
                    onPressed: locked
                        ? null
                        : () => unawaited(_separate(context, ref)),
                    child: Text(
                      group.kind == DuplicateKind.similar
                          ? l10n.duplicatesNotDuplicates
                          : l10n.duplicatesUngroup,
                    ),
                  ),
                if (group.isManual)
                  TextButton(
                    onPressed: locked
                        ? null
                        : () => unawaited(ungroup(context, ref, group)),
                    child: Text(l10n.duplicatesUngroup),
                  )
                else
                  TextButton(
                    onPressed: locked
                        ? null
                        : () => unawaited(
                            addToManualGroup(context, ref, group.items),
                          ),
                    child: Text(l10n.actionAddToGroup),
                  ),
                if (group.isManual && group.items.length > 2)
                  TextButton(
                    onPressed: locked ? null : onStartSplit,
                    child: Text(l10n.duplicatesSplit),
                  ),
                TextButton.icon(
                  onPressed: locked || toTrash.isEmpty
                      ? null
                      : () => trashWithUndo(context, ref, toTrash),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(l10n.duplicatesTrashGroup(toTrash.length)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One item of a group: thumbnail, "Best" badge or pick button, then its
/// resolution, "Blurry" when it is, size and date.
class _Member extends StatelessWidget {
  const _Member({
    required this.item,
    required this.pixelSize,
    required this.isBest,
    required this.hero,
    required this.picked,
    required this.splitMode,
    required this.onOpen,
    required this.onToggle,
    required this.onRemove,
  });

  final MediaItem item;
  final int pixelSize;
  final bool isBest;
  final bool hero;
  final bool picked;

  /// Whether the card is being split: the button ticks the photo for the
  /// split, not for the trash.
  final bool splitMode;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  /// Takes the photo out of its manual group; `null` elsewhere.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final details = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return SizedBox(
      width: _thumbSide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: _thumbSide,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaThumbnail(
                    item: item,
                    pixelSize: pixelSize,
                    hero: hero,
                    onTap: onOpen,
                  ),
                  // Picked items are dimmed, so what stays is obvious.
                  if (picked && !splitMode)
                    IgnorePointer(
                      child: ColoredBox(
                        color: colors.scrim.withValues(alpha: 0.35),
                      ),
                    ),
                  if (isBest)
                    const PositionedDirectional(
                      top: 8,
                      start: 6,
                      // Stops before the round button.
                      end: 38,
                      // Taps go through to the photo.
                      child: IgnorePointer(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          heightFactor: 1,
                          child: BestPill(),
                        ),
                      ),
                    ),
                  if (onRemove != null)
                    PositionedDirectional(
                      bottom: 0,
                      end: 0,
                      child: IconButton(
                        tooltip: l10n.duplicatesRemoveFromGroup,
                        onPressed: onRemove,
                        // Dark, to read on any photo.
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          minimumSize: const Size.square(36),
                        ),
                        icon: const Icon(
                          Icons.link_off_rounded,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: IconButton(
                      tooltip: splitMode
                          ? (picked
                                ? l10n.duplicatesSplitUnpick
                                : l10n.duplicatesSplitPick)
                          : (picked
                                ? l10n.duplicatesUnselect
                                : l10n.duplicatesSelect),
                      onPressed: onToggle,
                      icon: Icon(
                        splitMode
                            ? (picked
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded)
                            : picked
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        // Bright in both themes, on a dimmed photo.
                        color: picked ? colors.primaryContainer : Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('${item.width} × ${item.height}', style: details),
          if (item.sharpness case final sharpness?
              when isBlurry(sharpness: sharpness, contrast: item.contrast))
            Text(
              l10n.duplicatesBlurry,
              style: details?.copyWith(color: colors.error),
            ),
          Text(formatBytes(context, item.sizeBytes), style: details),
          Text(
            formatMediaDate(context, item.takenAt),
            style: details,
            // Two with large text: the time tells near copies apart.
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          // Where each copy is tells them apart; shown in full, since the
          // end of the path (folder, file name) matters most.
          if (mediaPath(item) case final path?) ...[
            const SizedBox(height: 4),
            Text(path, style: details),
          ],
        ],
      ),
    );
  }
}

/// Nothing to clean, or still looking.
class _Empty extends StatelessWidget {
  const _Empty({required this.scanning});

  final bool scanning;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: SingleChildScrollView(
        child: EmptyState(
          padding: const EdgeInsets.all(32),
          title: scanning ? l10n.duplicatesScanning : l10n.duplicatesEmpty,
          body: scanning ? null : l10n.duplicatesEmptyHelp,
          bodyWidget: scanning
              ? const AnalysisProgressText(textAlign: TextAlign.center)
              : null,
        ),
      ),
    );
  }
}
