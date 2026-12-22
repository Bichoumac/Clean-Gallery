import 'dart:async';

import 'package:clean_gallery/core/database/swipe_repository.dart';
import 'package:clean_gallery/core/media/media_actions.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/features/swipe/swipe_source.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'swipe_session.g.dart';

/// One decision of a swipe session.
typedef SwipeDecision = ({MediaItem item, SwipeAction action});

/// State of a swipe session: the cards left and the decisions taken.
@immutable
final class SwipeSessionState {
  /// Creates a state.
  const SwipeSessionState({
    required this.remaining,
    required this.decisions,
    this.returned,
  });

  /// Cards still to sort, the current one first.
  final List<MediaItem> remaining;

  /// Decisions taken, oldest first, including those of earlier visits.
  final List<SwipeDecision> decisions;

  /// The decision just undone: its card is back on top and comes back
  /// from the side it left.
  final SwipeDecision? returned;

  /// Card shown, or `null` once every card is sorted.
  MediaItem? get current => remaining.isEmpty ? null : remaining.first;

  /// Cards sorted so far.
  int get done => decisions.length;

  /// Cards of the session, sorted or not.
  int get total => decisions.length + remaining.length;

  /// Whether every card is sorted.
  bool get finished => remaining.isEmpty;

  /// Decisions of [action].
  List<MediaItem> decided(SwipeAction action) => [
    for (final decision in decisions)
      if (decision.action == action) decision.item,
  ];
}

/// A swipe session on [SwipeSource]: left trashes, right keeps, the heart
/// keeps as a favorite, and **Undo** takes back the last decision, as many
/// times as needed.
///
/// Decisions are saved in `swipe_history` as they are taken, so leaving
/// and coming back resumes the session. Trashing goes through the trash
/// chosen in Settings (the app's or Android's), so undoing restores the
/// item. With Android's trash the item leaves the index, which deletes its
/// history row: undo removes the row of its own card, never another's. See `docs/features/swipe.md`.
@riverpod
class SwipeSession extends _$SwipeSession {
  /// Database writes, one after the other: an undo right after a swipe
  /// must remove that swipe, not the one before.
  Future<void> _writes = Future.value();

  late SwipeRepository _repository;

  /// Number of the next decision: above every one saved, also when a
  /// decision in the middle was taken back.
  int _nextOrder = 0;

  @override
  Future<SwipeSessionState> build(SwipeSource source) async {
    final index = ref.read(mediaIndexRepositoryProvider);
    final selection = ref.read(swipeSelectionProvider(source));
    _repository = ref.read(swipeRepositoryProvider);
    final rows = await _repository.decisions(source.key);
    _nextOrder = await _repository.nextOrder(source.key);
    final trashed = await ref.read(trashRepositoryProvider).trashedIds();
    final decidedIds = {for (final row in rows) '${row.assetId}'};
    final items = await index.load(selection);
    final decidedItems = rows.isEmpty
        ? const <String, MediaItem>{}
        : {
            for (final item in await index.load(
              MediaSelection(ids: decidedIds.toList()),
            ))
              item.id: item,
          };
    return SwipeSessionState(
      remaining: [
        for (final item in items)
          if (!decidedIds.contains(item.id) && !trashed.contains(item.id)) item,
      ],
      decisions: [
        for (final row in rows)
          if (decidedItems['${row.assetId}'] case final item?)
            (item: item, action: row.action),
      ],
    );
  }

  /// Applies [action] to the current card and shows the next one.
  ///
  /// Returns `false` when the user declined to add a favorite in the
  /// system prompt; the card is kept anyway.
  Future<bool> decide(SwipeAction action) async {
    final session = state.value;
    final item = session?.current;
    if (session == null || item == null) return true;
    // Read before any wait: the screen can close meanwhile, and what was
    // decided must still be done.
    final repository = _repository;
    final actions = ref.read(mediaActionsProvider);
    final order = _nextOrder++;
    state = AsyncData(
      SwipeSessionState(
        remaining: session.remaining.sublist(1),
        decisions: [...session.decisions, (item: item, action: action)],
      ),
    );
    await _write(
      () => repository.record(
        source.key,
        order: order,
        assetId: int.parse(item.id),
        action: action,
      ),
    );
    switch (action) {
      case SwipeAction.keep:
        return true;
      case SwipeAction.trash:
        final token = await actions.trash([item]);
        if (token.isNotEmpty) {
          _tokens[item.id] = token;
          return true;
        }
        // Android's trash was declined: the card comes back.
        await _takeBack(item.id);
        return false;
      case SwipeAction.favorite:
        if (item.isFavorite) return true;
        try {
          return await actions.setFavorite([item], favorite: true);
        } on PlatformException {
          return false;
        }
    }
  }

