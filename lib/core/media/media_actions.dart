import 'package:clean_gallery/core/media/media_index.dart';
import 'package:clean_gallery/core/media/media_providers.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/core/settings/settings_controller.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/domain/trashed_item.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'media_actions.g.dart';

/// Actions on media shared by the grid, the viewer and the trash.
///
/// Every delete goes through a trash first (the app's or Android's, as set
/// in Settings; `MediaActions.trash`); only a trash deletes for good
/// (`MediaActions.deleteForever`).
@Riverpod(keepAlive: true)
MediaActions mediaActions(Ref ref) => MediaActions(ref);

/// What a call of [MediaActions.trash] moved, and to which trash: the token
/// that undoes it ([MediaActions.undoTrash]).
@immutable
final class TrashToken {
  /// Creates the token of [items] moved to [destination].
  const TrashToken({required this.destination, required this.items});

  /// An empty token: nothing moved.
  const TrashToken.none()
    : destination = TrashDestination.app,
      items = const [];

  /// The trash the items went to.
  final TrashDestination destination;

  /// The items that were moved.
  final List<MediaItem> items;

  /// Ids of [items].
  List<String> get ids => [for (final item in items) item.id];

  /// Whether nothing was moved (Android's trash was declined).
  bool get isEmpty => items.isEmpty;

  /// Whether something was moved.
  bool get isNotEmpty => items.isNotEmpty;

  /// How many items were moved.
  int get length => items.length;
}

/// See [mediaActions].
final class MediaActions {
  /// Creates the actions; [_ref] reads services and refreshes lists.
  MediaActions(this._ref);

  final Ref _ref;

  /// The system request in progress, and those waiting for it.
  Future<void> _requests = Future.value();

