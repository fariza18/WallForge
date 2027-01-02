import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'app_log.dart';
import 'image_cache.dart';

const channel = MethodChannel('com.wallforge/app.v1');
final snapshot = ValueNotifier<Map>(const {});
final libraryRevision = ValueNotifier<int>(0);
final wallpaperRevision = ValueNotifier<int>(0);

Future<List<Map>> library() async =>
    (await channel.invokeListMethod<Map>('library'))!;

Future<void> requestNotificationPermission() =>
    channel.invokeMethod<void>('requestNotificationPermission');

Future<String?> getApplicationVersion() =>
    channel.invokeMethod<String>('appVersion');

bool _mediaKitInitialized = false;

void ensureMediaKitInitialized() {
  if (_mediaKitInitialized) return;
  MediaKit.ensureInitialized();
  _mediaKitInitialized = true;
}

String? ownershipBlock(Map state, {bool allowOfflineCachedOwnership = false}) {
  final ownership = (state['profile'] as Map?)?['ownership'];
  if (ownership == 'notOwned') {
    return '当前账号未拥有 Wallpaper Engine，禁止下载和订阅';
  }
  if (allowOfflineCachedOwnership &&
      state['remembered'] == true &&
      state['verifiedOwned'] == true &&
      state['canAutoReconnectForDownload'] != false) {
    return null;
  }
  if (state['auth'] != 'ready') return '请先连接 Steam 并通过正版验证';
  if (state['profileLoading'] == true) return '正在验证正版，暂时无法下载和订阅';
  return switch (ownership) {
    'owned' => null,
    _ => '正版验证未通过，禁止下载和订阅，请刷新账号资料',
  };
}

bool blockUnverified(
  BuildContext context, {
  bool allowOfflineCachedOwnership = false,
}) {
  final reason = ownershipBlock(
    snapshot.value,
    allowOfflineCachedOwnership: allowOfflineCachedOwnership,
  );
  if (reason == null) return false;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(reason)));
  return true;
}

typedef ActiveWallpaper = ({String type, String id, String? path});

Future<List<ActiveWallpaper>?> getActiveWallpapers() async {
  final items = await channel.invokeListMethod<Map>('activeWallpaper');
  if (items == null) return null;
  return [
    for (final item in items)
      (
        type: item['type'] as String,
        id: item['id'] as String,
        path: item['path'] as String?,
      ),
  ];
}

typedef WallpaperRecoveryItem = ({
  String type,
  String id,
  String title,
  int screens,
});

Future<List<WallpaperRecoveryItem>> getWallpaperRecoveries() async {
  final items = await channel.invokeListMethod<Map>('wallpaperRecoveryGet');
  return [
    for (final item in items ?? const <Map>[])
      (
        type: item['type'] as String? ?? 'video',
        id: item['id'] as String? ?? '',
        title: item['title'] as String? ?? '',
        screens: item['screens'] as int? ?? 0,
      ),
  ];
}

Future<String?> getIgnoredWallpaperRecoverySignature() =>
    channel.invokeMethod<String>('wallpaperRecoveryIgnoreGet');

Future<void> ignoreWallpaperRecovery(String signature) => channel
    .invokeMethod<void>('wallpaperRecoveryIgnoreSet', {'signature': signature});

Future<void> clearWallpaperRecoveryIgnore() =>
    channel.invokeMethod<void>('wallpaperRecoveryIgnoreClear');

Future<bool> openWallpaperRecovery(int screens) async {
  final opened =
      await channel.invokeMethod<bool>('wallpaperRecoveryOpen', {
        'screens': screens,
      }) ??
      false;
  if (opened) await clearWallpaperRecoveryIgnore();
  wallpaperRevision.value++;
  return opened;
}

enum VideoWallpaperScaling {
  crop('crop', '铺满裁剪'),
  fit('fit', '完整显示');

  const VideoWallpaperScaling(this.wireName, this.label);
  final String wireName;
  final String label;

  static VideoWallpaperScaling fromWire(Object? value) =>
      value == 'fit' ? VideoWallpaperScaling.fit : VideoWallpaperScaling.crop;
}

class VideoWallpaperState {
  const VideoWallpaperState({
    this.id = '',
    this.path = '',
    this.scaling = VideoWallpaperScaling.crop,
    this.muted = true,
    this.cropX = 0.5,
    this.cropY = 0.5,
    this.rotation = 0,
    this.active = false,
    this.activeType = '',
    this.screens = 0,
  });

  final String id;
  final String path;
  final VideoWallpaperScaling scaling;
  final bool muted;
  final double cropX;
  final double cropY;
  final int rotation;
  final bool active;
  final String activeType;
  final int screens;

  factory VideoWallpaperState.fromMap(Map<Object?, Object?> values) =>
      VideoWallpaperState(
        id: values['id'] as String? ?? '',
        path: values['path'] as String? ?? '',
        scaling: VideoWallpaperScaling.fromWire(values['scaling']),
        muted: values['muted'] as bool? ?? true,
        cropX: (values['cropX'] as num?)?.toDouble().clamp(0, 1) ?? 0.5,
        cropY: (values['cropY'] as num?)?.toDouble().clamp(0, 1) ?? 0.5,
        rotation: _rotation(values['rotation']),
        active: values['active'] as bool? ?? false,
        activeType: values['activeType'] as String? ?? '',
        screens: values['screens'] as int? ?? 0,
      );
}

