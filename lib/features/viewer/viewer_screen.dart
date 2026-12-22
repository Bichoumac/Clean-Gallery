import 'dart:async';
import 'dart:math' as math;

import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/media/media_actions.dart';
import 'package:clean_gallery/core/media/media_formatting.dart';
import 'package:clean_gallery/core/media/media_providers.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/router/app_router.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/core/theme/app_motion.dart';
import 'package:clean_gallery/core/theme/app_theme.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/domain/trashed_item.dart';
import 'package:clean_gallery/features/duplicates/manual_group_actions.dart';
import 'package:clean_gallery/features/user_albums/user_album_actions.dart';
import 'package:clean_gallery/features/viewer/group_strip.dart';
import 'package:clean_gallery/features/viewer/info_panel.dart';
import 'package:clean_gallery/features/viewer/video_page.dart';
import 'package:clean_gallery/features/viewer/zoomable_image.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The viewer is always dark. Built once: a theme is costly to build, and
/// the viewer rebuilds during the photo's flight.
final ThemeData _viewerTheme = AppTheme.dark();

/// Full-screen viewer: swipe between the items of a selection.
///
/// Opened from a grid with [ViewerArgs]; reads the same media list as the
/// grid, so no item is loaded twice. Tapping toggles the controls and the
/// system bars. Always dark, whatever the app theme, so photos stand out.
///
/// When the item shown is in a duplicate group, a [GroupStrip] at the
/// bottom shows the group and sorts it photo by photo (keep or trash).

class ViewerScreen extends ConsumerStatefulWidget {
  /// Creates the viewer.
  const ViewerScreen({required this.args, super.key});

