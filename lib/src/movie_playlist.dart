import 'package:material_ui/material_ui.dart';

import 'models/workshop_item.dart';
import 'services/bridge.dart';
import 'theme.dart';
import 'video_cover.dart';

Future<Map?> showMoviePlaylist(BuildContext context, String currentPath) {
  final theme = wallForgeTheme(Brightness.dark);
  late final videos = library().then(
    (rows) => VideoCovers([
      for (final row in rows)
        if ((row['type'] ?? 'video') == 'video') row,
    ]),
  );
  return showGeneralDialog<Map>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭视频列表',
    barrierColor: Colors.black12,
    transitionDuration: const Duration(milliseconds: 230),
    pageBuilder: (context, animation, _) {
      final size = MediaQuery.sizeOf(context);
      final side = size.width > size.height;
      const span = .9;
      // Consume the screen cutout before positioning the panel, not inside each ListTile.
      final panel = SafeArea(
        top: side,
        bottom: side,
        minimum: side
            ? const EdgeInsets.fromLTRB(0, 10, 10, 10)
            : const EdgeInsets.symmetric(horizontal: 10),
        child: Align(
          alignment: side ? Alignment.centerRight : Alignment.bottomCenter,
          child: SlideTransition(
            position: Tween(
              begin: side ? const Offset(1, 0) : const Offset(0, 1),
              end: Offset.zero,
            ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
            child: Material(
              color: Colors.black,
              borderRadius: side
                  ? BorderRadius.circular(18)
                  : const BorderRadius.vertical(top: Radius.circular(22)),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: side
                    ? (size.width * .32).clamp(234.0, 304.0)
                    : size.width * span,
                height: side ? size.height * span : size.height * .62,
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      Padding(
                        padding: side
                            ? const EdgeInsets.only(left: 14, right: 2)
                            : const EdgeInsets.fromLTRB(16, 6, 8, 4),
                        child: const Row(
                          children: [
                            Expanded(
                              child: Text(
                                '视频列表',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            CloseButton(),
                          ],
                        ),
                      ),
                      Expanded(
                        child: FutureBuilder(
                          future: videos,
                          builder: (context, result) {
                            if (result.hasError) {
                              return const Center(child: Text('无法读取本地库，请稍后重试'));
                            }
                            if (!result.hasData) {
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            }
                            if (result.requireData.rows.isEmpty) {
                              return const Center(child: Text('本地库暂无视频'));
                            }
                            return _VideoList(
                              result.requireData,
                              currentPath,
                              compact: side,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return Theme(data: theme, child: panel);
    },
  );
}

class _VideoList extends StatefulWidget {
  const _VideoList(this.covers, this.currentPath, {required this.compact});
  final VideoCovers covers;
  final String currentPath;
  final bool compact;

  @override
  State<_VideoList> createState() => _VideoListState();
}

class _VideoListState extends State<_VideoList> {
  // Keep the same row at the scroll offset when the open panel rotates.
  static const extent = 64.0;
  late final current = widget.covers.rows.indexWhere(
    (row) => row['path'] == widget.currentPath,
  );
  late final scroll = ScrollController(
    initialScrollOffset: current > 0 ? (current - 1) * extent : 0,
  );
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final compact = widget.compact;
    return ListView.builder(
      controller: scroll,
      itemExtent: extent,
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8),
      itemCount: widget.covers.rows.length,
      itemBuilder: (context, index) {
        final row = widget.covers.rows[index];
        final selected = index == current;
        return ListTile(
          dense: compact,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          horizontalTitleGap: compact ? 8 : 12,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
          selected: selected,
          selectedTileColor: colors.primaryContainer,
          leading: compact
              ? SizedBox(
                  width: 52,
                  child: FittedBox(child: VideoCover(widget.covers, index)),
                )
              : VideoCover(widget.covers, index),
          title: Text(
            row['title'],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 14 : 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(formatMB(row['size'] as int? ?? -1), maxLines: 1),
          trailing: selected
              ? const Icon(
                  Icons.equalizer_rounded,
                  size: 18,
                  semanticLabel: '当前视频',
                )
              : null,
          onTap: () => Navigator.pop(context, row),
        );
      },
    );
  }
}
