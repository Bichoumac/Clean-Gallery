import 'dart:math' as math;

import 'package:clean_gallery/core/brand/best_pill.dart';
import 'package:clean_gallery/core/brand/petal_mark.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/theme/app_motion.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Side of a thumbnail of the strip, in logical pixels.
const _thumbSide = 56.0;

/// Room between the thumbnails and the buttons, and under the buttons.
const _rowGap = 6.0;
const _buttonsBottom = 4.0;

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
/// one marked with a petal, and large *Trash* and *Keep* buttons to sort the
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
    this.onUngroup,
    this.footer,
    this.footerHeight = 0,
    this.controlsVisible = true,
    this.short,
    super.key,
  });

  /// Whether the strip drops its thumbnails; `null` to decide from the
  /// screen with [isShort]. The viewer passes what it decided, so the strip
  /// and the clean mode agree.
  final bool? short;

  /// Whether the viewer's controls show. In clean mode (`false`) only the
  /// thumbnails stay, and slide down to the bottom of the screen; the title
  /// line and the buttons fade out in place (the strip keeps its height)
  /// and stop taking taps.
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

  /// Takes the item shown out of the group (it is not trashed); `null` when
  /// the item shown is not in it.
  final VoidCallback? onRemove;

  /// Undoes the whole group; no item is trashed. `null` to leave it out.
  final VoidCallback? onUngroup;

  /// The viewer's action bar, under the strip and part of it: in clean mode
  /// it fades and the thumbnails slide over its place, [footerHeight] high
  /// without the system bar's room.
  final Widget? footer;

  /// See [footer].
  final double footerHeight;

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

    final scaler = MediaQuery.textScalerOf(context);
    // Fixed, so that the thumbnails know how far down the bottom is.
    final buttonsHeight = math.max(48, scaler.scale(20) + 16).toDouble();

    return Padding(
      // Room for the viewer's gradient to darken above the title. The
      // action bar at the bottom takes the system bar's room.
      padding: EdgeInsets.only(top: short ? 12 : 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FadesInCleanMode(
            visible: controlsVisible,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
              // The buttons go under the title when the text is large.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          l10n.viewerGroupTitle(group.items.length),
                          style: textTheme.labelLarge?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (current == group.best.id) ...[
                        const SizedBox(width: 8),
                        const BestPill(),
                      ],
                    ],
                  ),
                  Wrap(
                    children: [
                      if (onRemove != null)
                        _GroupButton(
                          label: l10n.viewerGroupRemove,
                          tooltip: l10n.duplicatesRemoveFromGroup,
                          onPressed: onRemove,
                        ),
                      if (onUngroup != null)
                        _GroupButton(
                          label: l10n.duplicatesUngroup,
                          onPressed: onUngroup,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (!short) ...[
            // In clean mode the thumbnails take the place of the buttons.
            AnimatedSlide(
              offset: Offset(
                0,
                controlsVisible
                    ? 0
                    : (_rowGap +
                              buttonsHeight +
                              _buttonsBottom +
                              footerHeight) /
                          _Thumbs.height,
              ),
              duration: AppMotion.of(context, AppMotion.standard),
              curve: Curves.easeInOutCubic,
              child: _Thumbs(
                items: group.items,
                current: current,
                onTray: !controlsVisible,
                builder: (item) => _Thumb(
                  image: source.thumbnail(item, size: 192),
                  selected: item.id == current,
                  best: item.id == group.best.id,
                  kept: kept.contains(item.id),
                  trashed: trashed.contains(item.id),
                  label: [
                    if (item.id == group.best.id) l10n.duplicatesBest,
                    if (kept.contains(item.id)) l10n.swipeKeep,
                    if (trashed.contains(item.id)) l10n.viewerGroupTrashed,
                  ].join(', '),
                  // In clean mode a trashed thumbnail stays dimmed but
                  // restores nothing: Undo is hidden there too.
                  onTap: () {
                    if (!trashed.contains(item.id)) {
                      onOpen(item);
                    } else if (controlsVisible) {
                      onRestore(item);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: _rowGap),
          ],
          _FadesInCleanMode(
            visible: controlsVisible,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                height: buttonsHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (onUndo != null) ...[
                      AspectRatio(
                        aspectRatio: 1,
                        child: IconButton.filledTonal(
                          tooltip: l10n.actionUndo,
                          onPressed: onUndo,
                          icon: const Icon(Icons.undo_rounded),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                        ),
                        onPressed: onTrash,
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: Text(
                          l10n.viewerGroupTrash,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: colors.onPrimary,
                        ),
                        onPressed: onKeep,
                        icon: const Icon(Icons.check_rounded),
                        label: Text(
                          l10n.swipeKeep,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: _buttonsBottom),
          ?footer,
        ],
      ),
    );
  }
}

/// A text button of the strip's title line.
class _GroupButton extends StatelessWidget {
  const _GroupButton({
    required this.label,
    required this.onPressed,
    this.tooltip,
  });

  final String label;
  final String? tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final button = TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// The thumbnails of the strip, centred, or in a row that scrolls sideways
/// when they do not fit; the one shown is kept in view. In clean mode they
/// sit on a dark tray, so they read on any photo without a gradient.
class _Thumbs extends StatefulWidget {
  const _Thumbs({
    required this.items,
    required this.current,
    required this.onTray,
    required this.builder,
  });

  static const double _gap = 8;
  static const double _trayPadding = 6;

  /// Height of the row, tray included.
  static const double height = _thumbSide + 2 * _trayPadding;

  final List<MediaItem> items;
  final String current;
  final bool onTray;
  final Widget Function(MediaItem item) builder;

  @override
  State<_Thumbs> createState() => _ThumbsState();
}

class _ThumbsState extends State<_Thumbs> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _showCurrent(jump: true);
  }

  @override
  void didUpdateWidget(_Thumbs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current != widget.current ||
        oldWidget.items.length != widget.items.length) {
      _showCurrent();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls the thumbnail of the photo shown to the middle of the row.
  void _showCurrent({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final i = widget.items.indexWhere((item) => item.id == widget.current);
      if (i < 0) return;
      final position = _scroll.position;
      final target =
          (_Thumbs._trayPadding +
                  i * (_thumbSide + _Thumbs._gap) -
                  (position.viewportDimension - _thumbSide) / 2)
              .clamp(0.0, position.maxScrollExtent);
      if (jump || AppMotion.reduced(context)) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(
          target,
          duration: AppMotion.standard,
          curve: Curves.easeInOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return SizedBox(
      height: _Thumbs.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final content =
              items.length * (_thumbSide + _Thumbs._gap) -
              _Thumbs._gap +
              2 * _Thumbs._trayPadding;
          final room = constraints.maxWidth - 2 * 10;
          return Center(
            child: AnimatedContainer(
              duration: AppMotion.of(context, AppMotion.standard),
              width: math.min(content, room),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: widget.onTray ? Colors.black54 : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: ListView.separated(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                physics: content <= room
                    ? const NeverScrollableScrollPhysics()
                    : null,
                padding: const EdgeInsets.all(_Thumbs._trayPadding),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: _Thumbs._gap),
                itemBuilder: (context, i) => widget.builder(items[i]),
              ),
            ),
          );
        },
      ),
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

/// One thumbnail of the strip: an accent frame when shown, a petal on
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
        child: AnimatedContainer(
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
                if (best)
                  Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: CircleAvatar(
                        radius: 9,
                        backgroundColor: colors.primaryContainer,
                        child: SinglePetal(
                          size: 14,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                if (trashed)
                  const Icon(Icons.delete_outline_rounded, color: Colors.white)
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
      ),
    );
  }
}
