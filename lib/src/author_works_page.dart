import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import 'cover.dart';
import 'layout_settings.dart';
import 'models/workshop_item.dart';
import 'services/workshop_repository.dart';

class AuthorWorksPage extends StatefulWidget {
  const AuthorWorksPage({
    super.key,
    required this.authorId,
    required this.authorName,
    required this.repo,
    required this.openItem,
  });

  final String authorId;
  final String authorName;
  final WorkshopRepository repo;
  final ValueChanged<WorkshopItem> openItem;

  @override
  State<AuthorWorksPage> createState() => _AuthorWorksPageState();
}

class _AuthorWorksPageState extends State<AuthorWorksPage> {
  final scroll = ScrollController();
  final items = <WorkshopItem>[];
  CancelToken? activeToken;
  int page = 1;
  int pages = 1;
  bool continueOnWeb = false;
  bool loading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    scroll.addListener(checkMore);
    loadMore();
  }

  void checkMore() {
    if (scroll.hasClients && scroll.position.extentAfter < 500) loadMore();
  }

  Future<void> loadMore() async {
    if (loading || page > pages) return;
    final requestedPage = page;
    final continuedOnWeb = continueOnWeb;
    setState(() {
      loading = true;
      error = null;
    });
    final token = CancelToken();
    activeToken = token;
    try {
      final result = await widget.repo.authorFiles(
        widget.authorId,
        requestedPage,
        token,
        continueOnWeb: continuedOnWeb,
      );
      if (!mounted || token.isCancelled) return;
      final restartedOnWeb =
          result.incomplete && !continuedOnWeb && requestedPage > 1;
      final known = items.map((item) => item.id).toSet();
      setState(() {
        if (restartedOnWeb) {
          items.clear();
          known.clear();
        }
        items.addAll(result.items.where((item) => known.add(item.id)));
        pages = result.pages;
        continueOnWeb = result.incomplete;
        page = restartedOnWeb ? 2 : requestedPage + 1;
      });
      if (page <= pages) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) checkMore();
        });
      }
    } on Exception catch (cause) {
      if (mounted && !token.isCancelled) setState(() => error = '$cause');
    } finally {
      if (identical(activeToken, token)) activeToken = null;
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    scroll
      ..removeListener(checkMore)
      ..dispose();
    activeToken?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.authorName.isEmpty ? '作者作品' : widget.authorName),
      centerTitle: true,
    ),
    body: ValueListenableBuilder<BrowseLayoutSettings>(
      valueListenable: browseLayoutSettings,
      builder: (context, layout, _) {
        final orientation = MediaQuery.orientationOf(context);
        final columns = browseGridColumns(
          width: MediaQuery.sizeOf(context).width,
          orientation: orientation,
          portraitColumns: layout.portraitColumns,
          landscapeColumns: layout.landscapeColumns,
        );
        return CustomScrollView(
          controller: scroll,
          slivers: [
            if (items.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                sliver: SliverGrid.builder(
                  gridDelegate: WorkshopGrid(
                    items.length,
                    columns,
                    orientation == Orientation.landscape,
                    null,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) => WallpaperTile(
                    items[index],
                    key: ValueKey(items[index].id),
                    compact:
                        orientation == Orientation.portrait && columns >= 4,
                    onTap: () => widget.openItem(items[index]),
                  ),
                ),
              ),
            if (error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Text('作者作品加载失败'),
                      const SizedBox(height: 8),
                      TextButton(onPressed: loadMore, child: const Text('重试')),
                    ],
                  ),
                ),
              )
            else if (loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (items.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text('暂无可显示的作品')),
              ),
          ],
        );
      },
    ),
  );
}
