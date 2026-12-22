import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'cover.dart';
import 'downloads.dart';
import 'filters.dart';
import 'library_page.dart';
export 'library_page.dart' show LibraryPage;
import 'movie_page.dart';
import 'theme.dart';
import 'scene_wallpaper_sheet.dart';
import 'video_cover.dart';
import 'web_wallpaper_sheet.dart';
import 'models/workshop_item.dart';
import 'services/workshop_repository.dart';
import 'services/bridge.dart';

Future<List<Map>> library() async =>
    (await channel.invokeListMethod<Map>('library'))!;
void play(BuildContext context, Map movie) => Navigator.push(
  context,
  MaterialPageRoute(builder: (_) => MoviePage(movie)),
);

void showDownloads(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute(builder: (_) => const LibraryPage()),
);

class Details extends StatefulWidget {
  const Details(this.item, this.repo, {super.key});
  final WorkshopItem item;
  final WorkshopRepository repo;
  @override
  State<Details> createState() => _DetailsState();
}

class _DetailsState extends State<Details> {
  final token = CancelToken();
  late final item = widget.item;
  late final description = widget.repo.description(item.id, token);
  late final author =
      item.creator == item.creatorId && item.creatorId.isNotEmpty
      ? widget.repo.author(item.creatorId)
      : null;
  Map? local;
  bool preparing = false;
  @override
  void initState() {
    super.initState();
    libraryRevision.addListener(check);
    check();
  }

  Future<void> check() async {
    final revision = libraryRevision.value;
    try {
      final found = (await library())
          .where((row) => row['id'] == item.id)
          .firstOrNull;
      if (mounted && revision == libraryRevision.value) {
        setState(() => local = found);
      }
    } on PlatformException {
      if (mounted && revision == libraryRevision.value) {
        setState(() => local = null);
      }
    }
  }

  Future<void> download() async {
    setState(() => preparing = true);
    try {
      await enqueueWorks(context, [item]);
    } finally {
      if (mounted) setState(() => preparing = false);
    }
  }

  @override
  void dispose() {
    libraryRevision.removeListener(check);
    token.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('作品详情'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 26),
        children: [
          if (item.previewUrl.isNotEmpty)
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).height * .48,
                ),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Material(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(22),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AnnotatedRegion<SystemUiOverlayStyle>(
                            value: systemBars(Brightness.dark),
                            child: Theme(
                              data: wallForgeTheme(Brightness.dark),
                              child: Scaffold(
                                backgroundColor: Colors.black,
                                body: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    InteractiveViewer(
                                      maxScale: 5,
                                      child: Cover(item),
                                    ),
                                    SafeArea(
                                      child: Align(
                                        alignment: Alignment.topLeft,
                                        child: Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: CloseButton(
                                            color: Colors.white,
                                            style: IconButton.styleFrom(
                                              backgroundColor: Colors.black54,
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
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CoverHero(
                            item: item,
                            borderRadius: BorderRadius.circular(22),
                            child: Cover(item, fit: BoxFit.cover),
                          ),
                          const Align(
                            alignment: Alignment.bottomRight,
                            child: Padding(
                              padding: EdgeInsets.all(12),
                              child: CircleAvatar(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                                child: Icon(
                                  Icons.open_in_full_rounded,
                                  size: 19,
                                  semanticLabel: '全屏查看封面',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 20),
          SelectableText(
            item.title,
            style: TextStyle(
              fontSize:
                  MediaQuery.orientationOf(context) == Orientation.portrait
                  ? 17
                  : 19,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (item.creator.isNotEmpty) ...[
                Icon(
                  Icons.person_outline_rounded,
                  size: 19,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: FutureBuilder<String?>(
                    future: author,
                    builder: (context, result) => SelectableText(
                      result.data ?? item.creator,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Icon(typeIcon(item.type), size: 17, color: colors.primary),
              const SizedBox(width: 5),
              Text(item.formattedSize, style: TextStyle(color: colors.primary)),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final t in item.tags.toSet())
                if (t != 'Wallpaper')
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      child: Text(
                        tagLabels[t] ?? (t == 'Approved' ? '已认证' : t),
                        style: TextStyle(fontSize: 13, color: colors.onSurface),
                      ),
                    ),
                  ),
            ],
          ),
          const Divider(height: 34),
          FutureBuilder(
            future: description,
            builder: (context, result) {
              final text = (result.data ?? '').isNotEmpty
                  ? result.data!
                  : item.description;
              if (text.isEmpty) {
                return result.connectionState == ConnectionState.waiting
                    ? const LinearProgressIndicator()
                    : const SizedBox.shrink();
              }
              return SelectableText(
                text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: colors.onSurface,
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          SelectableText(
            '工坊 ID ${item.id}${item.updatedAt == 0 ? '' : '  ·  ${DateTime.fromMillisecondsSinceEpoch(item.updatedAt * 1000).toLocal().toString().substring(0, 10)} 更新'}',
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ValueListenableBuilder(
            valueListenable: snapshot,
            builder: (context, s, _) {
              if (local != null) {
                if (local!['type'] == 'web') {
                  return FilledButton.icon(
                    onPressed: () {
                      final needsCover =
                          (local!['cover'] as String? ?? '').isEmpty &&
                          item.previewUrl.isNotEmpty;
                      showWebWallpaperSheet(
                        context,
                        local!,
                        coverFuture: needsCover
                            ? backfillCover(
                                item.id,
                                previewUrl: item.previewUrl,
                              )
                            : null,
                      );
                    },
                    icon: const Icon(Icons.language_rounded),
                    label: const Text('管理网页壁纸'),
                  );
                }
                if (local!['type'] == 'scene') {
                  return FilledButton.icon(
                    onPressed: () => showSceneWallpaperSheet(context, local!),
                    icon: const Icon(Icons.layers_outlined),
                    label: const Text('管理本地场景'),
                  );
                }
                return FilledButton.icon(
                  onPressed: () => play(context, local!),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('播放本地视频'),
                );
              }
              if (!const ['Video', 'Scene', 'Web'].contains(item.type)) {
                return const Text('暂不支持此作品类型', textAlign: TextAlign.center);
              }
              final task = downloads(s)
                  .where((row) => row['id'] == item.id)
                  .firstOrNull;
              if (task != null && task['phase'] != 'failed') {
                return FilledButton.icon(
                  onPressed: () => showDownloads(context),
                  icon: const Icon(Icons.downloading_rounded),
                  label: Text(
                    task['phase'] == 'paused'
                        ? '等待继续 · 查看下载列表'
                        : task['phase'] == 'waiting'
                        ? '已排队 · 查看下载列表'
                        : '下载中 · 查看下载列表',
                  ),
                );
              }
              final logged = canDownload(s);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (task != null) Text(task['message']),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: preparing
                        ? null
                        : logged
                        ? download
                        : () => account(context),
                    icon: Icon(logged ? Icons.download : Icons.person_outline),
                    label: Text(
                      preparing
                          ? '正在准备…'
                          : !logged
                          ? '登录 Steam 后下载'
                          : task != null
                          ? '重试下载'
                          : s['phase'] == 'running'
                          ? '加入下载列表'
                          : '下载${item.type == 'Scene' ? '场景' : item.type == 'Web' ? '网页' : '视频'} · ${item.formattedSize}',
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