  /// Sends [request] to Android once the requests before it are answered:
  /// it shows one prompt at a time and refuses a second one ("busy"), which
  /// looked like the user declining.
  Future<bool> _oneByOne(Future<bool> Function() request) {
    final next = _requests.then((_) => request());
    // A failed request must not block the next ones.
    _requests = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// Most items sent to Android in one request. Android 16 and higher
  /// refuses more than 2000; a larger batch goes in several requests.
  static const systemRequestChunk = 1000;

  /// Moves [items] to the trash chosen in Settings and returns the token of
  /// what was moved, for [undoTrash].
  ///
  /// The app trash records them for the retention set in
  /// Settings and takes all of them. Android's trash asks the system, one
  /// request per [systemRequestChunk] items, and takes out of the library
  /// only what the user accepted: a declined or failed request stops the
  /// batch, so the token can hold fewer items than [items] (or none).
  Future<TrashToken> trash(List<MediaItem> items) async {
    final settings = _ref.read(appSettingsControllerProvider);
    if (_ref.read(trashDestinationInUseProvider) == TrashDestination.app) {
      await _ref
          .read(trashRepositoryProvider)
          .trash(items, retentionDays: settings.trashRetentionDays);
      return TrashToken(destination: TrashDestination.app, items: items);
    }
    final moved = <MediaItem>[];
    for (final chunk in _chunks(items)) {
      if (!await _systemRequest(chunk, trash: true)) break;
      moved.addAll(chunk);
    }
    if (moved.isEmpty) return const TrashToken.none();
    // Like a sync would: the index no longer lists them. Albums, groups
    // and slideshows keep their rows (no foreign key on the item).
    await _ref.read(mediaIndexRepositoryProvider).remove([
      for (final item in moved) int.parse(item.id),
    ]);
    _ref
      ..invalidate(systemTrashItemsProvider)
      ..read(mediaIndexProvider.notifier).changed();
    return TrashToken(destination: TrashDestination.system, items: moved);
  }

  /// Takes back what [token] moved, from the trash it went to. Returns
  /// `false` when the user declined Android's request.
  Future<bool> restore(TrashToken token) async =>
      await undoTrash(token) == token.length;

  /// Like [restore], and returns how many items came back: fewer than the
  /// token holds when a request to Android was declined (the batch stops
  /// there).
  Future<int> undoTrash(TrashToken token) async {
    if (token.isEmpty) return 0;
    if (token.destination == TrashDestination.app) {
      await _ref.read(trashRepositoryProvider).restore(token.ids);
      return token.length;
    }
    return (await _restoreFromSystem(token.items)).length;
  }

  /// Restores trash [entries] of either trash (the Trash screen and the
  /// viewer opened from it). Returns how many came back.
  Future<int> restoreEntries(List<TrashedItem> entries) async {
    final app = [
      for (final entry in entries)
        if (!entry.inSystemTrash) entry.item.id,
    ];
    final trash = _ref.read(trashRepositoryProvider);
    if (app.isNotEmpty) await trash.restore(app);
    final system = [
      for (final entry in entries)
        if (entry.inSystemTrash) entry.item,
    ];
    final back = system.isEmpty
        ? const <MediaItem>[]
        : await _restoreFromSystem(system);
    // In both trashes: out of the app's too, or it would stay hidden.
    if (back.isNotEmpty) await trash.restore([for (final i in back) i.id]);
    return app.length + back.length;
  }

  /// Takes [items] out of Android's trash, then syncs so the library lists
  /// them again (as new rows). Returns the items that came back.
  Future<List<MediaItem>> _restoreFromSystem(List<MediaItem> items) async {
    final back = <MediaItem>[];
    for (final chunk in _chunks(items)) {
      if (!await _systemRequest(chunk, trash: false)) break;
      back.addAll(chunk);
    }
    if (back.isEmpty) return back;
    await _ref.read(mediaIndexProvider.notifier).sync();
    _ref.invalidate(systemTrashItemsProvider);
    return back;
  }

  /// One trash or restore request; `false` when declined or failed.
  Future<bool> _systemRequest(
    List<MediaItem> chunk, {
    required bool trash,
  }) async {
    try {
      final bridge = _ref.read(platformBridgeProvider);
      return await _oneByOne(() => bridge.trashMedia(chunk, trash: trash));
    } on PlatformException {
      return false;
    }
  }

  static Iterable<List<MediaItem>> _chunks(List<MediaItem> items) sync* {
    for (var i = 0; i < items.length; i += systemRequestChunk) {
      yield items.sublist(i, (i + systemRequestChunk).clamp(0, items.length));
    }
  }

  /// Marks [items] as favorites, or not, in the system gallery. Returns
  /// `false` when the user declined the system prompt.
  ///
  /// The heart switches at once (optimistic update) and switches back if
  /// the request is declined or fails; lists are not reloaded. A large batch
  /// goes in several requests, and a declined one stops it.
  Future<bool> setFavorite(
    List<MediaItem> items, {
    required bool favorite,
  }) async {
    final bridge = _ref.read(platformBridgeProvider);
    final index = _ref.read(mediaIndexRepositoryProvider);
    final waiting = {for (final item in items) item.id};
    final overrides = _ref.read(favoriteOverridesProvider.notifier)
      ..set([...waiting], favorite: favorite);
    try {
      for (final chunk in _chunks(items)) {
        if (!await _oneByOne(
          () => bridge.setFavorite(chunk, favorite: favorite),
        )) {
          break;
        }
        final ids = [for (final item in chunk) item.id];
        await index.setFavorite(ids, favorite: favorite);
        waiting.removeAll(ids);
      }
    } finally {
      if (waiting.isNotEmpty) overrides.clear([...waiting]);
      if (waiting.length < items.length) {
        // The Favorites album and its count change; reload only those.
        _ref
          ..invalidate(mediaCountProvider)
          ..invalidate(albumCoverProvider)
          ..invalidate(
            mediaListProvider(
              _ref.read(viewSelectionProvider(MediaSelection.favorites)),
            ),
          );
      }
    }
    return waiting.isEmpty;
  }

  /// Deletes [items] from the device for good and forgets them in the
  /// trash. Returns `false` when the user declined the system prompt.
  Future<bool> deleteForever(List<MediaItem> items) async =>
      await deleteItems(items) == items.length;

  /// Like [deleteForever], and returns how many items were deleted: fewer
  /// than [items] when a request of the batch was declined or failed (the
  /// batch stops there; the chunks already deleted are forgotten).
  Future<int> deleteItems(List<MediaItem> items) async {
    final bridge = _ref.read(platformBridgeProvider);
    // One request per chunk: Android 16 refuses more than 2000 items.
    final gone = <MediaItem>[];
    for (final chunk in _chunks(items)) {
      var done = false;
      try {
        done = await _oneByOne(() => bridge.deletePermanently(chunk));
      } on PlatformException {
        // The system call failed: same as a declined prompt.
      }
      if (!done) break;
      gone.addAll(chunk);
    }
    if (gone.isNotEmpty) {
      final ids = [for (final item in gone) item.id];
      // Hidden first, so they never reappear when their trash entries go.
      _ref.read(deletedIdsProvider.notifier).add(ids);
      await _ref.read(trashRepositoryProvider).forget(ids);
      await _ref.read(userAlbumRepositoryProvider).forget(ids);
      await _ref.read(manualGroupRepositoryProvider).forget(ids);
      await _ref.read(slideshowRepositoryProvider).forget(ids);
      _ref
        ..invalidate(systemTrashItemsProvider)
        ..read(mediaIndexProvider.notifier).changed();
    }
    return gone.length;
  }

  /// Opens the system share sheet for [items].
  Future<void> share(List<MediaItem> items, {required bool removeLocation}) =>
      _ref
          .read(platformBridgeProvider)
          .share(items, removeLocation: removeLocation);
}

/// Moves [items] to the trash chosen in Settings and shows a snackbar to
/// undo it.
///
/// With Android's trash the system asks first: items the user declined
/// stay where they are, and the snackbar says so.
Future<void> trashWithUndo(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
) async {
  if (items.isEmpty) return;
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final actions = ref.read(mediaActionsProvider);
  final token = await actions.trash(items);
  if (token.isEmpty) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.trashDeclined)));
    return;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // With an action, it would stay until closed.
        persist: false,
        content: Text(
          token.length == items.length
              ? l10n.trashedSnack(token.length)
              : l10n.trashedPartialSnack(token.length, items.length),
        ),
        action: SnackBarAction(
          label: l10n.actionUndo,
          onPressed: () async {
            final back = await actions.undoTrash(token);
            if (back < token.length) {
              // Android declined (some or all): the rest is still in its
              // trash.
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(
                      back == 0
                          ? l10n.trashRestoreDeclined
                          : l10n.restoredPartialSnack(back, token.length),
                    ),
                  ),
                );
            }
          },
        ),
      ),
    );
}

