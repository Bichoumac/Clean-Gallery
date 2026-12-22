import 'dart:async';

import 'package:clean_gallery/core/brand/glass.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/settings_controller.dart';
import 'package:clean_gallery/core/theme/app_motion.dart';
import 'package:clean_gallery/core/theme/app_theme.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/domain/slideshow.dart';
import 'package:clean_gallery/features/memories/memory_providers.dart';
import 'package:clean_gallery/features/memories/reminder_planner.dart';
import 'package:clean_gallery/features/slideshow/slideshow_actions.dart';
import 'package:clean_gallery/features/slideshow/slideshow_builder.dart';
import 'package:clean_gallery/features/viewer/zoomable_image.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:clean_gallery/platform/music_player.dart';
import 'package:clean_gallery/platform/platform_bridge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

/// Duration of the crossfade between two items.
const slideshowFade = Duration(milliseconds: 900);

/// Duration of the music's fade-out at the end.
const _musicFadeOut = Duration(seconds: 2);

/// How long the controls stay after a tap while playing.
const _controlsTimeout = Duration(seconds: 3);

/// Full-screen slideshow: dark, screen kept on, photos one after another
/// with a crossfade or a slow zoom, videos muted for
/// [SlideshowOptions.maxVideoSeconds] at most, music in a loop.
///
/// A tap shows the controls: close, previous, pause, next, and *Save*
/// unless it is already a saved slideshow. At the end: replay, save or
/// close. See `docs/features/slideshow.md`.
class SlideshowScreen extends ConsumerStatefulWidget {
  /// Creates the player for [source], with [options] when given, the
  /// user's defaults otherwise.
  const SlideshowScreen({required this.source, this.options, super.key});

  /// What to play.
  final SlideshowSource source;

  /// Options chosen just before, or `null` for the defaults.
  final SlideshowOptions? options;

  @override
  ConsumerState<SlideshowScreen> createState() => _SlideshowScreenState();
}