Future<VideoWallpaperState> getVideoWallpaper(String path) async {
  final values = await channel.invokeMapMethod<String, Object?>(
    'wallpaperVideoGet',
    {'path': path},
  );
  return VideoWallpaperState.fromMap(values ?? const {});
}

Future<bool> setVideoWallpaper({
  required String id,
  required String path,
  required VideoWallpaperScaling scaling,
  required bool muted,
  required double cropX,
  required double cropY,
  required bool openPicker,
  int rotation = 0,
}) async {
  try {
    final applied =
        await channel.invokeMethod<bool>('wallpaperVideoSet', {
          'id': id,
          'path': path,
          'scaling': scaling.wireName,
          'muted': muted,
          'cropX': cropX,
          'cropY': cropY,
          'openPicker': openPicker,
          'rotation': _rotation(rotation),
        }) ??
        false;
    if (applied) await clearWallpaperRecoveryIgnore();
    return applied;
  } finally {
    // 系统选择器返回前台时可能还在等待确认或回滚。
    wallpaperRevision.value++;
  }
}

Future<void> updateVideoWallpaper({
  required String path,
  VideoWallpaperScaling? scaling,
  bool? muted,
  double? cropX,
  double? cropY,
  int? rotation,
}) {
  final arguments = <String, Object?>{'path': path};
  final mode = scaling?.wireName;
  if (mode != null) arguments['scaling'] = mode;
  if (muted != null) arguments['muted'] = muted;
  if (cropX != null) arguments['cropX'] = cropX;
  if (cropY != null) arguments['cropY'] = cropY;
  if (rotation != null) arguments['rotation'] = _rotation(rotation);
  return channel.invokeMethod<void>('wallpaperVideoUpdate', arguments);
}

int _rotation(Object? value) {
  final angle = value is num ? value.toInt() : 0;
  return angle == 90 || angle == 180 || angle == 270 ? angle : 0;
}

Future<Map<Object?, Object?>> sceneWallpaperInfo(String id) async =>
    await channel.invokeMapMethod<Object?, Object?>('sceneWallpaperInfo', {
      'id': id,
    }) ??
    const {};

Future<Map<Object?, Object?>> exportSceneWallpaper(String id) async =>
    await channel.invokeMapMethod<Object?, Object?>('sceneWallpaperExport', {
      'id': id,
    }) ??
    const {};

Future<void> openSceneWallpaperEngine({String? id}) =>
    channel.invokeMethod<void>('sceneWallpaperOpenWe', {'id': ?id});

void startBridge() {
  const EventChannel(
    'com.wallforge/events.v1',
  ).receiveBroadcastStream().listen((event) {
    final previous = snapshot.value;
    snapshot.value = event as Map;
    if ((event['libraryRevision'] ?? 0) != (previous['libraryRevision'] ?? 0)) {
      libraryRevision.value++;
    }
  });
}

Future<bool> command(BuildContext context, String name, [Map? args]) async {
  try {
    await channel.invokeMethod<void>(name, args);
    return true;
  } on PlatformException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message ?? '操作失败')));
    }
    return false;
  }
}

Future<void> account(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => const AccountPanel(),
);

class SteamAvatar extends StatefulWidget {
  const SteamAvatar(this.state, {super.key, this.size = 30});
  final Map state;
  final double size;

  @override
  State<SteamAvatar> createState() => _SteamAvatarState();
}

class _SteamAvatarState extends State<SteamAvatar> {
  (String, Object?)? _reportedError;

  (String, Object?)? _loadKey(Map state) {
    final url = state['profile']?['avatar'] as String?;
    if (url == null || url.isEmpty) return null;
    return (url, state['profileLoading']);
  }

  @override
  void didUpdateWidget(SteamAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_loadKey(oldWidget.state) != _loadKey(widget.state)) {
      _reportedError = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.state['auth'] == 'ready';
    final url = widget.state['profile']?['avatar'] as String?;
    final fallback = Icon(
      Icons.account_circle_outlined,
      size: widget.size,
      color: ready ? Theme.of(context).colorScheme.primary : null,
    );
    if (url == null || url.isEmpty) return fallback;
    final key = (url, widget.state['profileLoading']);
    return ClipOval(
      child: CachedNetworkImage(
        key: ValueKey(key),
        imageUrl: url,
        cacheManager: workshopImageCache,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, error) {
          if (_reportedError != key) {
            _reportedError = key;
            logEvent(LogEvent.avatar, error: error);
          }
          return fallback;
        },
        imageBuilder: (_, image) =>
            Image(image: image, fit: BoxFit.cover, semanticLabel: 'Steam 头像'),
      ),
    );
  }
}