/// Toggles the favorite state of [items]: removes them from favorites when
/// all already are, adds them otherwise. Tells the user if they declined.
Future<void> toggleFavorite(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
) async {
  if (items.isEmpty) return;
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final favorite = !items.every((i) => i.isFavorite);
  try {
    final done = await ref
        .read(mediaActionsProvider)
        .setFavorite(items, favorite: favorite);
    if (!done) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.favoriteDeclined)));
    }
  } on PlatformException {
    messenger.showSnackBar(SnackBar(content: Text(l10n.favoriteDeclined)));
  }
}

/// Asks how to share [items] (with or without location), then opens the
/// system share sheet.
Future<void> shareWithOptions(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
) async {
  if (items.isEmpty) return;
  final removeLocation = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => _ShareSheet(
      items: items,
      removeLocationByDefault: ref
          .read(appSettingsControllerProvider)
          .removeGpsOnShare,
    ),
  );
  if (removeLocation == null || !context.mounted) return;
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref
        .read(mediaActionsProvider)
        .share(items, removeLocation: removeLocation);
  } on PlatformException {
    messenger.showSnackBar(SnackBar(content: Text(l10n.shareFailed)));
  }
}

/// Share options: the location switch (default from Settings) and a
/// warning when videos cannot be stripped.
class _ShareSheet extends StatefulWidget {
  const _ShareSheet({
    required this.items,
    required this.removeLocationByDefault,
  });

  final List<MediaItem> items;
  final bool removeLocationByDefault;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  late bool _removeLocation = widget.removeLocationByDefault;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final hasVideos = widget.items.any((i) => i.isVideo);
    return SafeArea(
      // Scrolls when it does not fit (landscape, large text).
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.shareTitle(widget.items.length),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.shareRemoveLocation),
              subtitle: Text(l10n.shareRemoveLocationHelp),
              value: _removeLocation,
              onChanged: (value) => setState(() => _removeLocation = value),
            ),
            if (hasVideos && _removeLocation)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  l10n.shareVideoLocationWarning,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(_removeLocation),
                icon: const Icon(Icons.share_rounded),
                label: Text(l10n.shareButton),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
