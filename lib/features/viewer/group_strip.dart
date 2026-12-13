import 'package:clean_gallery/core/brand/best_pill.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/theme/app_motion.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Side of a thumbnail of the strip, in logical pixels.
const _thumbSide = 56.0;

/// Below this room, in logical pixels, the strip drops its thumbnails and
/// keeps the title line and the Trash and Keep row (issue #30: in landscape
/// on a phone, the full strip and the action bar leave no room for the undo
/// snackbar under the top bar). The room is the screen height under the top
/// inset, and the threshold grows with the text size, up to
/// [_maxTextGrowth] times: the snackbar and the bars grow with it.
const _shortViewportHeight = 500.0;

/// Largest factor the text size scales [_shortViewportHeight] by.
const _maxTextGrowth = 1.5;

/// The duplicate group of the photo shown in the viewer, at the bottom of
/// the screen: its thumbnails in a row that scrolls sideways, the suggested
/// one marked *Best*, and large *Trash* and *Keep* buttons to sort the
/// group one photo at a time. On a short screen (under 500 dp high, as a
/// phone in landscape) the thumbnails row is left out.
///
/// Items trashed from the strip stay in it, dimmed, so the group can be
/// sorted to the end; tapping one restores it. Kept items get a check.
class GroupStrip extends ConsumerWidget {
  /// Creates the strip of [group], [current] being the photo shown.
  const GroupStrip({
    required this.group,
    required this.current,
    required this.kept,
    required this.trashed,
    required this.onOpen,
    required this.onRestore,
    required this.onKeep,
    required this.onTrash,
    required this.onUndo,
    this.onRemove,
    this.controlsVisible = true,
    this.short,
    super.key,
  });

  /// Whether the strip drops its thumbnails; `null` to decide from the
  /// screen with [isShort]. The viewer passes what it decided, so the strip
  /// and the clean mode agree.
  final bool? short;

  /// Whether the viewer's controls show. In clean mode (`false`) only the
  /// thumbnails stay: the title line and the buttons fade out in place
  /// (the strip keeps its height) and stop taking taps.
  final bool controlsVisible;

  /// The group, as when the viewer reached it.
  final DuplicateGroup group;

  /// Id of the item shown.
  final String current;

  /// Ids marked Keep during this visit.
  final Set<String> kept;

  /// Ids moved to the trash from the strip during this visit.
  final Set<String> trashed;

  /// Shows `item` in the viewer.
  final ValueChanged<MediaItem> onOpen;

  /// Takes `item` back from the trash.
  final ValueChanged<MediaItem> onRestore;

  /// Keeps the item shown and goes to the next one to sort; `null` when
  /// the item shown is not in the group.
  final VoidCallback? onKeep;

  /// Moves the item shown to the trash and goes to the next one to sort;
  /// `null` when the item shown is not in the group.
  final VoidCallback? onTrash;

  /// Restores the last item trashed from the strip, or `null` when there
  /// is none.
  final VoidCallback? onUndo;

  /// Takes the item shown out of its manual group (it is not trashed);
  /// `null` for an automatic group or when the item shown is not in it.
  final VoidCallback? onRemove;

  /// Whether the screen is short (under 500 dp of room, in any orientation;
  /// more at a large text size): the strip then has no thumbnails row, and
  /// the viewer fades the whole bottom block in clean mode, since nothing of
  /// the strip would stay.
  static bool isShort(BuildContext context) => shortFor(
    height: MediaQuery.sizeOf(context).height,
    topInset: MediaQuery.viewPaddingOf(context).top,
    textScaler: MediaQuery.textScalerOf(context),
  );