  /// Takes back the last decision: its card comes back on top, a trashed
  /// item is restored and a new favorite is unmarked.
  ///
  /// Returns `false`, changing nothing, when the item is in Android's trash
  /// and Android declined to take it out.
  Future<bool> undo() {
    final last = state.value?.decisions.lastOrNull;
    final system = last != null && _tokenOf(last)?.destination == _android;
    // Android asks before it takes an item out: a second tap while that
    // question is open would ask twice. The app's trash needs no guard, a
    // quick second Undo takes back the decision before.
    if (!system) return _undo();
    return _guardedUndo();
  }

  Future<bool> _guardedUndo() async {
    if (_undoing) return true;
    _undoing = true;
    try {
      return await _undo();
    } finally {
      _undoing = false;
    }
  }

  bool _undoing = false;

  static const TrashDestination _android = TrashDestination.system;

  /// What each trashed card of this session went to, by item id: the token
  /// that undoes that decision.
  final _tokens = <String, TrashToken>{};

  /// The token of a trash [decision], or `null` for another action. A
  /// decision without a token (resumed from an earlier visit) went to the
  /// app trash.
  TrashToken? _tokenOf(SwipeDecision decision) =>
      decision.action == SwipeAction.trash
      ? _tokens[decision.item.id] ??
            TrashToken(
              destination: TrashDestination.app,
              items: [decision.item],
            )
      : null;

  Future<bool> _undo() async {
    final decisions = state.value?.decisions;
    if (decisions == null || decisions.isEmpty) return true;
    final actions = ref.read(mediaActionsProvider);
    final next = decisions.last;
    final token = _tokenOf(next);
    final inSystem = token?.destination == _android;
    // Android asks first: the card comes back only once it accepted.
    if (inSystem && !await actions.restore(token!)) return false;
    final last = await _takeBack(next.item.id);
    if (last == null) return true;
    switch (last.action) {
      case SwipeAction.keep:
        break;
      case SwipeAction.trash:
        if (!inSystem) await actions.restore(_tokenOf(last)!);
        _tokens.remove(last.item.id);
      case SwipeAction.favorite:
        if (!last.item.isFavorite) {
          try {
            await actions.setFavorite([last.item], favorite: false);
          } on PlatformException {
            // The heart stays; nothing else to undo.
          }
        }
    }
    return true;
  }

  /// Brings the card of item [id] back on top and forgets the decision on
  /// it; returns it, or `null` when there is none. Not simply the last one:
  /// the user may have sorted other cards while Android's prompt was open.
  Future<SwipeDecision?> _takeBack(String id) async {
    final repository = _repository;
    final session = ref.mounted ? state.value : null;
    final taken = session?.decisions.where((d) => d.item.id == id).lastOrNull;
    if (session != null && taken != null) {
      state = AsyncData(
        SwipeSessionState(
          remaining: [taken.item, ...session.remaining],
          decisions: [
            for (final decision in session.decisions)
              if (!identical(decision, taken) && decision != taken) decision,
          ],
          returned: taken,
        ),
      );
    }
    await _write(() => repository.removeAsset(source.key, int.parse(id)));
    return taken;
  }

  /// Forgets the decisions of this session and starts it again with the
  /// items still in the library. Trashed items stay in the trash.
  Future<void> restart() async {
    await _write(() => _repository.clear(source.key));
    if (ref.mounted) ref.invalidateSelf();
  }

  Future<void> _write(Future<void> Function() write) {
    final next = _writes.then((_) => write());
    // A failed write must not block the next ones.
    _writes = next.catchError((Object _) {});
    return next.whenComplete(() {
      if (ref.mounted) ref.invalidate(swipeProgressProvider);
    });
  }
}