class _SlideshowScreenState extends ConsumerState<SlideshowScreen>
    with SingleTickerProviderStateMixin {
  BuiltSlideshow? _show;
  var _index = 0;

  /// Bumped to show the current item from its start again (a replay, *Back*
  /// on the first one): a new slide, even at the same position.
  var _run = 0;
  var _paused = false;
  var _ended = false;
  var _controlsVisible = false;
  int? _savedId;
  Timer? _hideControls;

  /// Runs once per photo; when it completes, the next item comes.
  late final AnimationController _clock = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) _next();
    });

  /// Fade-out of the music at the end, cancelled by a replay.
  Timer? _fade;

  /// Read in [initState]: `ref` cannot be used in [dispose].
  late final MusicPlayer _music;
  late final PlatformBridge _bridge;

  /// Pauses when the app leaves the screen: the music would go on.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _music = ref.read(musicPlayerProvider);
    _bridge = ref.read(platformBridgeProvider);
    _lifecycle = AppLifecycleListener(
      onHide: () {
        if (!_paused && !_ended && _items.isNotEmpty) _togglePause();
      },
    );
    unawaited(_bridge.setKeepScreenOn(on: true));
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    unawaited(_load());
  }

  Future<void> _load() async {
    final options =
        widget.options ??
        ref.read(appSettingsControllerProvider).slideshowOptions;
    final show = await ref
        .read(slideshowBuilderProvider)
        .build(widget.source, options);
    if (!mounted) return;
    setState(() {
      _show = show;
      _savedId = show.savedId;
    });
    if (show.items.isEmpty) return;
    _startItem();
    await _startMusic(show.options.music);
  }

  Future<void> _startMusic(SlideshowMusic music) async {
    if (music is NoMusic) return;
    final played = await _music.play(music);
    if (!played && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).slideshowMusicUnavailable),
        ),
      );
    }
  }

  List<MediaItem> get _items => _show?.items ?? const [];

  /// Starts the clock for a photo; a video says itself when it is done.
  void _startItem() {
    _clock.stop();
    final item = _items[_index];
    if (!item.isVideo) {
      _clock
        ..duration = Duration(seconds: _show!.options.photoSeconds)
        ..value = 0;
      if (!_paused) _clock.forward();
    }
    _precacheNext();
  }

  void _precacheNext() {
    if (_index + 1 >= _items.length) return;
    final next = _items[_index + 1];
    if (next.isVideo) return;
    final source = ref.read(mediaSourceProvider);
    unawaited(
      precacheImage(
        source.preview(next, longestSide: viewerPreviewSide(context, next)),
        context,
        onError: (_, _) {},
      ),
    );
  }

  void _next() {
    if (!mounted || _ended) return;
    if (_index + 1 >= _items.length) {
      _end();
      return;
    }
    setState(() => _index++);
    _startItem();
  }

  /// [_next] once the video at [index] is over. A video fading out can end
  /// while the next item already shows: that one must not be skipped.
  VoidCallback _nextAfter(int run, int index) => () {
    if (run == _run && index == _index) _next();
  };

  void _previous() {
    if (_index == 0) {
      setState(() => _run++);
      _startItem();
      return;
    }
    setState(() {
      _index--;
      _ended = false;
    });
    _startItem();
  }

  void _end() {
    _clock.stop();
    setState(() {
      _ended = true;
      _controlsVisible = false;
    });
    final music = _music;
    const steps = 10;
    var step = 0;
    _fade?.cancel();
    _fade = Timer.periodic(_musicFadeOut ~/ steps, (timer) {
      step++;
      if (step >= steps) {
        timer.cancel();
        unawaited(music.stop());
      } else {
        unawaited(music.setVolume(1 - step / steps));
      }
    });
  }

  Future<void> _replay() async {
    _fade?.cancel();
    setState(() {
      _index = 0;
      _run++;
      _ended = false;
      _paused = false;
    });
    _startItem();
    await _startMusic(_show!.options.music);
  }

  void _togglePause() {
    final music = _music;
    setState(() => _paused = !_paused);
    if (_paused) {
      _clock.stop();
      unawaited(music.pause());
      _hideControls?.cancel();
    } else {
      if (!_items[_index].isVideo) _clock.forward();
      unawaited(music.resume());
      _scheduleHide();
    }
  }

  void _toggleControls() {
    if (_ended) return;
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _scheduleHide() {
    _hideControls?.cancel();
    if (_paused) return;
    _hideControls = Timer(_controlsTimeout, () {
      if (mounted && !_paused) setState(() => _controlsVisible = false);
    });
  }

  Future<void> _save() async {
    final show = _show;
    if (show == null) return;
    final wasPaused = _paused;
    if (!wasPaused) _togglePause();
    final id = await saveSlideshow(
      context,
      ref,
      title: show.title ?? '',
      options: show.options,
      items: show.items,
    );
    if (!mounted) return;
    if (id != null) setState(() => _savedId = id);
    if (!wasPaused && !_ended) _togglePause();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _hideControls?.cancel();
    _fade?.cancel();
    _clock.dispose();
    unawaited(_music.stop());
    unawaited(_bridge.setKeepScreenOn(on: false));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  /// The title on screen: a memory has none of its own until it is saved.
  String? _shownTitle(AppLocalizations l10n, BuiltSlideshow show) =>
      switch (widget.source) {
        MemorySlideshow(:final memory) => memoryTitle(l10n, memory),
        _ => show.title,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final show = _show;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Theme(
        data: AppTheme.dark(),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: switch (show) {
            null => const Center(
              child: CircularProgressIndicator(color: Colors.white70),
            ),
            BuiltSlideshow(:final items) when items.isEmpty => _Message(
              text: l10n.slideshowEmpty,
              onClose: () => Navigator.of(context).pop(),
            ),
            _ => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleControls,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedSwitcher(
                    duration: slideshowFade,
                    child: _Slide(
                      key: ValueKey((_run, _index)),
                      item: _items[_index],
                      options: show.options,
                      // Each photo zooms for its time and the fades around it.
                      zoomFor:
                          Duration(seconds: show.options.photoSeconds) +
                          slideshowFade * 2,
                      zoomOut: _index.isOdd,
                      paused: _paused || _ended,
                      onVideoDone: _nextAfter(_run, _index),
                    ),
                  ),
                  if (_ended)
                    _EndOverlay(
                      first: _items.first,
                      title: _shownTitle(l10n, show),
                      count: _items.length,
                      canSave: _savedId == null,
                      onReplay: () => unawaited(_replay()),
                      onSave: () => unawaited(_save()),
                      onClose: () => Navigator.of(context).pop(),
                    )
                  else
                    _Controls(
                      visible: _controlsVisible,
                      title: _shownTitle(l10n, show),
                      position: _index,
                      count: _items.length,
                      paused: _paused,
                      canSave: _savedId == null,
                      onClose: () => Navigator.of(context).pop(),
                      onPrevious: _previous,
                      onTogglePause: _togglePause,
                      onNext: _next,
                      onSave: () => unawaited(_save()),
                    ),
                ],
              ),
            ),
          },
        ),
      ),
    );
  }
}