  /// [isShort] for a screen [height] high with [topInset] taken by the
  /// system bar at the top, at the size of text [textScaler] gives.
  static bool shortFor({
    required double height,
    required double topInset,
    required TextScaler textScaler,
  }) {
    final growth = (textScaler.scale(100) / 100).clamp(1.0, _maxTextGrowth);
    return height - topInset < _shortViewportHeight * growth;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final source = ref.watch(mediaSourceProvider);
    final onUndo = this.onUndo;
    final short = this.short ?? isShort(context);

    return Stack(
      fit: StackFit.passthrough,
      children: [
        // The gradient is a layer of its own, so that it stops taking taps
        // in clean mode (the photo behind gets them). It stays drawn.
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !controlsVisible,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Colors.black87, Colors.transparent],
                ),
              ),
            ),
          ),
        ),
        // The viewer's action bar below takes the system bar's room.
        Padding(
          padding: const EdgeInsets.only(top: 32, bottom: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FadesInCleanMode(
                visible: controlsVisible,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    short
                        ? l10n.viewerGroupTitleShort(group.items.length)
                        : l10n.viewerGroupTitle(group.items.length),
                    style: textTheme.labelLarge?.copyWith(
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
              if (!short)
                SizedBox(
                  // The Best pill under a thumbnail grows with the text.
                  height:
                      _thumbSide +
                      4 +
                      MediaQuery.textScalerOf(context).scale(16),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: group.items.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final item = group.items[i];
                      final isTrashed = trashed.contains(item.id);
                      final selected = item.id == current;
                      return _Thumb(
                        image: source.thumbnail(item, size: 192),
                        selected: selected,
                        best: item.id == group.best.id,
                        kept: kept.contains(item.id),
                        trashed: isTrashed,
                        label: [
                          if (item.id == group.best.id) l10n.duplicatesBest,
                          if (kept.contains(item.id)) l10n.swipeKeep,
                          if (isTrashed) l10n.viewerGroupTrashed,
                        ].join(', '),
                        // In clean mode a trashed thumbnail stays dimmed but
                        // restores nothing: Undo is hidden there too.
                        onTap: () {
                          if (!isTrashed) {
                            onOpen(item);
                          } else if (controlsVisible) {
                            onRestore(item);
                          }
                        },
                      );
                    },
                  ),
                ),
              if (!short) const SizedBox(height: 8),
              _FadesInCleanMode(
                visible: controlsVisible,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      if (onUndo != null) ...[
                        IconButton.filledTonal(
                          tooltip: l10n.actionUndo,
                          onPressed: onUndo,
                          icon: const Icon(Icons.undo_rounded),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (onRemove != null) ...[
                        IconButton.filledTonal(
                          tooltip: l10n.duplicatesRemoveFromGroup,
                          onPressed: onRemove,
                          icon: const Icon(Icons.link_off_rounded),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: onTrash,
                          icon: const Icon(Icons.delete_outline_rounded),
                          label: Text(l10n.viewerGroupTrash),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                          ),
                          onPressed: onKeep,
                          icon: const Icon(Icons.check_rounded),
                          label: Text(l10n.swipeKeep),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Fades [child] out in place when [visible] is false and stops it taking
/// taps, so the strip keeps its height in clean mode.
class _FadesInCleanMode extends StatelessWidget {
  const _FadesInCleanMode({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: AppMotion.of(context, AppMotion.standard),
        child: ExcludeSemantics(excluding: !visible, child: child),
      ),
    );
  }
}

/// One thumbnail of the strip: an accent frame when shown, a *Best* pill on
/// the suggested one, a check when kept, dimmed with a trash icon when
/// trashed.
class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.image,
    required this.selected,
    required this.best,
    required this.kept,
    required this.trashed,
    required this.label,
    required this.onTap,
  });

  final ImageProvider image;
  final bool selected;
  final bool best;
  final bool kept;
  final bool trashed;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label.isEmpty ? l10n.viewerGroupPhoto : label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: _thumbSide,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: _thumbSide,
                height: _thumbSide,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? colors.primary : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(
                        opacity: trashed ? 0.35 : 1,
                        child: Image(
                          image: image,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (context, error, stackTrace) =>
                              const ColoredBox(color: Colors.white12),
                        ),
                      ),
                      if (trashed)
                        const Icon(
                          Icons.delete_outline_rounded,
                          color: Colors.white,
                        )
                      else if (kept)
                        Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: CircleAvatar(
                              radius: 9,
                              backgroundColor: colors.primary,
                              child: Icon(
                                Icons.check_rounded,
                                size: 13,
                                color: colors.onPrimary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              if (best) const BestPill(compact: true),
            ],
          ),
        ),
      ),
    );
  }
}