  /// Selection to browse and item to open first.
  final ViewerArgs args;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen>
    with SingleTickerProviderStateMixin {
  /// Share of the screen height a pull must reach to close the viewer.
  static const _pullDistance = 0.25;

  /// Downward speed, in logical pixels per second, that closes the viewer
  /// whatever the distance (a flick).
  static const _pullSpeed = 700.0;

  /// How far the photo is pulled down, in logical pixels.
  final _pull = ValueNotifier<double>(0);

  /// Brings the photo back after a pull released early.
  late final AnimationController _pullBack = AnimationController.unbounded(
    vsync: this,
  )..addListener(() => _pull.value = _pullBack.value);

  late final _pages = PageController(initialPage: widget.args.initialIndex);
  late int _index = widget.args.initialIndex;
  bool _controlsVisible = true;

  /// Room the system bars take, kept while they hide with the controls:
  /// the bars then leave in steps, and the controls fading out moved down
  /// with them, stopping and starting again. Reset when the screen turns.
  EdgeInsets _barsPadding = EdgeInsets.zero;
  Orientation? _barsOrientation;

  /// Id of the photo zoomed in, or `null`: tied to the photo, since a zoomed
  /// photo can leave the list (a trash) without a change of page.
  String? _zoomedId;
  bool get _zoomed => _zoomedId != null;
  bool _precachedInitial = false;
  bool _closing = false;

  /// Read in [initState]: `ref` cannot be used in [dispose].
  late final DuplicateScan _scan;

  /// Duplicate group shown in the strip, as when the viewer reached it, so
  /// it stays while its items go to the trash.
  DuplicateGroup? _group;

  /// The manual group a photo was removed from in this visit, so the strip
  /// finds it again after an Undo.
  int? _manualId;

  /// Whether the next lookup of the group keeps the marks of this visit:
  /// it follows a manual group that went away, not a swipe.
  bool _keepMarks = false;

  /// Id of the manual group the kept and trashed marks below were made in:
  /// they apply to the strip of that group only.
  int? _marksGroup;

  /// Bumped on every group lookup, so a reload that started before a swipe
  /// to another photo does not overwrite that photo's strip.
  int _lookupGen = 0;

  /// Id of the item [_group] was looked up for; `null` to look it up again
  /// for the item shown.
  String? _groupFor;

  /// Ids kept and trashed from the strip in [_group], and the items
  /// trashed, last one last, for Undo.
  Set<String> _kept = {};
  Set<String> _trashed = {};
  List<MediaItem> _trashLog = [];

  /// Id of the item to show once the list is updated (after a trash, an
  /// undo, the editor or the scanner), or `null`. Forgotten on a change of
  /// page, and when the list never shows it.
  String? _pendingTarget;

  /// Id of the item trashed from the strip that [_pendingTarget] follows: the
  /// target is shown once the list no longer holds it (the database writes
  /// the trash after the first build), or `null` for a target that arrives
  /// (an undo, the editor, the scanner).
  String? _pendingGone;

  /// What each item trashed from the strip went to, by id: the token that
  /// undoes it.
  final _tokens = <String, TrashToken>{};

  /// Id of the item shown: when items before it leave or arrive (a purge, a
  /// sync that finds a new photo), the viewer stays on it instead of keeping
  /// its position.
  String? _shownId;

  /// Id of the item that left the list while it was shown (a trash). Back at
  /// the same position (an Undo), it is shown again.
  String? _goneId;

  @override
  void initState() {
    super.initState();
    // The analysis would compete with the photos for MediaStore's
    // thumbnail rendering.
    _scan = ref.read(duplicateScanProvider.notifier)..pause();
  }

  @override
  void dispose() {
    _scan.resume();
    _pullBack.dispose();
    _pull.dispose();
    _pages.dispose();
    // Leave the viewer with system bars and free rotation restored.
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(SystemChrome.setPreferredOrientations(const []));
    super.dispose();
  }

  /// Runs [action] once the viewer has finished opening. The previews of
  /// the neighbors come through the platform channel: loaded during the
  /// photo's flight, they made it stutter.
  void _afterOpening(VoidCallback action) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || animation.isCompleted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) action();
      });
      return;
    }
    late final AnimationStatusListener listener;
    listener = (status) {
      if (!status.isCompleted) return;
      animation.removeStatusListener(listener);
      if (mounted) action();
    };
    animation.addStatusListener(listener);
  }

  /// Starts loading the previews of the photos around [index], so swiping
  /// shows a ready image instead of the thumbnail placeholder.
  ///
  /// Waits for the preview of the photo shown first: the native loader
  /// serves the newest request first, so neighbors asked at once would
  /// delay it.
  Future<void> _precacheNeighbors(List<MediaItem> items, int index) async {
    final source = ref.read(mediaSourceProvider);
    Future<void> precache(int i) async {
      if (i < 0 || i >= items.length || items[i].isVideo || !mounted) return;
      final side = viewerPreviewSide(context, items[i]);
      await precacheImage(
        source.preview(items[i], longestSide: side),
        context,
        onError: (_, _) {},
      );
    }

    await precache(index);
    if (!mounted || _index != index) return;
    for (final i in [index + 1, index - 1, index + 2]) {
      unawaited(precache(i));
    }
  }

  /// Shows [item]: its page when it is in the list, or a viewer of its own
  /// otherwise (a copy in another folder than the grid's).
  void _open(MediaItem item, List<MediaItem> items) {
    final i = items.indexWhere((it) => it.id == item.id);
    if (i >= 0) {
      _pages.jumpToPage(i);
      return;
    }
    context.pushReplacement(
      AppRoutes.viewer,
      extra: ViewerArgs(
        selection: MediaSelection(ids: [item.id]),
        initialIndex: 0,
      ),
    );
  }

  /// The item of [_group] after [current] still to sort (neither kept nor
  /// trashed), going round the group, or `null` when there is none.
  MediaItem? _nextToSort(String current) {
    final members = _group?.items ?? const <MediaItem>[];
    final start = members.indexWhere((m) => m.id == current);
    for (var step = 1; step < members.length; step++) {
      final member = members[(start + step) % members.length];
      if (!_activeKept.contains(member.id) &&
          !_activeTrashed.contains(member.id)) {
        return member;
      }
    }
    return null;
  }

  bool get _ownMarks => _group != null && _group!.id == _marksGroup;
  Set<String> get _activeKept => _ownMarks ? _kept : const {};
  Set<String> get _activeTrashed => _ownMarks ? _trashed : const {};

  /// Starts the marks of the strip's group, forgetting those of another.
  void _claimMarks() {
    if (_marksGroup == _group?.id) return;
    _marksGroup = _group?.id;
    _kept = {};
    _trashed = {};
    _trashLog = [];
  }

  void _keep(MediaItem item, List<MediaItem> items) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _claimMarks();
      _kept = {..._kept, item.id};
    });
    if (_nextToSort(item.id) case final next?) _open(next, items);
  }

  Future<void> _trash(MediaItem item) async {
    unawaited(HapticFeedback.selectionClick());
    final system =
        ref.read(trashDestinationInUseProvider) == TrashDestination.system;
    if (system) {
      // Android's trash asks first: nothing moves before the answer.
      final messenger = ScaffoldMessenger.of(context);
      final l10n = AppLocalizations.of(context);
      final token = await ref.read(mediaActionsProvider).trash([item]);
      if (token.isEmpty) {
        messenger.showSnackBar(SnackBar(content: Text(l10n.trashDeclined)));
        return;
      }
      if (!mounted) return;
      _tokens[item.id] = token;
      _markTrashed(item);
      return;
    }
    _tokens[item.id] = TrashToken(
      destination: TrashDestination.app,
      items: [item],
    );
    _markTrashed(item);
    await ref.read(mediaActionsProvider).trash([item]);
  }

  /// Marks [item] as trashed in the group strip and moves to the next
  /// photo to sort.
  void _markTrashed(MediaItem item) {
    setState(() {
      _claimMarks();
      _trashed = {..._trashed, item.id};
      _kept = {..._kept}..remove(item.id);
      _trashLog = [..._trashLog, item];
      // A member the list does not hold (another folder than the grid's)
      // cannot be reached: a pending target that never comes would stay.
      final next = _nextToSort(item.id)?.id;
      final listed =
          ref.read(visibleMediaListProvider(widget.args.selection)).value ??
          const <MediaItem>[];
      _pendingTarget = listed.any((it) => it.id == next) ? next : null;
      _pendingGone = _pendingTarget == null ? null : item.id;
    });
  }

  /// Takes [item] out of [group]; the strip drops it at once.
  Future<void> _removeFromGroup(DuplicateGroup group, MediaItem item) async {
    final rest = [
      for (final member in group.items)
        if (member.id != item.id) member,
    ];
    if (group.isManual) _manualId = group.id;
    setState(
      () => _group = rest.length < 2 ? null : group.copyWith(items: rest),
    );
    if (group.isManual) {
      await removeFromGroup(context, ref, group, item);
    } else {
      await ungroupItems(context, ref, [item], onUndone: _lookUpAgain);
    }
  }

  /// Undoes the whole [group]; the strip goes at once.
  Future<void> _ungroup(DuplicateGroup group) async {
    // A swipe out of the strip meanwhile must not be answered with it.
    _lookupGen++;
    _manualId = null;
    setState(() => _group = null);
    await ungroupItems(context, ref, group.items, onUndone: _lookUpAgain);
  }

  /// Looks the shown photo's group up again, once the groups are up to date,
  /// keeping the marks of this visit.
  void _lookUpAgain() {
    if (!mounted) return;
    setState(() {
      _group = null;
      _groupFor = null;
      _keepMarks = true;
      _lookupGen++;
    });
  }

  /// Reads the manual group of the strip again after a change of the manual
  /// groups (a removal, an Undo), so its best matches the database. Photos
  /// trashed from the strip in this visit stay in it. Trash changes do not
  /// come here: they leave the strip as it is.
  Future<void> _reloadManualGroup({bool afterRestore = false}) async {
    final old = _group;
    final id = old != null && old.isManual ? old.id : _manualId;
    if (id == null) return;
    final gen = _lookupGen;
    // Read from the database: the trash state must be the current one.
    final read = await ref
        .read(mediaIndexRepositoryProvider)
        .manualGroupMembers(id);
    // The viewer looked another photo's group up meanwhile: that stands.
    if (!mounted || gen != _lookupGen) return;
    if (read != null) {
      final visible = read.visible;
      final items = [
        ...visible,
        // Trashed from this group in this visit and still members of it:
        // they stay, dimmed.
        if (id == _marksGroup)
          for (final member in _trashLog)
            if (_trashed.contains(member.id) &&
                read.members.contains(member.id) &&
                !visible.any((i) => i.id == member.id))
              member,
      ];
      if (items.length >= 2) {
        setState(
          () => _group = DuplicateGroup(
            id: id,
            kind: DuplicateKind.manual,
            items: items,
          ),
        );
        return;
      }
      // Fewer than two photos: after a restore the strip stays as it is.
      if (afterRestore) return;
    }
    // The group is gone (its row is deleted, or nothing is left to show).
    // The shown photo's group is looked up again, in groups that are up to
    // date, keeping what was trashed here in case an Undo brings it back.
    try {
      await ref.read(libraryGroupsByItemProvider.future);
    } on Object {
      // The groups cannot be read: no strip rather than a stale group (the
      // lookup waits for them, see the build).
    }
    if (!mounted || gen != _lookupGen) return;
    setState(() {
      _group = null;
      _groupFor = null;
      _keepMarks = true;
    });
  }

  /// Ids being restored: a second tap on Undo while Android asks would ask
  /// twice.
  final _restoring = <String>{};

  Future<void> _restore(MediaItem item) async {
    if (!_restoring.add(item.id)) return;
    try {
      await _restoreOnce(item);
    } finally {
      _restoring.remove(item.id);
    }
  }

  Future<void> _restoreOnce(MediaItem item) async {
    final actions = ref.read(mediaActionsProvider);
    final token =
        _tokens[item.id] ??
        TrashToken(destination: TrashDestination.app, items: [item]);
    if (token.destination == TrashDestination.system) {
      // Android asks first: the strip changes only once it accepted.
      final messenger = ScaffoldMessenger.of(context);
      final l10n = AppLocalizations.of(context);
      if (!await actions.restore(token)) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.trashRestoreDeclined)),
        );
        return;
      }
      if (!mounted) return;
      _unmarkTrashed(item);
    } else {
      _unmarkTrashed(item);
      await actions.restore(token);
    }
    _tokens.remove(item.id);
    // A restored photo takes its stored place in a manual group.
    if (mounted && (_group?.isManual ?? false)) {
      await _reloadManualGroup(afterRestore: true);
    }
  }

  void _unmarkTrashed(MediaItem item) {
    setState(() {
      _trashed = {..._trashed}..remove(item.id);
      _trashLog = [
        for (final i in _trashLog)
          if (i.id != item.id) i,
      ];
      _pendingTarget = item.id;
      _pendingGone = null;
    });
  }

  /// Shows the item [id] (a page or a photo just saved) once the list holds
  /// it.
  void _showWhenListed(String id) {
    setState(() {
      _pendingTarget = id;
      _pendingGone = null;
    });
  }

  /// Opens the document scanner on [photo], then shows the page it saved.
  Future<void> _scanDocument(MediaItem photo) async {
    final saved = await context.push<String>(AppRoutes.scan, extra: photo);
    if (saved != null && mounted) _showWhenListed(saved);
  }

  /// Takes [item] out of the trash. The viewer follows the trash list: the
  /// item leaves it, and the next trashed item takes its place (the viewer
  /// closes when none is left).
  Future<void> _restoreFromTrash(MediaItem item) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    unawaited(HapticFeedback.selectionClick());
    var entries = ref.read(trashContentsProvider).value ?? const [];
    var entry = entries.where((e) => e.item.id == item.id).firstOrNull;
    if (entry == null) {
      // The list may be out of date: read both trashes again.
      entries = [
        ...await ref.read(systemTrashItemsProvider.future),
        if (mounted) ...await ref.read(trashItemsProvider.future),
      ];
      if (!mounted) return;
      entry = entries.where((e) => e.item.id == item.id).firstOrNull;
    }
    final back = entry == null
        ? null
        : await ref.read(mediaActionsProvider).restoreEntries([entry]);
    final text = switch (back) {
      // Gone from both trashes (a purge, a restore elsewhere): not a refusal.
      null => l10n.trashAlreadyGone,
      0 => l10n.trashRestoreDeclined,
      _ => l10n.restoredSnack(1),
    };
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Deletes [item] for good after the usual confirmation, with no Undo. The
  /// viewer then moves on to the next trashed item, or closes.
  Future<void> _deleteFromTrash(MediaItem item) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.trashDeleteConfirmTitle(1)),
        content: Text(l10n.trashDeleteConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.actionDelete),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    var done = false;
    try {
      done = await ref.read(mediaActionsProvider).deleteForever([item]);
    } on PlatformException {
      // The system call failed: same as a declined prompt.
    }
    if (!done) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.trashDeleteDeclined)));
    }
  }

  /// Opens the editor on [photo], then shows the photo it saved.
  Future<void> _edit(MediaItem photo) async {
    final saved = await context.push<String>(AppRoutes.editor, extra: photo);
    if (saved != null && mounted) _showWhenListed(saved);
  }

  /// Whether the grid behind is drawn. The route stays opaque otherwise, so
  /// the grid does not cost anything while photos are looked at.
  void _showBehind({required bool show}) {
    ModalRoute.of(context)?.overlayEntries.first.opaque = !show;
  }

  void _onPullStart(DragStartDetails details) {
    _pullBack.stop();
    _showBehind(show: true);
  }

  void _onPullUpdate(DragUpdateDetails details) {
    _pull.value = math.max(0, _pull.value + (details.primaryDelta ?? 0));
  }

  void _onPullEnd(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0;
    final height = MediaQuery.sizeOf(context).height;
    if (_pull.value > height * _pullDistance || speed > _pullSpeed) {
      // The hero flies back to its thumbnail from where the photo is now.
      _closing = true;
      Navigator.of(context).maybePop();
    } else if (AppMotion.reduced(context)) {
      _pull.value = 0;
      _showBehind(show: false);
    } else {
      _pullBack
          .animateWith(
            SpringSimulation(AppMotion.spring, _pull.value, 0, speed),
          )
          .whenCompleteOrCancel(() {
            if (mounted && _pull.value == 0) _showBehind(show: false);
          });
    }
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        _controlsVisible
            ? SystemUiMode.edgeToEdge
            : SystemUiMode.immersiveSticky,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fromTrash = widget.args.fromTrash;
    // From the trash the viewer browses the trashed items (the library
    // lists hide them), live: an item restored or deleted leaves the list.
    final trashList = fromTrash ? ref.watch(trashContentsProvider) : null;
    final list = trashList != null
        ? trashList.whenData((entries) => [for (final e in entries) e.item])
        : ref.watch(visibleMediaListProvider(widget.args.selection));
    final items = list.value ?? const <MediaItem>[];
    final trashEntries = {
      for (final entry in trashList?.value ?? const <TrashedItem>[])
        entry.item.id: entry,
    };
    var index = items.isEmpty ? 0 : _index.clamp(0, items.length - 1);
    if (items.isNotEmpty) {
      // The viewer follows the item, not the position: items that left or
      // arrived before it moved it. If the item itself left, the same
      // position now shows the next one.
      final at = _shownId == null
          ? index
          : items.indexWhere((it) => it.id == _shownId);
      if (at < 0) {
        _goneId = _shownId;
      } else if (at != index && items[index].id == _goneId) {
        _goneId = null;
      } else if (at != index &&
          // A move to another item is about to be made, below.
          !items.any((it) => it.id == _pendingTarget)) {
        index = at;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pages.hasClients) _pages.jumpToPage(at);
        });
      }
      _shownId = items[index].id;
      if (_zoomedId != _shownId) _zoomedId = null;
    }
    // The last item left the list: the page view moved to the new last one.
    if (items.isNotEmpty) _index = index;
    final loaded = list.hasValue;
    if (loaded && items.isEmpty && !_closing) {
      // Everything was moved to the trash: nothing left to show.
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
    // A manual group that changed (a photo removed, an Undo) is read again:
    // its best shown must match the database. Kept and trashed marks stay.
    ref.listen(manualGroupChangesProvider, (_, _) {
      unawaited(_reloadManualGroup());
    });
    // While the groups are recomputed their old value is stale (a group
    // just deleted would come back): look up when the new ones arrive.
    // The trash has no groups: its items are out of every group.
    final groupsState = fromTrash
        ? null
        : ref.watch(libraryGroupsByItemProvider);
    // (After an error `value` is the previous, stale value too.)
    final groups =
        groupsState == null || groupsState.isLoading || groupsState.hasError
        ? null
        : groupsState.value;
    // The photo shown changed without a swipe (a trash from the action bar, a
    // purge, a sync shrank the list): the strip follows it like after a swipe.
    // Not while a move to a photo of the strip is pending: that move ends in
    // the page change below, which keeps the strip.
    final changedWithoutSwipe =
        !fromTrash &&
        items.isNotEmpty &&
        _groupFor != null &&
        _groupFor != items[index].id;
    // A target that arrives (saved copy, restored photo) and that the list
    // does not show, while the photo shown changed on its own: it is not
    // coming, and it would block the lookup below for the rest of the visit.
    if (changedWithoutSwipe &&
        _pendingGone == null &&
        _pendingTarget != null &&
        !items.any((it) => it.id == _pendingTarget)) {
      _pendingTarget = null;
    }
    if (changedWithoutSwipe && _pendingTarget == null) {
      final inStrip =
          _group?.items.any((m) => m.id == items[index].id) ?? false;
      // The photo the strip was looked up for left the list without being
      // trashed from the strip (an action-bar trash): the strip must not
      // list it as a live member any more.
      final trashedHere = _activeTrashed.contains(_groupFor);
      final leftOutside =
          !trashedHere && !items.any((it) => it.id == _groupFor);
      final rest = leftOutside && inStrip
          ? [
              for (final member in _group!.items)
                if (member.id != _groupFor) member,
            ]
          : null;
      if (trashedHere || (inStrip && !leftOutside)) {
        // Still the strip's photo, or the photo the strip was looked up for
        // was trashed from the strip itself and nothing was left to sort: the
        // strip keeps its trashed photos, dimmed, with their Undo, and the
        // photo that took the place becomes the one it is looked up for, so
        // the next change of the photo shown looks the group up again.
        _groupFor = items[index].id;
      } else if (rest != null && rest.length >= 2) {
        // The group lost a member that an action-bar trash took: the strip
        // goes on, with its marks, without it and with the right count.
        _group = _group!.copyWith(items: rest);
        _groupFor = items[index].id;
      } else {
        _group = null;
        _groupFor = null;
        _lookupGen++;
        _manualId = null;
      }
    }
    if (_groupFor == null && groups != null && items.isNotEmpty) {
      final current = items[index];
      _group = groups[current.id];
      _groupFor = current.id;
      _lookupGen++;
      if (_keepMarks) {
        _keepMarks = false;
      } else {
        _manualId = null;
        _marksGroup = null;
        _kept = {};
        _trashed = {};
        _trashLog = [];
      }
    }
    // After a trash from the strip, the list shows the change once the
    // trashed photo is gone: before that, the target's place is the old one.
    final waitsForList =
        _pendingGone != null && items.any((it) => it.id == _pendingGone);
    if (_pendingTarget case final target? when !waitsForList) {
      final i = items.indexWhere((it) => it.id == target);
      // A target that the list does not hold once the trashed photo left is
      // dropped. One that arrives (a saved copy) is waited for.
      if (i < 0 && _pendingGone != null) {
        _pendingTarget = null;
        _pendingGone = null;
      }
      if (i >= 0) {
        _pendingTarget = null;
        _pendingGone = null;
        // The target took the place of the item that left, so the page does
        // not change: the strip is for it now, as after a page change.
        if (_group?.items.any((m) => m.id == target) ?? false) {
          _groupFor = target;
        }
        if (i != index) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _pages.hasClients) _pages.jumpToPage(i);
          });
        }
      }
    }
    final group = fromTrash ? null : _group;
    final shown = items.isEmpty ? null : items[index];
    final inGroup =
        shown != null && (group?.items.any((m) => m.id == shown.id) ?? false);
    // Not over a video's playback controls.
    final stripShown = group != null && shown != null && !shown.isVideo;
    final media = MediaQuery.of(context);
    if (_barsOrientation != media.orientation) {
      _barsOrientation = media.orientation;
      _barsPadding = EdgeInsets.zero;
    }
    _barsPadding = _larger(_barsPadding, media.viewPadding);
    // The strip's thumbnails stay in clean mode, except on a short screen,
    // where the strip has none: the whole bottom block fades then. The room
    // is what the screen leaves under the system bar, at this text size.
    final short = GroupStrip.shortFor(
      height: media.size.height,
      topInset: _barsPadding.top,
      textScaler: media.textScaler,
    );
    final thumbsStay = stripShown && !short;
    if (!_precachedInitial && items.isNotEmpty) {
      _precachedInitial = true;
      _afterOpening(() => unawaited(_precacheNeighbors(items, index)));
    }

    Widget actionBar() => IgnorePointer(
      ignoring: !_controlsVisible,
      child: AnimatedOpacity(
        opacity: _controlsVisible ? 1 : 0,
        duration: AppMotion.of(context, AppMotion.standard),
        child: _ActionBar(
          item: items[index],
          onEdit: () => _edit(items[index]),
          trash: fromTrash ? trashEntries[items[index].id] : null,
          onRestore: fromTrash
              ? () => unawaited(_restoreFromTrash(items[index]))
              : null,
          onDeleteForever: fromTrash
              ? () => unawaited(_deleteFromTrash(items[index]))
              : null,
        ),
      ),
    );

    return Theme(
      data: _viewerTheme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: MediaQuery(
          data: media.copyWith(
            padding: _larger(media.padding, _barsPadding),
            viewPadding: _barsPadding,
          ),
          child: Scaffold(
            // The grid shows behind while a photo is pulled down.
            backgroundColor: Colors.transparent,
            // The viewer has no text field. A keyboard left open by the search
            // would lay the photo out above it, and the photo would land high
            // then jump down as the keyboard closes.
            resizeToAvoidBottomInset: false,
            // The group strip, then the actions. Laid out by the Scaffold as
            // its bottom bar (the body runs behind it), so a snackbar floats
            // above them (above the strip too, when it shows) and the trash
            // button stays free. The bar keeps its height while the controls
            // fade out.
            extendBody: true,
            bottomNavigationBar: items.isEmpty
                ? null
                : _FadesWithPull(
                    pull: _pull,
                    // In clean mode the strip's thumbnails stay: the block
                    // fades only when no thumbnails show (no strip, or a
                    // short screen).
                    child: IgnorePointer(
                      ignoring: !_controlsVisible && !thumbsStay,
                      child: AnimatedOpacity(
                        opacity: _controlsVisible || thumbsStay ? 1 : 0,
                        duration: AppMotion.of(context, AppMotion.standard),
                        // One gradient for the whole block, a layer of its own:
                        // it fades with the controls and takes no taps in clean
                        // mode, where a tap or a swipe reaches the photo.
                        child: Stack(
                          fit: StackFit.passthrough,
                          children: [
                            Positioned.fill(
                              child: IgnorePointer(
                                ignoring: !_controlsVisible,
                                child: AnimatedOpacity(
                                  opacity: _controlsVisible ? 1 : 0,
                                  duration: AppMotion.of(
                                    context,
                                    AppMotion.standard,
                                  ),
                                  child: DecoratedBox(
                                    key: viewerGradientKey,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.bottomCenter,
                                        end: Alignment.topCenter,
                                        // With the strip, dark enough up to
                                        // its title for white text on a
                                        // bright photo.
                                        colors: stripShown
                                            ? const [
                                                Colors.black87,
                                                Color(0x99000000),
                                                Colors.transparent,
                                              ]
                                            : const [
                                                Colors.black54,
                                                Colors.transparent,
                                              ],
                                        stops: stripShown
                                            ? const [0, 0.8, 1]
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Not over a video's playback controls.
                            if (group != null && shown != null && stripShown)
                              GroupStrip(
                                controlsVisible: _controlsVisible,
                                short: short,
                                group: group,
                                current: inGroup ? shown.id : '',
                                kept: _activeKept,
                                trashed: _activeTrashed,
                                onOpen: (item) => _open(item, items),
                                onRestore: (item) => unawaited(_restore(item)),
                                onKeep: inGroup
                                    ? () => _keep(shown, items)
                                    : null,
                                onTrash: inGroup
                                    ? () => unawaited(_trash(shown))
                                    : null,
                                onRemove: inGroup
                                    ? () => unawaited(
                                        _removeFromGroup(group, shown),
                                      )
                                    : null,
                                onUngroup: () => unawaited(_ungroup(group)),
                                onUndo: !_ownMarks || _trashLog.isEmpty
                                    ? null
                                    : () => unawaited(_restore(_trashLog.last)),
                                footerHeight: _actionBarHeight,
                                footer: actionBar(),
                              )
                            else
                              actionBar(),
                          ],
                        ),
                      ),
                    ),
                  ),
            body: items.isEmpty
                ? const ColoredBox(
                    color: Colors.black,
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Stack(
                    children: [
                      ValueListenableBuilder<double>(
                        valueListenable: _pull,
                        builder: (context, pull, _) => Positioned.fill(
                          child: ColoredBox(
                            color: Colors.black.withValues(
                              alpha: (1 - _pullProgress(context, pull) * 3)
                                  .clamp(0.0, 1.0),
                            ),
                          ),
                        ),
                      ),
                      _Pullable(
                        pull: _pull,
                        // Photos only, at 1× zoom: a zoomed photo pans.
                        enabled: !_zoomed && !(shown?.isVideo ?? true),
                        onStart: _onPullStart,
                        onUpdate: _onPullUpdate,
                        onEnd: _onPullEnd,
                        child: PageView.builder(
                          controller: _pages,
                          physics: _zoomed
                              ? const NeverScrollableScrollPhysics()
                              : const PageScrollPhysics(),
                          itemCount: items.length,
                          onPageChanged: (i) {
                            setState(() {
                              _index = i;
                              _shownId = items[i].id;
                              _goneId = null;
                              // A rotation forced on a video ends with it.
                              if (!items[i].isVideo) {
                                unawaited(
                                  SystemChrome.setPreferredOrientations(
                                    const [],
                                  ),
                                );
                              }
                              _zoomedId = null;
                              // A move to a photo of the strip that never
                              // came is forgotten by the swipe.
                              _pendingTarget = null;
                              _pendingGone = null;
                              // Within the group the strip stays; elsewhere the
                              // group of the new item is looked up.
                              final inStrip =
                                  _group?.items.any(
                                    (m) => m.id == items[i].id,
                                  ) ??
                                  false;
                              _groupFor = inStrip ? items[i].id : null;
                              // Not the previous photo's group while the new
                              // one is looked up.
                              if (!inStrip) {
                                _group = null;
                                // A reload started before the swipe is stale,
                                // and so is the group a removal left behind.
                                _lookupGen++;
                                _keepMarks = false;
                                _manualId = null;
                              }
                            });
                            unawaited(_precacheNeighbors(items, i));
                          },
                          itemBuilder: (context, i) {
                            final item = items[i];
                            return item.isVideo
                                ? VideoPage(
                                    key: ValueKey(item.id),
                                    item: item,
                                    isCurrent: i == index,
                                    controlsVisible: _controlsVisible,
                                    onTap: _toggleControls,
                                    bottomInset:
                                        _barsPadding.bottom + _actionBarHeight,
                                  )
                                : ZoomableImage(
                                    key: ValueKey(item.id),
                                    item: item,
                                    onTap: _toggleControls,
                                    onZoomChanged: (zoomed) => setState(
                                      () => _zoomedId = zoomed ? item.id : null,
                                    ),
                                  );
                          },
                        ),
                      ),
                      // Pinned to the top with its own height: a full-screen
                      // overlay would swallow page swipes and video controls.
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: _FadesWithPull(
                          pull: _pull,
                          child: IgnorePointer(
                            ignoring: !_controlsVisible,
                            child: AnimatedOpacity(
                              opacity: _controlsVisible ? 1 : 0,
                              duration: AppMotion.of(
                                context,
                                AppMotion.standard,
                              ),
                              child: _TopBar(
                                item: items[index],
                                onScan: fromTrash
                                    ? null
                                    : () => _scanDocument(items[index]),
                              ),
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

/// Each side of [a] or [b], whichever is larger.
EdgeInsets _larger(EdgeInsets a, EdgeInsets b) => EdgeInsets.fromLTRB(
  a.left > b.left ? a.left : b.left,
  a.top > b.top ? a.top : b.top,
  a.right > b.right ? a.right : b.right,
  a.bottom > b.bottom ? a.bottom : b.bottom,
);

/// How far [pull] is, from 0 to a whole screen height.
double _pullProgress(BuildContext context, double pull) =>
    (pull / MediaQuery.sizeOf(context).height).clamp(0.0, 1.0);

/// The pages of the viewer: a vertical drag moves and shrinks them.
///
/// The drag is only listened to when [enabled]. It competes with the page
/// view's horizontal drag and the photo's zoom in the gesture arena: the
/// direction of the finger picks the page view or the pull, a second finger
/// picks the zoom.
class _Pullable extends StatelessWidget {
  const _Pullable({
    required this.pull,
    required this.enabled,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.child,
  });

  final ValueListenable<double> pull;
  final bool enabled;
  final GestureDragStartCallback onStart;
  final GestureDragUpdateCallback onUpdate;
  final GestureDragEndCallback onEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const ValueKey('viewer-pull'),
    onVerticalDragStart: enabled ? onStart : null,
    onVerticalDragUpdate: enabled ? onUpdate : null,
    onVerticalDragEnd: enabled ? onEnd : null,
    child: ValueListenableBuilder<double>(
      valueListenable: pull,
      child: child,
      builder: (context, value, child) {
        final scale = 1 - _pullProgress(context, value) * 0.4;
        return Transform.translate(
          offset: Offset(0, value),
          child: Transform.scale(scale: scale, child: child),
        );
      },
    ),
  );
}

/// [child], fading out as soon as a photo is pulled down.
class _FadesWithPull extends StatelessWidget {
  const _FadesWithPull({required this.pull, required this.child});

  final ValueListenable<double> pull;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: pull,
    child: child,
    builder: (context, value, child) => Opacity(
      opacity: (1 - _pullProgress(context, value) * 8).clamp(0.0, 1.0),
      child: child,
    ),
  );
}

/// Back button, date and file name over a dark gradient. The actions are
/// in the [_ActionBar] at the bottom.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.item, required this.onScan});

  final MediaItem item;

  /// Opens the scanner; null for an item of the trash (no scan button).
  final VoidCallback? onScan;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fileName = item.fileName;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black54, Colors.transparent],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 24),
          child: Row(
            children: [
              const BackButton(color: Colors.white),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formatMediaDate(context, item.takenAt),
                      style: textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    if (fileName != null)
                      Text(
                        fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                  ],
                ),
              ),
              if (!item.isVideo && onScan != null)
                IconButton(
                  tooltip: AppLocalizations.of(context).scanAction,
                  color: Colors.white,
                  onPressed: onScan,
                  icon: const Icon(Icons.document_scanner_outlined),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Height of the [_ActionBar], above the system navigation bar.
const _actionBarHeight = 64.0;

/// Key of the row of actions, for tests to find the action bar.
@visibleForTesting
const viewerActionBarKey = Key('viewer-action-bar');

/// Key of the gradient behind the bottom block, for tests.
@visibleForTesting
const viewerGradientKey = Key('viewer-gradient');

/// The actions on the item shown, at the bottom of the screen within reach
/// of the thumb: share, favorite, edit (photos), add to album, details,
/// move to trash.
class _ActionBar extends ConsumerWidget {
  const _ActionBar({
    required this.item,
    required this.onEdit,
    this.trash,
    this.onRestore,
    this.onDeleteForever,
  });

  final MediaItem item;
  final VoidCallback onEdit;

  /// The trash entry of [item] when the viewer was opened from the Trash:
  /// the bar then offers Restore and Delete for good instead of share, edit
  /// and move to trash.
  final TrashedItem? trash;
  final VoidCallback? onRestore;
  final VoidCallback? onDeleteForever;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final inTrash = onRestore != null;
    return SafeArea(
      top: false,
      child: SizedBox(
        key: viewerActionBarKey,
        height: _actionBarHeight,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            if (!inTrash)
              IconButton(
                tooltip: l10n.actionShare,
                color: Colors.white,
                onPressed: () => shareWithOptions(context, ref, [item]),
                icon: const Icon(Icons.share_rounded),
              ),
            IconButton(
              tooltip: item.isFavorite
                  ? l10n.actionUnfavorite
                  : l10n.actionFavorite,
              color: Colors.white,
              onPressed: () => toggleFavorite(context, ref, [item]),
              icon: Icon(
                item.isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
              ),
            ),
            if (!item.isVideo && !inTrash)
              IconButton(
                tooltip: l10n.actionEdit,
                color: Colors.white,
                onPressed: onEdit,
                icon: const Icon(Icons.tune_rounded),
              ),
            IconButton(
              tooltip: l10n.actionAddToAlbum,
              color: Colors.white,
              onPressed: () => addToAlbum(context, ref, [item]),
              icon: const Icon(Icons.library_add_outlined),
            ),
            IconButton(
              tooltip: l10n.actionInfo,
              color: Colors.white,
              onPressed: () => showInfoPanel(
                context,
                item,
                daysLeft: trash?.daysLeft(DateTime.now()),
              ),
              icon: const Icon(Icons.info_outline_rounded),
            ),
            if (inTrash) ...[
              IconButton(
                tooltip: l10n.actionRestore,
                color: Colors.white,
                onPressed: onRestore,
                icon: const Icon(Icons.restore_rounded),
              ),
              IconButton(
                tooltip: l10n.actionDeleteForever,
                color: Colors.white,
                onPressed: onDeleteForever,
                icon: const Icon(Icons.delete_forever_rounded),
              ),
            ] else
              IconButton(
                tooltip: l10n.actionTrash,
                color: Colors.white,
                onPressed: () => trashWithUndo(context, ref, [item]),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