/// One item: a photo (with its slow zoom for Ken Burns) or a muted video.
class _Slide extends ConsumerStatefulWidget {
  const _Slide({
    required this.item,
    required this.options,
    required this.zoomFor,
    required this.zoomOut,
    required this.paused,
    required this.onVideoDone,
    super.key,
  });

  final MediaItem item;
  final SlideshowOptions options;
  final Duration zoomFor;

  /// Whether the photo starts zoomed in and zooms out, for variety.
  final bool zoomOut;
  final bool paused;
  final VoidCallback onVideoDone;

  @override
  ConsumerState<_Slide> createState() => _SlideState();
}

class _SlideState extends ConsumerState<_Slide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _zoom = AnimationController(
    vsync: this,
    duration: widget.zoomFor,
  );
  VideoPlayerController? _video;
  var _videoDone = false;

  bool get _kenBurns =>
      widget.options.transition == SlideshowTransition.kenBurns;

  @override
  void initState() {
    super.initState();
    if (widget.item.isVideo) {
      unawaited(_openVideo());
    } else if (_kenBurns && !widget.paused) {
      _zoom.forward();
    }
  }

  Future<void> _openVideo() async {
    VideoPlayerController? opening;
    try {
      final uri = await ref.read(mediaSourceProvider).videoUri(widget.item);
      if (uri == null) throw StateError('No URI for ${widget.item.id}');
      final controller = opening = VideoPlayerController.contentUri(uri);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      await controller.setVolume(0);
      controller.addListener(_onVideoTick);
      setState(() => _video = controller);
      if (!widget.paused) await controller.play();
    } on Object {
      if (_video == null) unawaited(opening?.dispose());
      // Unreadable: go on with the next item.
      _finishVideo();
    }
  }

  void _onVideoTick() {
    final value = _video?.value;
    if (value == null || !value.isInitialized) return;
    const limit = Duration(seconds: SlideshowOptions.maxVideoSeconds);
    final end = value.duration < limit ? value.duration : limit;
    if (value.position >= end || value.isCompleted) _finishVideo();
  }

  void _finishVideo() {
    if (_videoDone) return;
    _videoDone = true;
    unawaited(_video?.pause());
    // After this frame: the player rebuilds with the next item.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onVideoDone());
  }

  @override
  void didUpdateWidget(_Slide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paused == widget.paused) return;
    if (widget.paused) {
      _zoom.stop();
      unawaited(_video?.pause());
    } else {
      if (_kenBurns && !widget.item.isVideo) _zoom.forward();
      if (!_videoDone) unawaited(_video?.play());
    }
  }

  @override
  void dispose() {
    _zoom.dispose();
    _video?.removeListener(_onVideoTick);
    unawaited(_video?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = ref.watch(mediaSourceProvider);
    final item = widget.item;
    final video = _video;
    if (item.isVideo) {
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: video == null
              ? Image(
                  image: source.thumbnail(item, size: 512),
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                )
              : AspectRatio(
                  aspectRatio: video.value.aspectRatio,
                  child: VideoPlayer(video),
                ),
        ),
      );
    }
    final image = Image(
      image: source.preview(
        item,
        longestSide: viewerPreviewSide(context, item),
      ),
      fit: BoxFit.contain,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) => frame == null && !sync
          ? Image(image: source.thumbnail(item, size: 256), fit: BoxFit.contain)
          : child,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return ColoredBox(
      color: Colors.black,
      child: SizedBox.expand(
        child: !_kenBurns
            ? image
            : AnimatedBuilder(
                animation: _zoom,
                builder: (context, child) {
                  final t = Curves.easeInOut.transform(_zoom.value);
                  final progress = widget.zoomOut ? 1 - t : t;
                  final scale = 1 + 0.12 * progress;
                  // A slight drift, alternating sides from one photo to the
                  // next.
                  final drift = (widget.zoomOut ? -1 : 1) * 0.03 * progress;
                  return Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..translateByDouble(
                        drift * MediaQuery.sizeOf(context).width,
                        0,
                        0,
                        1,
                      )
                      ..scaleByDouble(scale, scale, 1, 1),
                    child: child,
                  );
                },
                child: image,
              ),
      ),
    );
  }
}

