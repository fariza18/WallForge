import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'movie_options.dart';

class MovieTransport extends StatelessWidget {
  const MovieTransport({
    super.key,
    required this.player,
    required this.onExternal,
    required this.onPlaylist,
    required this.skip,
  });

  final Player player;
  final VoidCallback onExternal;
  final VoidCallback onPlaylist;
  final ValueChanged<int> skip;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final width = ((bounds.maxWidth - 52) / 6).clamp(0.0, 48.0);
      final gap = ((bounds.maxWidth - 52 - width * 6) / 4).clamp(0.0, 28.0);
      return Row(
        children: [
          SizedBox(
            width: width * 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: '用其他播放器打开',
                color: Colors.white,
                onPressed: onExternal,
                icon: const Icon(Icons.open_in_new_rounded, size: 22),
              ),
            ),
          ),
          const Spacer(),
          SizedBox(width: width, child: jumpButton(-10)),
          SizedBox(width: gap),
          IconButton.filled(
            tooltip: player.state.playing ? '暂停' : '播放',
            onPressed: player.playOrPause,
            iconSize: 32,
            padding: const EdgeInsets.all(10),
            icon: Icon(
              player.state.playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
            ),
          ),
          SizedBox(width: gap),
          SizedBox(width: width, child: jumpButton(15)),
          const Spacer(),
          StreamBuilder<double>(
            stream: player.stream.rate,
            initialData: player.state.rate,
            builder: (context, snapshot) => MovieOptions<double>(
              tooltip: '播放速度',
              value: snapshot.requireData,
              onSelected: player.setRate,
              options: {
                for (final rate in const [1.0, 1.5, 2.0, 3.0])
                  rate: rateLabel(rate),
              },
              child: SizedBox(
                width: width,
                height: 48,
                child: Center(
                  child: FittedBox(
                    child: Text(
                      rateLabel(snapshot.requireData),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: snapshot.data == 1
                            ? Colors.white
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: width,
            child: IconButton(
              tooltip: '视频列表',
              color: Colors.white,
              onPressed: onPlaylist,
              icon: const Icon(Icons.playlist_play_rounded, size: 28),
            ),
          ),
        ],
      );
    },
  );

  String rateLabel(double rate) =>
      '${rate.toStringAsFixed(rate == 1.5 ? 1 : 0)}×';

  Widget jumpButton(int seconds) => IconButton(
    tooltip: seconds < 0 ? '回退 ${-seconds} 秒' : '前进 $seconds 秒',
    color: Colors.white,
    onPressed: () => skip(seconds),
    icon: Stack(
      alignment: Alignment.center,
      children: [
        Transform.flip(
          flipX: seconds > 0,
          child: const Icon(Icons.replay_rounded, size: 32),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${seconds.abs()}',
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