class _SteamProfile extends StatelessWidget {
  const _SteamProfile(this.state);
  final Map state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = state['profile'] as Map?;
    final name = profile?['nickname'] as String? ?? '';
    final loading = state['profileLoading'] == true;
    final status = loading
        ? '查询中…'
        : switch (profile?['ownership']) {
            'owned' => '已拥有',
            'notOwned' => '未拥有',
            _ => '暂时无法确认',
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          spacing: 12,
          children: [
            SteamAvatar(state, size: 48),
            Expanded(
              child: Text(
                name.isNotEmpty
                    ? name
                    : loading
                    ? '读取中…'
                    : '昵称暂不可用',
                style: theme.textTheme.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: '刷新账号资料',
              onPressed: loading
                  ? null
                  : () => command(context, 'refreshProfile'),
              icon: loading
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            const Text('Wallpaper Engine：壁纸引擎'),
            Text(
              status,
              style: theme.textTheme.labelLarge?.copyWith(
                color: profile?['ownership'] == 'owned'
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (ownershipBlock(state) case final String reason when !loading)
          Text(
            reason,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
      ],
    );
  }
}

class AccountPanel extends StatefulWidget {
  const AccountPanel({super.key});
  @override
  State<AccountPanel> createState() => _AccountPanelState();
}

class _AccountPanelState extends State<AccountPanel> {
  final name = TextEditingController(), password = TextEditingController();
  @override
  void dispose() {
    name.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: snapshot,
    builder: (context, s, _) {
      final state = s['auth'] ?? 'idle';
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          22,
          20,
          22,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      state == 'ready'
                          ? 'Steam 已登录'
                          : s['remembered'] == true
                          ? '已记住账号'
                          : '登录 Steam',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if ((s['hint'] ?? '').isNotEmpty) Text(s['hint']),
              if (state == 'ready') _SteamProfile(s),
              if (state == 'retry') ...[
                FilledButton.icon(
                  onPressed: () => command(context, 'reconnect'),
                  icon: const Icon(Icons.refresh),
                  label: const Text('重新连接 Steam'),
                ),
                TextButton(
                  onPressed: () => command(context, 'logout'),
                  child: const Text('忘记登录并返回'),
                ),
              ] else if (state == 'idle' || state == 'error') ...[
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Steam 账号'),
                ),
                TextField(
                  controller: password,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: '密码'),
                ),
                FilledButton(
                  onPressed: () {
                    command(context, 'login', {
                      'username': name.text.trim(),
                      'password': password.text,
                    });
                    password.clear();
                  },
                  child: const Text('登录'),
                ),
                TextButton.icon(
                  onPressed: () => command(context, 'login'),
                  icon: const Icon(Icons.qr_code),
                  label: const Text('用 Steam 手机应用扫码'),
                ),
              ] else ...[
                if (state == 'qr')
                  Center(
                    child: QrImageView(
                      data: s['qr'],
                      size: 224,
                      backgroundColor: Colors.white,
                    ),
                  ),
                if (state == 'connecting' || state == 'confirm')
                  const LinearProgressIndicator(),
                if (state == 'code' ||
                    (state == 'confirm' &&
                        (s['guardKind'] == 'device' ||
                            s['guardKind'] == 'email')))
                  _GuardEntry(
                    key: ValueKey((
                      s['sessionRevision'],
                      state,
                      s['guardKind'],
                    )),
                    optional: state == 'confirm',
                    email: s['guardKind'] == 'email',
                  ),
                if (state == 'ready')
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('完成'),
                  ),
                TextButton(
                  onPressed: () => command(
                    context,
                    state == 'ready' ? 'logout' : 'cancelLogin',
                  ),
                  child: Text(state == 'ready' ? '退出登录' : '取消登录'),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _GuardEntry extends StatefulWidget {
  const _GuardEntry({super.key, required this.optional, required this.email});
  final bool optional;
  final bool email;

  @override
  State<_GuardEntry> createState() => _GuardEntryState();
}

class _GuardEntryState extends State<_GuardEntry> {
  final code = TextEditingController();
  late bool expanded = !widget.optional;
  bool submitting = false;

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (submitting || code.text.length != 5) return;
    setState(() => submitting = true);
    final value = code.text.toUpperCase();
    code.clear();
    await command(context, 'guard', {'code': value});
    if (mounted) setState(() => submitting = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!expanded) {
      return TextButton(
        onPressed: () => setState(() => expanded = true),
        child: const Text('改用验证码'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        TextField(
          controller: code,
          enabled: !submitting,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
            LengthLimitingTextInputFormatter(5),
          ],
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: widget.email ? 'Steam 邮箱验证码' : 'Steam 令牌验证码',
            hintText: '输入 5 位验证码',
          ),
        ),
        ValueListenableBuilder(
          valueListenable: code,
          builder: (_, value, _) => FilledButton(
            onPressed: !submitting && value.text.length == 5 ? _submit : null,
            child: Text(submitting ? '正在验证…' : '提交验证码'),
          ),
        ),
        if (widget.optional && !submitting)
          TextButton(
            onPressed: () {
              code.clear();
              setState(() => expanded = false);
            },
            child: const Text('返回手机确认'),
          ),
      ],
    );
  }
}