/// Controls shown on a tap: close and title at the top, previous, pause
/// and next at the bottom, *Save* when it is not saved yet.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.visible,
    required this.title,
    required this.position,
    required this.count,
    required this.paused,
    required this.canSave,
    required this.onClose,
    required this.onPrevious,
    required this.onTogglePause,
    required this.onNext,
    required this.onSave,
  });

  final bool visible;
  final String? title;
  final int position;
  final int count;
  final bool paused;
  final bool canSave;
  final VoidCallback onClose;
  final VoidCallback onPrevious;
  final VoidCallback onTogglePause;
  final VoidCallback onNext;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final title = this.title ?? '';
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: AppMotion.of(context, AppMotion.standard),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x00000000), Color(0xCC000000)],
              stops: [0.5, 1],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: count == 0 ? 0 : (position + 1) / count,
                      minHeight: 3,
                      color: Colors.white,
                      backgroundColor: Colors.white30,
                    ),
                  ),
                  const SizedBox(height: 12),
                  GlassIconButton(
                    tooltip: l10n.actionClose,
                    icon: Icons.close_rounded,
                    size: 48,
                    iconSize: 22,
                    onPressed: onClose,
                  ),
                  const Spacer(),
                  Text(
                    l10n.slideshowPosition(position + 1, count),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                  if (title.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      title,
                      // A long title of a saved slideshow stays on two lines.
                      style:
                          (title.length <= 22
                                  ? theme.textTheme.displayLarge
                                  : theme.textTheme.headlineLarge)
                              ?.copyWith(color: Colors.white, height: 1.05),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      GlassIconButton(
                        tooltip: l10n.slideshowPrevious,
                        icon: Icons.skip_previous_rounded,
                        onPressed: onPrevious,
                      ),
                      const SizedBox(width: 10),
                      GlassIconButton(
                        tooltip: paused
                            ? l10n.slideshowPlay
                            : l10n.slideshowPause,
                        icon: paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        onPressed: onTogglePause,
                      ),
                      const SizedBox(width: 10),
                      GlassIconButton(
                        tooltip: l10n.slideshowNext,
                        icon: Icons.skip_next_rounded,
                        onPressed: onNext,
                      ),
                      if (canSave) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: onSave,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(l10n.actionSave),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The end of a slideshow: the first photo fading into the surface, its name,
/// and what it offers: replay, save, close.
class _EndOverlay extends ConsumerWidget {
  const _EndOverlay({
    required this.first,
    required this.title,
    required this.count,
    required this.canSave,
    required this.onReplay,
    required this.onSave,
    required this.onClose,
  });

  final MediaItem first;
  final String? title;
  final int count;
  final bool canSave;
  final VoidCallback onReplay;
  final VoidCallback onSave;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final source = ref.watch(mediaSourceProvider);
    final surface = theme.colorScheme.surface;
    return ColoredBox(
      color: surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image(
                  image: first.isVideo
                      ? source.thumbnail(first, size: 512)
                      : source.preview(
                          first,
                          longestSide: viewerPreviewSide(context, first),
                        ),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [surface.withValues(alpha: 0), surface],
                      stops: const [0.45, 1],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title ?? l10n.slideshowTitle,
                    style: theme.textTheme.displaySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.photoCount(count),
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: onReplay,
                      child: Text(l10n.slideshowReplay),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (canSave) ...[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: onSave,
                            child: Text(l10n.actionSave),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onClose,
                          child: Text(l10n.actionClose),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A message instead of the slideshow, with a close button.
class _Message extends StatelessWidget {
  const _Message({required this.text, required this.onClose});

  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(color: Colors.white70),
              ),
              const SizedBox(height: 24),
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                onPressed: onClose,
                child: Text(AppLocalizations.of(context).actionClose),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
