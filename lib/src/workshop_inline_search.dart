import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'models/workshop_item.dart';
import 'services/workshop_repository.dart';
import 'theme.dart';
import 'workshop_id.dart';
import 'workshop_inline_search_controller.dart';

enum InlineSearchKind { id, authorCandidates, authorWorks }

bool isSteamId64(String text) {
  if (!RegExp(r'^\d{17}$').hasMatch(text)) return false;
  final value = int.tryParse(text);
  return value != null && value >= 76561197960265728;
}

class InlineSearchLoadingSliver extends StatelessWidget {
  const InlineSearchLoadingSliver({
    super.key,
    required this.message,
    required this.onBack,
  });

  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('返回'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class InlineSearchErrorSliver extends StatelessWidget {
  const InlineSearchErrorSliver({
    super.key,
    required this.message,
    required this.onBack,
    this.onRetry,
  });

  final String message;
  final VoidCallback onBack;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 48,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (onRetry != null)
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(96, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: onRetry,
                      child: const Text('重试'),
                    ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(96, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back_rounded, size: 17),
                    label: const Text('返回'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class InlineSearchBannerSliver extends StatelessWidget {
  const InlineSearchBannerSliver({
    super.key,
    required this.label,
    required this.onBack,
    this.trailing,
  });

  final String label;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            ?trailing,
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded, size: 16),
              label: const Text('返回'),
            ),
          ],
        ),
      ),
    );
  }
}

class InlineAuthorHeaderSliver extends StatelessWidget {
  const InlineAuthorHeaderSliver({
    super.key,
    required this.author,
    required this.onBack,
    this.onChangeAuthor,
    this.incomplete = false,
  });

  final WorkshopAuthorCandidate author;
  final VoidCallback onBack;
  final VoidCallback? onChangeAuthor;
  final bool incomplete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final subtitle = author.steamId != null
        ? 'SteamID ${author.steamId}'
        : author.vanity != null
        ? 'id/${author.vanity}'
        : null;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              key: const ValueKey('inline-author-header'),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: colors.surfaceContainerHighest,
                      backgroundImage: author.avatarUrl.isNotEmpty
                          ? NetworkImage(author.avatarUrl)
                          : null,
                      child: author.avatarUrl.isEmpty
                          ? const Icon(Icons.person_outline_rounded)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            author.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (onChangeAuthor != null)
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: onChangeAuthor,
                        child: const Text('重选'),
                      ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('返回'),
                    ),
                  ],
                ),
              ),
            ),
            if (incomplete)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Text(
                      '当前通过公开网页读取，部分作品可能不可见',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class InlineAuthorCandidatesSliver extends StatelessWidget {
  const InlineAuthorCandidatesSliver({
    super.key,
    required this.authors,
    required this.loadingMore,
    required this.hasMore,
    required this.error,
    required this.onSelect,
    required this.onLoadMore,
  });

  final List<WorkshopAuthorCandidate> authors;
  final bool loadingMore;
  final bool hasMore;
  final String? error;
  final ValueChanged<WorkshopAuthorCandidate> onSelect;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SliverList.builder(
      itemCount: authors.length + (hasMore || error != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= authors.length) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: loadingMore
                  ? const CircularProgressIndicator()
                  : TextButton(
                      onPressed: onLoadMore,
                      child: Text(error ?? '加载更多作者'),
                    ),
            ),
          );
        }
        final candidate = authors[index];
        final subtitle = candidate.steamId != null
            ? 'SteamID ${candidate.steamId}'
            : candidate.vanity != null
            ? 'id/${candidate.vanity}'
            : null;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: colors.surfaceContainerHigh,
            backgroundImage: candidate.avatarUrl.isNotEmpty
                ? NetworkImage(candidate.avatarUrl)
                : null,
            child: candidate.avatarUrl.isEmpty
                ? const Icon(Icons.person_outline_rounded)
                : null,
          ),
          title: Text(
            candidate.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: subtitle != null
              ? Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : null,
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => onSelect(candidate),
        );
      },
    );
  }
}

