import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'movie_controls.dart';
import 'services/app_log.dart';
import 'services/bridge.dart';
import 'theme.dart';
import 'video_wallpaper_sheet.dart';

Future<bool> restoreMovieOrientation(Future<void> Function() restore) async {
  try {
    await restore().timeout(const Duration(seconds: 4));
    return true;
  } catch (_) {
    // Keep back navigation available when the platform call fails.
    return false;
  }
}

class MoviePage extends StatefulWidget {
  const MoviePage(this.movie, {super.key});
  final Map movie;
  @override
  State<MoviePage> createState() => _MovieState();
}

class _MovieState extends State<MoviePage> {
  VideoController? controller;
  StreamSubscription<String>? errors;
  StreamSubscription<Duration>? restorePosition;
  String? error;
  PlaybackMode playbackMode = PlaybackMode.standard;
  bool exiting = false;
  bool exitReady = false;
  bool orientationRestoreAttempted = false;
  bool orientationRestored = false;

  bool get inBackground => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.paused ||
    AppLifecycleState.hidden ||
    AppLifecycleState.detached => true,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    ensureMediaKitInitialized();
    unawaited(channel.invokeMethod<void>('movieFullscreen', true));
    createPlayer();
  }

  void createPlayer({PlayerState? previous}) {
    logEvent(switch (playbackMode) {
      PlaybackMode.standard => LogEvent.autoDecode,
      PlaybackMode.softwareDecode => LogEvent.softwareDecode,
      PlaybackMode.androidSurface => LogEvent.surface,
    });
    final player = Player();
    controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        vo: playbackMode == PlaybackMode.androidSurface
            ? 'mediacodec_embed'
            : null,
        hwdec: switch (playbackMode) {
          PlaybackMode.standard => 'auto-safe',
          PlaybackMode.softwareDecode => 'no',
          PlaybackMode.androidSurface => 'mediacodec',
        },
      ),
    );
    errors = player.stream.error.listen((e) {
      logEvent(LogEvent.playback, error: e);
      if (mounted && controller?.player == player && error == null) {
        setState(() => error = e);
        unawaited(player.pause());
      }
    });
    unawaited(open(player, previous));
  }

  Future<void> open(Player player, PlayerState? previous) async {
    try {
      await player.setPlaylistMode(PlaylistMode.single);
      if (!mounted || controller?.player != player || error != null) return;
      if (previous != null) {
        if (previous.position > Duration.zero) {
          restorePosition = player.stream.duration
              .where((d) => d > Duration.zero)
              .take(1)
              .listen((_) {
                if (mounted && controller?.player == player && error == null) {
                  unawaited(player.seek(previous.position));
                }
              });
        }
        await player.setRate(previous.rate);
      }
      if (mounted && controller?.player == player && error == null) {
        final path = widget.movie['path'] as String;
        await logOperation(
          LogEvent.openVideo,
          () => player.open(
            Media(
              path.startsWith('content://') ? path : Uri.file(path).toString(),
            ),
            play: !inBackground && (previous?.playing ?? true),
          ),
        );
        // Video may have received the background event before open started playback.
        if (mounted &&
            controller?.player == player &&
            inBackground &&
            player.state.playing) {
          await player.pause();
        }
      }
    } catch (e) {
      if (mounted && controller?.player == player) {
        setState(() => error = '$e');
      }
    }
  }

  Future<void> changePlaybackMode(PlaybackMode mode) async {
    final previous = controller;
    if (!mounted || previous == null) return;
    final state = previous.player.state;
    final resume = error == null && state.duration > Duration.zero
        ? state
        : null;
    setState(() => controller = null);
    await restorePosition?.cancel();
    await errors?.cancel();
    await previous.player.dispose();
    if (!mounted) return;
    setState(() {
      playbackMode = mode;
      error = null;
      createPlayer(previous: resume);
    });
  }

  Future<void> exitMovie() async {
    if (exiting) return;
    setState(() => exiting = true);
    final restored = await restoreMovieOrientation(
      () => channel.invokeMethod<void>('movieFullscreen', false),
    );
    if (!mounted) return;
    orientationRestoreAttempted = true;
    setState(() {
      orientationRestored = restored;
      exitReady = true;
    });
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    if (!orientationRestoreAttempted) {
      unawaited(channel.invokeMethod<void>('movieFullscreen', false));
    }
    restorePosition?.cancel();
    if (controller != null) {
      errors?.cancel();
      controller!.player.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = controller;
    void external() =>
        command(context, 'playExternal', {'path': widget.movie['path']});
    final header = MovieHeader(
      title: widget.movie['title'] as String,
      resolution: widget.movie['resolution'] as String?,
      mode: playbackMode,
      onMode: active == null ? null : changePlaybackMode,
      onWallpaper: () => showVideoWallpaperSheet(context, widget.movie),
    );
    final guardAtPage = active == null || error != null;
    return PopScope(
      canPop: exitReady || !guardAtPage,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && guardAtPage) unawaited(exitMovie());
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBars(Brightness.dark)
            .copyWith(systemNavigationBarColor: Colors.transparent),
        child: Theme(
          data: wallForgeTheme(),
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              fit: StackFit.expand,
              children: [
                if (active != null && error == null) ...[
                  Video(
                    key: ObjectKey(active),
                    controller: active,
                    fit: BoxFit.contain,
                    controls: NoVideoControls,
                  ),
                  MovieControls(
                    key: ObjectKey(active.player),
                    player: active.player,
                    header: header,
                    onExternal: external,
                    onExit: () => unawaited(exitMovie()),
                    exitReady: exitReady,
                  ),
                ] else
                  SafeArea(
                    child: Column(
                      children: [
                        header,
                        Expanded(
                          child: Center(
                            child: active == null
                                ? const CircularProgressIndicator()
                                : SingleChildScrollView(
                                    padding: const EdgeInsets.all(20),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '无法播放此视频\n$error',
                                          textAlign: TextAlign.center,
                                        ),
                                        const SizedBox(height: 16),
                                        FilledButton.icon(
                                          onPressed: () => changePlaybackMode(
                                            PlaybackMode.softwareDecode,
                                          ),
                                          icon: const Icon(
                                            Icons.memory_rounded,
                                          ),
                                          label: const Text('用软件解码重试'),
                                        ),
                                        TextButton(
                                          onPressed: external,
                                          child: const Text('用其他播放器打开'),
                                        ),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                      ],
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
