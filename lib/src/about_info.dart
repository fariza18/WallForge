import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bridge.dart';

const _email = '2532477028@qq.com';
const _issues = 'https://github.com/feiniaonn/WallForge/issues';

// 独立于安装包版本；变更下方声明时递增。
const _noticeRevision = 2;

Future<bool> checkUsageNotice({bool accept = false}) async {
  try {
    return await channel.invokeMethod<bool>('usageNotice', {
          'revision': _noticeRevision,
          'accept': accept,
        }) ==
        true;
  } on PlatformException {
    return false;
  }
}

class UsageNoticeGate extends StatefulWidget {
  const UsageNoticeGate({
    super.key,
    required this.accepted,
    required this.child,
  });
  final bool accepted;
  final Widget child;

  @override
  State<UsageNoticeGate> createState() => _UsageNoticeGateState();
}

class _UsageNoticeGateState extends State<UsageNoticeGate> {
  late bool accepted = widget.accepted;
  bool agreed = false;
  bool saving = false;

  Future<void> _accept() async {
    if (!agreed || saving) return;
    setState(() => saving = true);
    final saved = await checkUsageNotice(accept: true);
    if (!mounted) return;
    setState(() {
      accepted = saved;
      saving = false;
    });
    if (!saved) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('未能保存确认记录，请重试')));
    }
  }

  @override
  Widget build(BuildContext context) => accepted
      ? widget.child
      : UsageNoticePage(
          actions: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: agreed,
                  onChanged: saving
                      ? null
                      : (value) => setState(() => agreed = value == true),
                  title: Text(
                    '我已阅读并同意使用声明，知晓上述风险',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                FilledButton(
                  onPressed: agreed && !saving ? _accept : null,
                  child: const Text('进入轻幕'),
                ),
              ],
            ),
          ),
        );
}

class FeedbackPage extends StatelessWidget {
  const FeedbackPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('意见反馈')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        children: [
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.forum_outlined),
                  title: const Text('GitHub Issues'),
                  subtitle: const Text('公开反馈问题或提出功能建议'),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 20),
                  onTap: () =>
                      command(context, 'openExternalUrl', {'url': _issues}),
                ),
                const Divider(height: 1, indent: 54, endIndent: 16),
                const _EmailTile(),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _EmailTile extends StatelessWidget {
  const _EmailTile();

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.mail_outline_rounded),
    title: const Text(_email),
    subtitle: const Text('私下反馈、版权与隐私问题'),
    onTap: () => command(context, 'openFeedbackEmail'),
    trailing: IconButton(
      tooltip: '复制邮箱地址',
      icon: const Icon(Icons.copy_rounded, size: 20),
      onPressed: () async {
        await Clipboard.setData(const ClipboardData(text: _email));
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已复制邮箱地址')));
      },
    ),
  );
}

class UsageNoticePage extends StatelessWidget {
  const UsageNoticePage({super.key, this.actions});

  final Widget? actions;

  static const _sections = [
    (
      '关于轻幕',
      '轻幕是一款个人开发的免费开源工具，最初为满足个人使用需求而制作。本项目与 Valve、Steam 及 Wallpaper Engine 官方不存在任何隶属或授权关系。',
    ),
    (
      '壁纸使用风险',
      '轻幕不支持应用程序类壁纸，不会运行 Windows 可执行文件（.exe）。视频壁纸需要解码播放，场景壁纸在手机上转换后交给官方应用运行。即使是这两类作品，异常文件也可能带来风险。\n\n网页壁纸可运行 JavaScript，风险相对较高。轻幕在受限的 WebView 中运行网页，禁用直接文件访问、Cookie 和持久化网页存储，默认禁止联网。开启联网后，作品可与外部服务器通信。请只为信任的作品开启联网。上述措施不能保证第三方内容绝对安全。',
    ),
    (
      '项目原则',
      '1. 面向正版用户，不绕过 Steam 的访问限制。\n'
          '2. 本项目保持免费开源，不做商业化运营。\n'
          '3. 不建立自己的壁纸资源库。\n'
          '4. 不提供壁纸二次传播功能。\n'
          '5. 尊重作者明确表达的授权限制。\n'
          '6. 提供版权反馈渠道，及时处理合理投诉。',
    ),
    (
      '内容与版权',
      '轻幕不内置、不托管任何创意工坊作品。作品内容均来自 Steam 创意工坊，相关权利归原权利人所有。下载、续传和订阅相关操作仅向经 Steam 验证已拥有 Wallpaper Engine 的用户开放。请遵守作品授权范围，仅供个人使用，未经许可不得转载、传播或用于商业用途。',
    ),
    (
      '作品使用与授权',
      '轻幕的本地下载与 Steam 创意工坊订阅相互独立，下载作品不会自动更改您的 Steam 订阅列表。\n\nSteam 正版验证只确认您拥有 Wallpaper Engine，不代表作者已授权作品在移动端使用。轻幕提供「兼容移动设备」筛选，不会逐件核实移动端授权。请优先选择已订阅且标有「兼容移动设备」的作品，下载、转换和使用前请遵守作者的授权要求。作者明确禁止的用途，请勿使用。',
    ),
    ('账号与隐私', '轻幕直接与 Steam 服务器进行身份验证，不经过开发者服务器。密码和验证码不会保存，登录凭据加密存储于设备本地。检查更新会访问 GitHub，补全作品信息和封面会访问 Steam。'),
    ('版权反馈', '如您认为本软件的相关功能或所展示的内容侵犯了您的合法权益，请提供相关作品链接及情况说明，开发者将在核实后及时处理。'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      height: 1.6,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('使用声明')),
      bottomNavigationBar: actions,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            for (final (title, text) in _sections) ...[
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(text, style: bodyStyle),
              const SizedBox(height: 20),
            ],
            Text(
              '公开问题与建议可在「设置 → 关于 → 意见反馈」中前往 GitHub Issues 提交。',
              style: bodyStyle,
            ),
            const SizedBox(height: 8),
            const _EmailTile(),
          ],
        ),
      ),
    );
  }
}