class InlineAuthorFooterSliver extends StatelessWidget {
  const InlineAuthorFooterSliver({
    super.key,
    required this.loading,
    required this.empty,
    required this.more,
    required this.error,
    required this.count,
    required this.onRetry,
    required this.onBack,
  });

  final bool loading;
  final bool empty;
  final bool more;
  final String? error;
  final int count;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (!loading && error == null && empty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: StatusView(
          Icons.person_off_outlined,
          '该作者暂无公开的 Wallpaper Engine 作品',
          '返回',
          onBack,
        ),
      );
    }
    return SliverToBoxAdapter(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: loading
              ? const CircularProgressIndicator()
              : error != null
              ? TextButton(onPressed: onRetry, child: Text('$error，点此重试'))
              : more
              ? TextButton(onPressed: onRetry, child: const Text('加载更多'))
              : Text(
                  '共 $count 件公开作品',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
        ),
      ),
    );
  }
}

List<Widget> buildInlineSearchSlivers({
  required InlineSearchController controller,
  required Widget Function(List<WorkshopItem> items) buildGrid,
  required VoidCallback onExit,
  required VoidCallback onBackToCandidates,
  required ValueChanged<WorkshopAuthorCandidate> onSelectAuthor,
}) {
  if (controller.kind == InlineSearchKind.id) {
    if (controller.loading) {
      return [InlineSearchLoadingSliver(message: '搜索中…', onBack: onExit)];
    }
    if (controller.error != null) {
      return [
        InlineSearchErrorSliver(
          message: controller.error!,
          onBack: onExit,
          onRetry: parseWorkshopId(controller.query) != null
              ? () => unawaited(controller.runIdSearch(controller.query))
              : null,
        ),
      ];
    }
    return [
      InlineSearchBannerSliver(
        label: '作品 ID ${controller.query}',
        onBack: onExit,
      ),
      if (controller.items.isNotEmpty) buildGrid(controller.items),
    ];
  }
  if (controller.kind == InlineSearchKind.authorCandidates) {
    if (controller.loading) {
      return [InlineSearchLoadingSliver(message: '搜索中…', onBack: onExit)];
    }
    if (controller.error != null) {
      return [
        InlineSearchErrorSliver(
          message: controller.error!,
          onBack: onExit,
          onRetry: () => unawaited(controller.runAuthorSearch(controller.query)),
        ),
      ];
    }
    return [
      InlineSearchBannerSliver(
        label: '选择作者「${controller.query}」',
        onBack: onExit,
      ),
      InlineAuthorCandidatesSliver(
        authors: controller.authors,
        loadingMore: controller.authorsLoadingMore,
        hasMore: controller.authorsHasMore,
        error: controller.authorsMoreError,
        onSelect: onSelectAuthor,
        onLoadMore: () => unawaited(controller.loadMoreAuthors()),
      ),
    ];
  }
  if (controller.kind == InlineSearchKind.authorWorks &&
      controller.author != null) {
    final author = controller.author!;
    if (controller.loading && controller.items.isEmpty) {
      return [InlineSearchLoadingSliver(message: '搜索中…', onBack: onExit)];
    }
    if (controller.error != null && controller.items.isEmpty) {
      return [
        InlineSearchErrorSliver(
          message: controller.error!,
          onBack: onExit,
          onRetry: () => unawaited(
            controller.selectAuthor(
              author,
              fromCandidates: controller.authors.isNotEmpty,
            ),
          ),
        ),
      ];
    }
    return [
      InlineAuthorHeaderSliver(
        author: author,
        onBack: onExit,
        onChangeAuthor: controller.authors.length > 1
            ? onBackToCandidates
            : null,
        incomplete: controller.authorFallback,
      ),
      if (controller.items.isNotEmpty) buildGrid(controller.items),
      InlineAuthorFooterSliver(
        loading: controller.loading,
        empty: controller.items.isEmpty,
        more: controller.authorWorksMore,
        error: controller.error,
        count: controller.items.length,
        onRetry: () => unawaited(controller.loadMoreAuthorWorks()),
        onBack: onExit,
      ),
    ];
  }
  return const [];
}
