import 'package:material_ui/material_ui.dart';

import 'browse_controls.dart';
import 'downloads.dart';
import 'services/bridge.dart';
import 'settings_page.dart';
import 'viewer.dart';

List<Widget> browseHeader(
  BuildContext context, {
  required BrowseControls controls,
  required bool hasDownloads,
  int selectedCount = 0,
  bool sending = false,
  VoidCallback? clearSelection,
  VoidCallback? downloadSelected,
}) {
  final landscape = !controls.showSearch;
  final selecting = selectedCount > 0;
  final width =
      MediaQuery.sizeOf(context).width -
      MediaQuery.paddingOf(context).horizontal -
      32;
  final canvas = Theme.of(context).colorScheme.surfaceContainerLowest;
  final status = DownloadStatus(onTap: () => showDownloads(context));
  final inline =
      landscape &&
      !hasDownloads &&
      width >= 700 &&
      MediaQuery.textScalerOf(context).scale(16) <= 18;
  return [
    SliverAppBar(
      automaticallyImplyLeading: false,
      backgroundColor: canvas,
      pinned: selecting || hasDownloads,
      floating: true,
      snap: true,
      primary: false,
      titleSpacing: 12,
      toolbarHeight: landscape ? 48 : 52,
      leading: selecting
          ? IconButton(
              tooltip: '退出多选',
              icon: const Icon(Icons.close_rounded),
              onPressed: sending ? null : clearSelection,
            )
          : null,
      title: selecting
          ? Text('已选 $selectedCount 项', style: const TextStyle(fontSize: 16))
          : landscape
          ? Row(
              spacing: 10,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 292),
                    child: BrowseSearch(
                      search: controls.search,
                      submit: controls.submit,
                      adjust: controls.adjust,
                      subscriptions: controls.subscriptions,
                      favorites: controls.favorites,
                      compact: true,
                    ),
                  ),
                ),
                if (hasDownloads) Flexible(child: status),
                if (inline)
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: SizedBox(width: 326, child: controls),
                  ),
              ],
            )
          : Row(
              children: [
                Icon(
                  Icons.blur_on_rounded,
                  size: 27,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 4),
                if (width >= 330 || !hasDownloads)
                  const Text(
                    '轻幕',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                      letterSpacing: 1,
                    ),
                  ),
                if (hasDownloads) ...[
                  const SizedBox(width: 10),
                  Expanded(child: status),
                ],
              ],
            ),
      actions: selecting
          ? [
              TextButton.icon(
                onPressed: sending ? null : downloadSelected,
                icon: const Icon(Icons.download_rounded),
                label: const Text('下载'),
              ),
              const SizedBox(width: 8),
            ]
          : [
              IconButton(
                tooltip: '设置',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsPage()),
                ),
              ),
              IconButton(
                tooltip: '本地库',
                icon: const Icon(Icons.video_library_outlined),
                onPressed: () => showDownloads(context),
              ),
              ValueListenableBuilder(
                valueListenable: snapshot,
                builder: (context, s, _) => IconButton(
                  tooltip: 'Steam 账号',
                  onPressed: () => account(context),
                  icon: SteamAvatar(s),
                ),
              ),
              const SizedBox(width: 8),
            ],
    ),
    if (!inline && !selecting)
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(child: controls),
      ),
  ];
}
