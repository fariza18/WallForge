import 'package:material_ui/material_ui.dart';

import 'browse_controls.dart';
import 'downloads.dart';
import 'favorites_page.dart';
import 'services/app_update.dart';
import 'services/workshop_repository.dart';
import 'services/bridge.dart';
import 'settings_page.dart';
import 'viewer.dart';

List<Widget> browseHeader(
  BuildContext context, {
  required BrowseControls controls,
  required WorkshopRepository repo,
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
      width >= 720 &&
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
                      searchMode: controls.searchMode,
                      onSearchModeChanged: controls.onSearchModeChanged,
                      disabledSearchModes: controls.disabledSearchModes,
                      onDisabledSearchModeTap: controls.onDisabledSearchModeTap,
                      compact: true,
                    ),
                  ),
                ),
                if (hasDownloads) Flexible(child: status),
                if (inline)
                  SizedBox(
                    width: (width - 430).clamp(336.0, 460.0),
                    child: controls,
                  ),
              ],
            )
          : Row(
              children: [
                if (!hasDownloads || width >= 330)
                  Icon(
                    Icons.blur_on_rounded,
                    size: 27,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                const SizedBox(width: 4),
                if (width >= 390 || !hasDownloads)
                  const Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '轻幕',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                          letterSpacing: 1,
                        ),
                      ),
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
              const _SettingsActionButton(),
              IconButton(
                tooltip: '我的收藏',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.favorite_border_rounded),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => FavoritesPage(repo)),
                ),
              ),
              IconButton(
                tooltip: '本地库',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.video_library_outlined),
                onPressed: () => showDownloads(context),
              ),
              const _AccountAvatarButton(),
              const SizedBox(width: 6),
            ],
    ),
    if (!inline && !selecting)
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(child: controls),
      ),
  ];
}

class _SettingsActionButton extends StatelessWidget {
  const _SettingsActionButton();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppUpdateInfo?>(
    valueListenable: latestAppUpdate,
    builder: (context, update, _) {
      final hasUpdate = update?.hasUpdate == true;
      return IconButton(
        tooltip: '设置',
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        padding: EdgeInsets.zero,
        icon: Stack(
          clipBehavior: Clip.none,
          children: [
            const Icon(Icons.settings_outlined),
            if (hasUpdate)
              Positioned(
                right: -1,
                top: -1,
                child: Container(
                  key: const ValueKey('settings-update-dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.error,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SettingsPage()),
        ),
      );
    },
  );
}

class _AccountAvatarButton extends StatefulWidget {
  const _AccountAvatarButton();

  @override
  State<_AccountAvatarButton> createState() => _AccountAvatarButtonState();
}

class _AccountAvatarButtonState extends State<_AccountAvatarButton> {
  late ({bool ready, String? avatar, Object? loading}) _avatarState = _pick(
    snapshot.value,
  );

  static ({bool ready, String? avatar, Object? loading}) _pick(Map s) => (
    ready: s['auth'] == 'ready',
    avatar: (s['profile'] as Map?)?['avatar'] as String?,
    loading: s['profileLoading'],
  );

  void _onSnapshot() {
    final next = _pick(snapshot.value);
    if (next == _avatarState) return;
    setState(() => _avatarState = next);
  }

  @override
  void initState() {
    super.initState();
    snapshot.addListener(_onSnapshot);
  }

  @override
  void dispose() {
    snapshot.removeListener(_onSnapshot);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Steam 账号',
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints.tightFor(width: 36, height: 36),
    padding: EdgeInsets.zero,
    onPressed: () => account(context),
    icon: SteamAvatar({
      'auth': _avatarState.ready ? 'ready' : 'idle',
      if (_avatarState.avatar != null)
        'profile': {'avatar': _avatarState.avatar},
      'profileLoading': _avatarState.loading,
    }),
  );
}
